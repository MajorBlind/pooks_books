import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/database_helper.dart';
import 'library_backup.dart';
import 'picture_store.dart';

const _key = 'autoBackup';
const _keep = 10;
const _noteAfter = Duration(days: 14);

enum BackupFrequency {
  off('Off'),
  daily('Daily'),
  weekly('Weekly'),
  monthly('Monthly');

  final String label;

  const BackupFrequency(this.label);

  // Counts days, not hours, so opening the app a little earlier than yesterday
  // still makes today's backup
  DateTime? after(DateTime last) => switch (this) {
    off => null,
    daily => DateTime(last.year, last.month, last.day + 1),
    weekly => DateTime(last.year, last.month, last.day + 7),
    // The last day of a shorter month, never the start of the one after
    monthly => DateTime(
      last.year,
      last.month + 1,
      last.day.clamp(1, DateTime(last.year, last.month + 2, 0).day),
    ),
  };
}

// Backs up on a schedule while the app is open. The choices stay on this
// computer, since folders differ between computers.
class AutoBackup extends ChangeNotifier {
  static final AutoBackup instance = AutoBackup(DatabaseHelper.instance);

  final DatabaseHelper _library;
  final PictureStore? _pictures;
  final Future<String> Function() _findOwnFolder;
  final DateTime Function() _now;

  AutoBackup(
    this._library, {
    this._pictures,
    Future<String> Function()? ownFolder,
    DateTime Function()? now,
  }) : _findOwnFolder = ownFolder ?? _folderAtHome,
       _now = now ?? DateTime.now;

  BackupFrequency _frequency = BackupFrequency.off;
  // Null means the app's own folder
  String? _chosenFolder;
  String _ownFolder = '';
  // When a backup was last made, or wasn't needed because nothing had changed
  DateTime? _lastDone;
  DateTime? _lastSaved;
  // Set while backups can't be saved where the user wants them
  DateTime? _failingSince;
  bool _savedInOwnFolder = false;
  bool _noteDismissed = false;
  // Every file made and not yet removed, oldest first. Only these are ever
  // removed, so files the user saved are safe, and so are another computer's.
  List<String> _files = [];
  // What the newest backup in each folder holds, to notice when nothing changed
  Map<String, String> _contents = {};

  String? _problem;
  bool _running = false;
  // Asked for during a backup: false to check, true to back up even if not due
  bool? _next;
  DateTime? _lastTry;
  Timer? _everyHour;
  AppLifecycleListener? _lifecycle;

  BackupFrequency get frequency => _frequency;
  String get folder => _chosenFolder ?? _ownFolder;
  // Where the newest backup is, even while the chosen folder can't be reached
  String get folderInUse => _savedInOwnFolder ? _ownFolder : folder;
  bool get running => _running;
  DateTime? get lastSaved => _lastSaved;
  // True if a later backup wasn't needed
  bool get nothingNew =>
      _lastDone != null &&
      _lastSaved != null &&
      !DateUtils.isSameDay(_lastDone, _lastSaved);

  // What went wrong, for the user. Null while all is well.
  String? get problem {
    if (_frequency == BackupFrequency.off || _problem == null) return null;
    return _savedInOwnFolder
        ? '$_problem Your latest backup was saved on this computer instead.'
        : _problem;
  }

  // For people who rarely look at the account page
  bool get showNote =>
      problem != null &&
      !_noteDismissed &&
      _failingSince != null &&
      _now().difference(_failingSince!) >= _noteAfter;

  Future<void> start() async {
    await load();
    await check();
    _everyHour = Timer.periodic(const Duration(hours: 1), (_) => check());
    // The timer stands still while the computer sleeps
    _lifecycle = AppLifecycleListener(
      onResume: () {
        final last = _lastTry;
        if (last == null || _now().difference(last).inMinutes.abs() >= 60) check();
      },
    );
  }

