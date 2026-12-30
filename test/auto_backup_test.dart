import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' show basename, join;
import 'package:pooks_rev/database/database_helper.dart';
import 'package:pooks_rev/models/book.dart';
import 'package:pooks_rev/screens/book_list_screen.dart';
import 'package:pooks_rev/services/auto_backup.dart';
import 'package:pooks_rev/services/library_backup.dart';
import 'package:pooks_rev/theme.dart';
import 'package:pooks_rev/widgets/backup_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory root;
  late String own;
  late Directory drive;
  late DatabaseHelper library;
  late DateTime now;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('pooks_auto');
    own = join(root.path, 'own');
    drive = await Directory(join(root.path, 'drive')).create();
    final place = await Directory(join(root.path, 'library')).create();
    library = DatabaseHelper.inFolder(place.path);
    await library.database;
    now = DateTime(2026, 3, 10, 9);
  });
  tearDown(() async {
    await (await library.database).close();
    await root.delete(recursive: true);
  });

  // As if the app was opened again
  Future<AutoBackup> open() async {
    final auto = AutoBackup(library, ownFolder: () async => own, now: () => now);
    await auto.load();
    return auto;
  }

  var added = 0;
  Future<void> addBook() =>
      library.insertBook(Book(title: 'Book ${added++}', author: 'A'));

  List<String> filesIn(String folder) {
    final place = Directory(folder);
    if (!place.existsSync()) return [];
    return [for (final f in place.listSync()) basename(f.path)]..sort();
  }

  test('each frequency is due on the right day', () {
    final last = DateTime(2026, 1, 31, 18);
    expect(BackupFrequency.off.after(last), null);
    expect(BackupFrequency.daily.after(last), DateTime(2026, 2, 1));
    expect(BackupFrequency.weekly.after(last), DateTime(2026, 2, 7));
    expect(BackupFrequency.monthly.after(last), DateTime(2026, 2, 28));
    expect(BackupFrequency.monthly.after(DateTime(2026, 12, 15)), DateTime(2027, 1, 15));
    expect(BackupFrequency.monthly.after(DateTime(2028, 1, 30)), DateTime(2028, 2, 29));
  });

  test('does nothing until turned on, then backs up at once', () async {
    await addBook();
    final auto = await open();
    await auto.check();
    expect(filesIn(own), isEmpty);

    await auto.setFrequency(BackupFrequency.weekly);
    expect(filesIn(own), ['Pooks Books auto 2026-03-10 0900.zip']);
    expect(auto.problem, null);
    final saved = await LibraryBackup.read(
      await File(join(own, filesIn(own).single)).readAsBytes(),
    );
    expect(saved.library.books, hasLength(1));

    await auto.setFrequency(BackupFrequency.off);
    now = now.add(const Duration(days: 60));
    await addBook();
    await auto.check();
    expect(filesIn(own), hasLength(1));
  });

  test('a backup is made when due, including after the app was closed', () async {
    await addBook();
    await (await open()).setFrequency(BackupFrequency.weekly);
    await addBook();
    now = DateTime(2026, 3, 16, 23);
    await (await open()).check();
    expect(filesIn(own), hasLength(1));
    now = DateTime(2026, 3, 17, 8);
    final auto = await open();
    expect(auto.frequency, BackupFrequency.weekly);
    await auto.check();
    expect(filesIn(own), hasLength(2));
    // Daily makes the next one due sooner
    await addBook();
    now = DateTime(2026, 3, 18, 8);
    await auto.check();
    expect(filesIn(own), hasLength(2));
    await auto.setFrequency(BackupFrequency.daily);
    expect(filesIn(own), hasLength(3));
  });

  test('a clock that was once wrong does not stop backups', () async {
    await addBook();
    final auto = await open();
    now = DateTime(2030);
    await auto.setFrequency(BackupFrequency.daily);
    now = DateTime(2026, 3, 11);
    await addBook();
    await auto.check();
    expect(filesIn(own), hasLength(2));
  });

  test('an unchanged or empty library is not backed up again', () async {
    final auto = await open();
    await auto.setFrequency(BackupFrequency.daily);
    expect(filesIn(own), isEmpty);
    expect(auto.problem, null);
    await addBook();
    await auto.check();
    expect(filesIn(own), hasLength(1));
    expect(auto.nothingNew, false);

    now = now.add(const Duration(days: 1));
    await auto.check();
    expect(filesIn(own), hasLength(1));
    expect(auto.nothingNew, true);

    // Unless the file is gone
    await File(join(own, filesIn(own).single)).delete();
    now = now.add(const Duration(days: 1));
    await auto.check();
    expect(filesIn(own), hasLength(1));

    await library.deleteBook((await library.getAllBooks()).single.id!);
    now = now.add(const Duration(days: 1));
    await auto.check();
    expect(filesIn(own), hasLength(1));
  });

  test('keeps the newest 10 and never removes other files', () async {
    await addBook();
    final auto = await open();
    await Directory(own).create();
    // From another computer, and one saved by hand
    const others = ['Pooks Books 2020-01-01.zip', 'Pooks Books auto 2020-01-01 0900.zip'];
    for (final name in others) {
      await File(join(own, name)).writeAsString('mine');
    }
    await auto.setFrequency(BackupFrequency.daily);
    for (var i = 0; i < 13; i++) {
      now = now.add(const Duration(days: 1));
      await addBook();
      await auto.check();
    }
    final files = filesIn(own);
    expect(files, containsAll(others));
    expect(files, hasLength(12));
    expect(files, contains('Pooks Books auto 2026-03-23 0900.zip'));
    expect(files, contains('Pooks Books auto 2026-03-14 0900.zip'));
    expect(files, isNot(contains('Pooks Books auto 2026-03-13 0900.zip')));
  });

  test('two backups in the same minute are both kept', () async {
    await addBook();
    final auto = await open();
    await auto.setFrequency(BackupFrequency.daily);
    await auto.setFrequency(BackupFrequency.off);
    await addBook();
    await auto.setFrequency(BackupFrequency.daily);
    expect(filesIn(own), [
      'Pooks Books auto 2026-03-10 0900 (2).zip',
      'Pooks Books auto 2026-03-10 0900.zip',
    ]);
  });

  group('a drive', () {
    late AutoBackup auto;

    setUp(() async {
      await addBook();
      auto = await open();
      await auto.setFrequency(BackupFrequency.daily);
      await auto.setFolder('${drive.path}/');
      await addBook();
    });
    Future<void> unplug() => drive.rename(join(root.path, 'away'));
    Future<void> plugIn() =>
        Directory(join(root.path, 'away')).rename(drive.path);

    test('is used once chosen', () async {
      expect(filesIn(drive.path), hasLength(1));
      expect(auto.folderInUse, drive.path);
    });

    test('that is away gets a stand-in, then a fresh backup when back', () async {
      await unplug();
      // Not due, so there's nothing to worry about yet
      await auto.check();
      expect(auto.problem, null);

      now = now.add(const Duration(days: 1));
      await auto.check();
      expect(auto.problem, contains("can't be found"));
      expect(auto.problem, contains('saved on this computer instead'));
      expect(auto.folderInUse, own);
      expect(filesIn(own), hasLength(2));
      expect(drive.existsSync(), false);

      // The hourly checks don't pile up files, even after a restart
      await addBook();
      auto = await open();
      now = now.add(const Duration(hours: 1));
      await auto.check();
      expect(filesIn(own), hasLength(2));
      expect(auto.problem, contains('saved on this computer instead'));

      // Back before the next one is due
      await plugIn();
      now = now.add(const Duration(hours: 1));
      await auto.check();
      expect(auto.problem, null);
      expect(filesIn(drive.path), hasLength(2));
      final newest = File(join(drive.path, filesIn(drive.path).last));
      final books = (await LibraryBackup.read(await newest.readAsBytes())).library.books;
      expect(books, hasLength(3));
      expect(auto.folderInUse, drive.path);
    });

    test('that stays away keeps getting stand-ins, and a note after two weeks', () async {
      await unplug();
      for (var i = 0; i < 14; i++) {
        now = now.add(const Duration(days: 1));
        await addBook();
        await auto.check();
        expect(auto.showNote, false);
      }
      expect(filesIn(own), hasLength(10));
      now = now.add(const Duration(days: 1));
      await auto.check();
      expect(auto.showNote, true);
      await auto.dismissNote();
      auto = await open();
      await auto.check();
      expect(auto.showNote, false);
      expect(auto.problem, isNotNull);
    });

    test('that cannot be written to says why and leaves nothing behind', () async {
      final before = filesIn(drive.path);
      await Process.run('chmod', ['555', drive.path]);
      now = now.add(const Duration(days: 1));
      await auto.check();
      await Process.run('chmod', ['755', drive.path]);
      expect(auto.problem, contains('Permission denied'));
      expect(auto.problem, contains('saved on this computer instead'));
      expect(filesIn(drive.path), before);
      expect(filesIn(own), hasLength(2));
      await auto.check();
      expect(auto.problem, null);
      expect(filesIn(drive.path), hasLength(2));
    }, skip: Platform.isWindows);

    test('and this computer both failing leaves the backup due', () async {
      await unplug();
      await Directory(own).delete(recursive: true);
      await File(own).writeAsString('in the way');
      now = now.add(const Duration(days: 1));
      await auto.check();
      expect(auto.problem, isNot(contains('instead')));
      await File(own).delete();
      await auto.check();
      expect(auto.problem, contains('instead'));
      expect(filesIn(own), hasLength(1));
    });

    test('replaced by another folder clears the problem', () async {
      await unplug();
      now = now.add(const Duration(days: 1));
      await auto.check();
      final other = await Directory(join(root.path, 'other')).create();
      await auto.setFolder(other.path);
      expect(auto.problem, null);
      expect(filesIn(other.path), hasLength(1));
    });

    test('is named when it is a Mac drive', () async {
      await auto.setFolder('/Volumes/Pooks Test Drive/Books');
      expect(auto.problem, startsWith('Your backup drive "Pooks Test Drive" isn\'t connected.'));
      expect(Directory('/Volumes/Pooks Test Drive').existsSync(), false);
    }, skip: !Platform.isMacOS);
  });

  group('pages', () {
    // Each step of saving a file needs its own turn
    Future<void> settle(WidgetTester tester, [AutoBackup? auto]) async {
      for (var i = 0; i < 100 && (i < 8 || (auto?.running ?? false)); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    testWidgets('turning it on, changing folder and trying again', (tester) async {
      tester.view.physicalSize = const Size(900, 1300);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final picker = _FakePicker();
      final auto = (await tester.runAsync(() async {
        await addBook();
        return open();
      }))!;
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: BackupPanel(library: library, automatic: auto, picker: picker),
          ),
        ),
      ));
      await settle(tester, auto);
      expect(find.text('Change folder'), findsNothing);
      await tester.tap(find.text('Weekly'));
      await settle(tester, auto);
      expect(find.text('Last automatic backup: ${_day(now)}.'), findsOneWidget);
      expect(find.text(own), findsOneWidget);

      await tester.tap(find.text('Change folder'));
      await settle(tester, auto);
      expect(find.text(own), findsOneWidget);
      picker.folder = join(root.path, 'gone');
      await tester.tap(find.text('Change folder'));
      await settle(tester, auto);
      expect(find.textContaining("can't be found"), findsOneWidget);
      await tester.tap(find.text('Open folder'));
      await settle(tester, auto);
      expect(picker.shown, own);

      Directory(picker.folder!).createSync();
      await tester.tap(find.text('Try again'));
      await settle(tester, auto);
      expect(find.textContaining("can't be found"), findsNothing);
      expect(filesIn(picker.folder!), hasLength(1));
      await tester.tap(find.text('Off'));
      await settle(tester, auto);
      expect(find.text('Change folder'), findsNothing);
    });

    testWidgets('the library shows a note that can be dismissed', (tester) async {
      tester.view.physicalSize = const Size(1000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var opened = 0;
      final auto = (await tester.runAsync(() async {
        await addBook();
        final auto = await open();
        await auto.setFrequency(BackupFrequency.weekly);
        await auto.setFolder(join(root.path, 'gone'));
        return auto;
      }))!;
      Future<void> show() async {
        await tester.pumpWidget(MaterialApp(
          key: UniqueKey(),
          theme: buildTheme(),
          home: BookListScreen(library: library, backup: auto, onOpenAccount: () => opened++),
        ));
        await settle(tester);
      }

      await show();
      expect(find.text('See backups'), findsNothing);
      now = now.add(const Duration(days: 14));
      await show();
      await tester.tap(find.text('See backups'));
      expect(opened, 1);
      await tester.tap(find.byIcon(Icons.close));
      await settle(tester);
      expect(find.text('See backups'), findsNothing);
    });
  });
}

String _day(DateTime date) =>
    date.year == DateTime.now().year ? 'March 10' : 'March 10, ${date.year}';

class _FakePicker extends FilePicker {
  String? folder;
  String? shown;

  @override
  Future<String?> chooseFolder() async => folder;

  @override
  Future<void> showFolder(String path) async => shown = path;
}
