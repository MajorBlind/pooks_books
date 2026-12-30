import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/database_helper.dart';
import '../dates.dart';
import '../services/auto_backup.dart';
import '../services/library_backup.dart';
import '../services/picture_store.dart';
import '../services/spreadsheet.dart';
import '../theme.dart';
import 'choice_pills.dart';
import 'panel.dart';

const _lastBackupKey = 'lastBackup';

const _backups = XTypeGroup(
  label: 'Backups',
  extensions: ['zip'],
  mimeTypes: ['application/zip'],
  uniformTypeIdentifiers: ['public.zip-archive'],
);
const _spreadsheets = XTypeGroup(
  label: 'Spreadsheets',
  extensions: ['csv'],
  mimeTypes: ['text/csv'],
  uniformTypeIdentifiers: ['public.comma-separated-values-text'],
);

// Asks the user about files. Gives null when the user cancels.
class FilePicker {
  const FilePicker();

  Future<String?> whereToSave(String name) async {
    final extension = name.split('.').last;
    final path = (await getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: [extension == 'zip' ? _backups : _spreadsheets],
    ))?.path;
    // Not every system adds it when the user types a name without one
    return path == null || path.toLowerCase().endsWith('.$extension')
        ? path
        : '$path.$extension';
  }

  Future<Uint8List?> openBackup() async =>
      (await openFile(acceptedTypeGroups: const [_backups]))?.readAsBytes();

  Future<String?> chooseFolder() => getDirectoryPath(
    confirmButtonText: 'Back up here',
    canCreateDirectories: true,
  );

  Future<void> showFolder(String path) async {
    final program = Platform.isMacOS
        ? 'open'
        : Platform.isWindows
        ? 'explorer'
        : 'xdg-open';
    await Process.run(program, [path]);
  }
}

// Saves the library to a file, and brings back what's missing from one
class BackupPanel extends StatefulWidget {
  // Tests pass their own; the app uses the shared ones
  final DatabaseHelper? library;
  final PictureStore? pictures;
  final AutoBackup? automatic;
  final FilePicker picker;
  // Brings in the latest online books. Null while signed out.
  final Future<void> Function()? syncFirst;

  const BackupPanel({
    super.key,
    this.library,
    this.pictures,
    this.automatic,
    this.picker = const FilePicker(),
    this.syncFirst,
  });

  @override
  State<BackupPanel> createState() => _BackupPanelState();
}

class _BackupPanelState extends State<BackupPanel> {
  DatabaseHelper get _library => widget.library ?? DatabaseHelper.instance;
  PictureStore? get _pictures => widget.pictures ?? PictureStore.shared;

  AutoBackup get _automatic => widget.automatic ?? AutoBackup.instance;