  @override
  void dispose() {
    _everyHour?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      _ownFolder = await _findOwnFolder();
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      if (saved != null) {
        final data = jsonDecode(saved) as Map<String, Object?>;
        DateTime? time(String name) => DateTime.tryParse('${data[name]}');
        _chosenFolder = data['folder'] as String?;
        _lastDone = time('lastDone');
        _lastSaved = time('lastSaved');
        _failingSince = time('failingSince');
        _savedInOwnFolder = data['savedInOwnFolder'] == true;
        _noteDismissed = data['noteDismissed'] == true;
        _files = [...data['files'] as List];
        _contents = {...data['contents'] as Map};
        // Last, so a choice that can't be read leaves backups off
        _frequency =
            BackupFrequency.values.asNameMap()[data['frequency']] ?? _frequency;
      }
    } catch (e) {
      debugPrint('Could not read the backup choices: $e');
    }
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      await (await SharedPreferences.getInstance()).setString(
        _key,
        jsonEncode({
          'frequency': _frequency.name,
          'folder': _chosenFolder,
          'lastDone': _lastDone?.toIso8601String(),
          'lastSaved': _lastSaved?.toIso8601String(),
          'failingSince': _failingSince?.toIso8601String(),
          'savedInOwnFolder': _savedInOwnFolder,
          'noteDismissed': _noteDismissed,
          'files': _files,
          'contents': _contents,
        }),
      );
    } catch (e) {
      debugPrint('Could not save the backup choices: $e');
    }
  }

  // Turning it on backs up right away, so the user can see that it works
  Future<void> setFrequency(BackupFrequency frequency) async {
    if (frequency == _frequency) return;
    final wasOff = _frequency == BackupFrequency.off;
    _frequency = frequency;
    notifyListeners();
    await _save();
    await _run(force: wasOff);
  }

  Future<void> setFolder(String path) async {
    _chosenFolder = equals(path, _ownFolder) ? null : normalize(path);
    _clearProblem();
    notifyListeners();
    await _save();
    await _run(force: true);
  }

  Future<void> dismissNote() async {
    _noteDismissed = true;
    notifyListeners();
    await _save();
  }

  // Backs up if it's time, or if the last one couldn't be saved where it should
  Future<void> check() => _run(force: false);

  Future<void> _run({required bool force}) async {
    if (_running) {
      _next = force || (_next ?? false);
      return;
    }
    if (_frequency == BackupFrequency.off) return;
    _running = true;
    notifyListeners();
    try {
      bool? now = force;
      while (now != null) {
        _next = null;
        await _backUp(now);
        now = _next;
      }
    } catch (e) {
      _fail("The backup couldn't be made. $e");
    } finally {
      _running = false;
      _next = null;
      await _save();
      notifyListeners();
    }
  }

  bool get _isDue {
    final last = _lastDone;
    if (last == null) return true;
    final now = _now();
    // The computer's clock was once set too far ahead
    if (last.difference(now).inDays >= 1) return true;
    final next = _frequency.after(last);
    return next != null && !now.isBefore(next);
  }

  void _fail(String problem) {
    _problem = problem;
    _failingSince ??= _now();
  }

  void _clearProblem() {
    _problem = null;
    _failingSince = null;
    _savedInOwnFolder = false;
    _noteDismissed = false;
  }

  Future<void> _backUp(bool force) async {
    _lastTry = _now();
    final due = force || _isDue;
    if (!due && _failingSince == null) return;

    final chosen = _chosenFolder;
    // Never created again: a missing one may be on a drive that isn't connected
    final found = chosen == null || await Directory(chosen).exists();
    if (!found) {
      _fail(_describeMissing(chosen));
      if (!due) return;
    }

    final backup = await LibraryBackup.create(
      _library,
      _pictures ?? PictureStore.shared,
      now: _now(),
    );
    // An empty library must never push out the backups of a full one
    if (backup.books == 0) return;

    if (found) {
      try {
        await _saveIn(chosen ?? _ownFolder, backup);
        _clearProblem();
        _lastDone = _now();
        return;
      } on FileSystemException catch (e) {
        _fail(
          chosen != null && !await Directory(chosen).exists()
              ? _describeMissing(chosen)
              : "The backup couldn't be saved in the backup folder. "
                    '${e.osError?.message ?? e.message}.',
        );
      }
    }
    if (chosen == null || !due) return;
    try {
      await _saveIn(_ownFolder, backup);
      _savedInOwnFolder = true;
      _lastDone = _now();
    } on FileSystemException catch (e) {
      // Still due, so it's tried again at the next check
      _savedInOwnFolder = false;
      debugPrint('Could not back up on this computer either: $e');
    }
  }

  static String _describeMissing(String folder) {
    final parts = split(folder);
    if (Platform.isMacOS &&
        parts.length > 2 &&
        parts[1] == 'Volumes' &&
        !Directory(join('/Volumes', parts[2])).existsSync()) {
      return 'Your backup drive "${parts[2]}" isn\'t connected.';
    }
    return "Your backup folder can't be found. It may have been moved or "
        "renamed, or be on a drive that isn't connected.";
  }

  Future<void> _saveIn(String folder, NewBackup backup) async {
    final newest = _files.where((file) => dirname(file) == folder).lastOrNull;
    if (newest != null &&
        _contents[folder] == backup.contents &&
        await File(newest).exists()) {
      return;
    }

    if (folder == _ownFolder) await Directory(folder).create(recursive: true);
    final path = await _freeName(folder);
    // Noted first, so a file cut short by a lost drive can be tidied up later
    _files.add(path);
    await _save();
    try {
      await writeWhole(path, backup.bytes);
    } catch (_) {
      if (await Directory(folder).exists()) _files.remove(path);
      rethrow;
    }
    _lastSaved = _now();
    _contents[folder] = backup.contents;
    await _tidy(folder);
  }

  Future<String> _freeName(String folder) async {
    final time = _now().toIso8601String();
    final name =
        'Pooks Books auto ${time.substring(0, 10)} '
        '${time.substring(11, 16).replaceFirst(':', '')}';
    var path = join(folder, '$name.zip');
    for (var i = 2; await File(path).exists(); i++) {
      path = join(folder, '$name ($i).zip');
    }
    return path;
  }

  // Keeps the newest ones
  Future<void> _tidy(String folder) async {
    try {
      final here = <String>[];
      for (final path in _files.where((f) => dirname(f) == folder).toList()) {
        if (await File(path).exists()) {
          here.add(path);
          continue;
        }
        final partial = File('$path.part');
        if (await partial.exists()) await partial.delete();
        _files.remove(path);
      }
      for (final path in here.take(here.length > _keep ? here.length - _keep : 0)) {
        await File(path).delete();
        _files.remove(path);
      }
    } on FileSystemException catch (e) {
      // The new backup is safe, and this is tried again after the next one
      debugPrint('Could not remove old backups: $e');
    }
  }
}

// Not in Documents, where macOS would ask for permission
Future<String> _folderAtHome() async {
  final home =
      Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
  return join(
    home ?? (await getApplicationSupportDirectory()).path,
    'Pooks Books Backups',
  );
}