  DateTime? _lastBackup;
  bool _busy = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _loadLastBackup();
  }

  Future<void> _loadLastBackup() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_lastBackupKey);
      final time = saved == null ? null : DateTime.tryParse(saved);
      if (time != null && mounted) setState(() => _lastBackup = time);
    } catch (e) {
      debugPrint('Could not read the last backup date: $e');
    }
  }

  // Runs one action at a time. It gives the message to show, or null if the
  // user changed their mind.
  Future<void> _run(Future<String?> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    String? notice;
    String? error;
    try {
      notice = await action();
    } on BackupError catch (e) {
      error = e.message;
    } on FileSystemException catch (e) {
      error = "The file couldn't be opened or saved. "
          '${e.osError?.message ?? e.message}';
    } catch (e) {
      error = 'Something went wrong: $e';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _notice = notice;
      _error = error;
    });
  }

  static String _count(int count, String thing) =>
      '$count $thing${count == 1 ? '' : 's'}';

  static String _today() => DateTime.now().toIso8601String().substring(0, 10);

  Future<String?> _save() async {
    if ((await _library.getAllBooks()).isEmpty) {
      return 'There are no books to back up yet.';
    }
    final path = await widget.picker.whereToSave('Pooks Books ${_today()}.zip');
    if (path == null) return null;
    final backup = await LibraryBackup.create(_library, _pictures);
    await writeWhole(path, backup.bytes);

    final now = DateTime.now();
    if (mounted) setState(() => _lastBackup = now);
    try {
      await (await SharedPreferences.getInstance())
          .setString(_lastBackupKey, now.toIso8601String());
    } catch (e) {
      debugPrint('Could not save the last backup date: $e');
    }
    final missing = backup.missingPictures;
    return [
      '${_count(backup.books, 'book')} backed up.',
      if (missing > 0)
        "${_count(missing, 'picture')} couldn't be included, because "
            "${missing == 1 ? "it isn't" : "they aren't"} on this computer.",
    ].join(' ');
  }

  Future<String?> _export() async {
    final books = await _library.getAllBooks();
    if (books.isEmpty) return 'There are no books to export yet.';
    final path = await widget.picker.whereToSave('Pooks Books ${_today()}.csv');
    if (path == null) return null;
    await writeWhole(path, librarySpreadsheet(books));
    return '${_count(books.length, 'book')} exported.';
  }

  Future<String?> _restore() async {
    final bytes = await widget.picker.openBackup();
    if (bytes == null) return null;
    final backup = await LibraryBackup.read(bytes);

    // Otherwise books that are only online would look like they're missing
    var onlineIsKnown = false;
    if (widget.syncFirst case final sync?) {
      try {
        await sync();
        onlineIsKnown = true;
      } catch (_) {
        // Such as being offline. Restoring still works, and the newest version
        // of each book is kept when syncing works again.
      }
    }

    final missing = await _library.restore(backup.library, preview: true);
    if (!mounted || !await _confirmRestore(backup, missing)) return null;
    final added = await backup.restoreTo(
      _library,
      _pictures,
      onlineIsKnown: onlineIsKnown,
    );
    return '${_describe(added)} added.';
  }

  static String _describe(RestoreCount count) => [
    if (count.books > 0) _count(count.books, 'book'),
    if (count.goals > 0) _count(count.goals, 'reading goal'),
  ].join(' and ');

  Future<bool> _confirmRestore(LibraryBackup backup, RestoreCount missing) async {
    final total = backup.library.books.length;
    final here = total - missing.books;
    final nothing = missing.books == 0 && missing.goals == 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Backup from ${friendlyDate(backup.created)}'),
        content: SizedBox(
          width: 380,
          child: Text(
            [
              'It has ${_count(total, 'book')}.'
                  '${here > 0 ? ' $here ${here == 1 ? 'is' : 'are'} already here.' : ''}',
              if (nothing)
                'Nothing is missing from your library.'
              else
                '${_describe(missing)} will be added. The books you have now '
                    'stay as they are.',
            ].join('\n\n'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(nothing ? 'Done' : 'Cancel'),
          ),
          if (!nothing)
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Restore'),
            ),
        ],
      ),
    );
    return confirmed == true;
  }

  static DateTime? _newest(DateTime? a, DateTime? b) =>
      a == null || (b != null && b.isAfter(a)) ? b : a;

  Future<String?> _changeFolder() async {
    final path = await widget.picker.chooseFolder();
    if (path != null) await _automatic.setFolder(path);
    return null;
  }

  Future<String?> _openFolder() async {
    final path = _automatic.folderInUse;
    if (!await Directory(path).exists()) {
      return 'There is nothing in the backup folder yet.';
    }
    await widget.picker.showFolder(path);
    return null;
  }

  Widget _buildAutomatic(TextStyle quiet) {
    final auto = _automatic;
    final on = auto.frequency != BackupFrequency.off;
    final idle = !_busy && !auto.running;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Automatic backups', style: heading(20)),
        const SizedBox(height: 8),
        Text(
          "Made while the app is open. If one is missed, it's made the next "
          'time you open the app. The newest 10 are kept.',
          style: quiet,
        ),
        const SizedBox(height: 14),
        ChoicePills(
          choices: [for (final f in BackupFrequency.values) (f, f.label)],
          chosen: auto.frequency,
          onChosen: auto.setFrequency,
        ),
        if (on) ...[
          const SizedBox(height: 18),
          if (auto.problem case final problem? when !auto.running) ...[
            Text(problem, style: TextStyle(color: context.colors.danger)),
            TextButton.icon(
              onPressed: idle ? auto.check : null,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ] else
            Text(
              auto.running
                  ? 'Backing up...'
                  : auto.lastSaved == null
                  ? 'The first backup will be made once you have a book.'
                  : 'Last automatic backup: ${friendlyDate(auto.lastSaved!)}.'
                        '${auto.nothingNew ? ' Nothing has changed since.' : ''}',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          const SizedBox(height: 14),
          const Text('Backup folder'),
          const SizedBox(height: 2),
          SelectableText(auto.folder, style: quiet),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              OutlinedButton.icon(
                onPressed: idle ? () => _run(_changeFolder) : null,
                icon: const Icon(Icons.drive_file_move_outlined),
                label: const Text('Change folder'),
              ),
              TextButton.icon(
                onPressed: idle ? () => _run(_openFolder) : null,
                icon: const Icon(Icons.folder_open),
                label: const Text('Open folder'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'An external drive, or a folder that syncs such as iCloud Drive, '
            'keeps your books safe even if something happens to this computer.',
            style: quiet,
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final quiet = TextStyle(color: context.colors.muted, fontSize: 16);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Backup', style: heading(24)),
          const SizedBox(height: 8),
          Text(
            'Keep your books, cover pictures and reading goals in one file. '
            "The file isn't locked, so anyone you give it to can read it.",
            style: quiet,
          ),
          const SizedBox(height: 14),
          ListenableBuilder(
            listenable: _automatic,
            builder: (context, _) {
              final last = _newest(_lastBackup, _automatic.lastSaved);
              return Text(
                last == null
                    ? 'Not backed up yet'
                    : 'Last backup: ${friendlyDate(last)}',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              );
            },
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              ElevatedButton.icon(
                onPressed: _busy ? null : () => _run(_save),
                icon: const Icon(Icons.save_alt),
                label: Text(_busy ? 'Please wait...' : 'Save a backup'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _run(_restore),
                icon: const Icon(Icons.restore),
                label: const Text('Restore a backup'),
              ),
            ],
          ),
          if (_error ?? _notice case final message?)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                message,
                style: _error == null
                    ? null
                    : TextStyle(color: context.colors.danger),
              ),
            ),
          Divider(height: 48, thickness: 2, color: context.colors.line),
          ListenableBuilder(
            listenable: _automatic,
            builder: (context, _) => _buildAutomatic(quiet),
          ),
          Divider(height: 48, thickness: 2, color: context.colors.line),
          Text(
            'A spreadsheet is for reading or printing. It has no pictures and '
            "can't be restored.",
            style: quiet,
          ),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: _busy ? null : () => _run(_export),
            icon: const Icon(Icons.table_chart_outlined),
            label: const Text('Export as a spreadsheet'),
          ),
        ],
      ),
    );
  }
}
