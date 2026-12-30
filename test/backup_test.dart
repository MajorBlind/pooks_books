import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' show join;
import 'package:pooks_rev/database/database_helper.dart';
import 'package:pooks_rev/models/book.dart';
import 'package:pooks_rev/models/cover_color.dart';
import 'package:pooks_rev/services/library_backup.dart';
import 'package:pooks_rev/services/picture_store.dart';
import 'package:pooks_rev/services/spreadsheet.dart';
import 'package:pooks_rev/theme.dart';
import 'package:pooks_rev/widgets/backup_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _picture = '11111111-2222-4333-8444-555555555555.jpg';
final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);

final _full = Book(
  title: 'A Court of Mist and Fury',
  author: 'Sarah J. Maas',
  series: 'ACOTAR',
  seriesNumber: 2.5,
  status: ReadingStatus.read,
  startDate: DateTime(2026, 1, 2),
  finishDate: DateTime(2026, 2, 3),
  rating: 5,
  spiceRating: 4,
  notes: 'Loved it.\n"Really" 💕 é',
  summary: 'The plot',
  quote: 'To the stars',
  coverPath: PictureStore.addressOf(_picture),
  coverColor: CoverColor.values.last,
  characters: ['Rhysand', 'Feyre'],
  feelings: ['Hopeful'],
  wouldRecommend: true,
);

void main() {
  late Directory folder;
  late int clock;
  final open = <DatabaseHelper>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    folder = await Directory.systemTemp.createTemp('pooks_backup');
    clock = 1000;
  });
  tearDown(() async {
    for (final library in open) {
      await (await library.database).close();
    }
    open.clear();
    await folder.delete(recursive: true);
  });

  Future<(DatabaseHelper, PictureStore)> computer(String name) async {
    final place = await Directory(join(folder.path, name)).create();
    final library = DatabaseHelper.inFolder(place.path, now: () => clock);
    open.add(library);
    await library.database;
    return (library, PictureStore(Directory(join(place.path, 'pictures'))));
  }

  // Everything about the books except the IDs only this device uses
  Future<List<Map<String, Object?>>> contents(DatabaseHelper library) async =>
      (await library.copyForBackup()).books;

  Future<List<String>> titles(DatabaseHelper library) async =>
      [for (final b in await library.getAllBooks()) b.title];

  Future<LibraryBackup> backUp(DatabaseHelper library, PictureStore pictures) async =>
      LibraryBackup.read((await LibraryBackup.create(library, pictures)).bytes);

  test('a backup restored into an empty library matches in every detail', () async {
    final (first, firstPictures) = await computer('a');
    await first.insertBook(_full);
    await first.insertBook(Book(title: 'Emma', author: 'Jane Austen'));
    await first.setGoal(2026, 30);
    await firstPictures.save(_picture, _jpeg);

    final (second, secondPictures) = await computer('b');
    clock = 9000;
    final backup = await backUp(first, firstPictures);
    final added = await backup.restoreTo(second, secondPictures, onlineIsKnown: false);
    expect((added.books, added.goals), (2, 1));
    expect(await contents(second), await contents(first));
    expect((await second.getAllBooks()).first.toMap(), {..._full.toMap(), 'id': 1});
    expect(await second.getGoals(), {2026: 30});
    expect(await secondPictures.file(_picture).readAsBytes(), _jpeg);

    // Again changes nothing
    final again = await backup.restoreTo(second, secondPictures, onlineIsKnown: false);
    expect((again.books, again.goals), (0, 0));
    expect(await contents(second), await contents(first));
  });

  test('only missing books come back, and newer writing is kept', () async {
    final (library, pictures) = await computer('a');
    final kept = await library.insertBook(Book(title: 'Emma', author: 'Jane Austen', notes: 'Old'));
    final gone = await library.insertBook(Book(title: 'Dune', author: 'Frank Herbert', notes: 'Sand'));
    await library.setGoal(2025, 12);
    await library.setGoal(2026, 30);
    final backup = await backUp(library, pictures);

    clock = 2000;
    await library.updateBook(Book.fromMap({...kept.toMap(), 'notes': 'New'}));
    await library.deleteBook(gone.id!);
    await library.insertBook(Book(title: 'Later', author: 'Someone'));
    await library.setGoal(2025, null);
    await library.setGoal(2026, 40);

    final preview = await library.restore(backup.library, preview: true);
    expect((preview.books, preview.goals), (1, 1));
    expect(await titles(library), ['Emma', 'Later']);

    await backup.restoreTo(library, pictures, onlineIsKnown: false);
    final notes = {for (final b in await library.getAllBooks()) b.title: b.notes};
    expect(notes, {'Emma': 'New', 'Dune': 'Sand', 'Later': null});
    expect(await library.getGoals(), {2025: 12, 2026: 40});
    // Newer than the deletion, so it reaches other computers
    final dune = (await library.unsentBooks()).firstWhere((b) => b['title'] == 'Dune');
    expect(dune['updatedAt'], greaterThan(2000));
  });

  test('a book typed in again counts as here, but a reread is kept', () async {
    final (first, pictures) = await computer('a');
    await first.insertBook(Book(title: 'Emma', author: 'Jane Austen', notes: 'First'));
    await first.insertBook(Book(title: 'Emma', author: 'Jane Austen', notes: 'Second'));
    final backup = await backUp(first, pictures);
    final (second, _) = await computer('b');
    await second.insertBook(Book(title: 'emma ', author: 'Jane Austen'));
    expect((await second.restore(backup.library)).books, 1);
    expect(await second.getAllBooks(), hasLength(2));
  });

  test('a restored book is dated so that syncing keeps the right version', () async {
    final (first, pictures) = await computer('a');
    await first.insertBook(Book(title: 'Emma', author: 'Jane Austen'));
    final backup = await backUp(first, pictures);
    clock = 5000;
    // Not synced: a newer online version must still win
    final (offline, _) = await computer('b');
    await offline.restore(backup.library);
    expect((await contents(offline)).single['updatedAt'], 1000);
    // Synced: it was deleted online, so this must win
    final (synced, _) = await computer('c');
    await synced.restore(backup.library, onlineIsKnown: true);
    expect((await contents(synced)).single['updatedAt'], 5000);
  });

  test('damaged and unrelated files are refused', () async {
    final (library, pictures) = await computer('a');
    await library.insertBook(_full);
    await pictures.save(_picture, _jpeg);
    final good = (await LibraryBackup.create(library, pictures)).bytes;

    Uint8List zip(Object? list) => ZipEncoder().encodeBytes(
      Archive()..add(ArchiveFile.bytes('library.json', utf8.encode(jsonEncode(list)))),
    );
    Map<String, Object?> list(Object? books, {int version = 1}) => {
      'format': 'pooks-books-backup',
      'version': version,
      'created': '2026-12-30T00:00:00Z',
      'books': books,
      'goals': <Object>[],
    };
    final flipped = Uint8List.fromList(good);
    flipped[60] ^= 0xFF;
    for (final (bytes, message) in [
      (Uint8List(0), "couldn't be read"),
      (Uint8List.fromList(utf8.encode('Not a zip')), "couldn't be read"),
      (Uint8List.sublistView(good, 0, good.length ~/ 2), "couldn't be read"),
      (flipped, "couldn't be read"),
      (ZipEncoder().encodeBytes(Archive()..add(ArchiveFile.string('a.txt', 'a'))), "isn't a"),
      (zip({'format': 'other'}), "isn't a"),
      (zip(list(<Object>[], version: 2)), 'newer version'),
      (zip(list([{'uuid': 'x', 'title': 'A'}])), 'damaged'),
      (zip(list('books')), 'damaged'),
    ]) {
      await expectLater(
        LibraryBackup.read(bytes),
        throwsA(isA<BackupError>().having((e) => e.message, 'message', contains(message))),
        reason: message,
      );
    }
  });

  test('odd picture names in a backup are ignored', () async {
    final (library, pictures) = await computer('a');
    await library.insertBook(_full);
    await pictures.save(_picture, _jpeg);
    final archive = ZipDecoder().decodeBytes((await LibraryBackup.create(library, pictures)).bytes)
      ..add(ArchiveFile.bytes('pictures/../../evil.jpg', _jpeg))
      ..add(ArchiveFile.bytes('pictures/${_picture.replaceFirst('1', '2')}', utf8.encode('text')));
    final backup = await LibraryBackup.read(ZipEncoder().encodeBytes(archive));
    expect(backup.pictures.keys, [_picture]);
  });

  test('pictures that have not arrived are counted', () async {
    final (library, pictures) = await computer('a');
    await library.insertBook(_full);
    expect((await LibraryBackup.create(library, pictures)).missingPictures, 1);
  });

  test('the spreadsheet has every column and awkward text is safe', () {
    final csv = utf8.decode(librarySpreadsheet([
      _full,
      Book(title: '=1+1', author: 'A, B'),
    ]).sublist(3));
    expect(csv, startsWith('Title,Author,Series,Book #,Status'));
    expect(csv, contains('A Court of Mist and Fury,Sarah J. Maas,ACOTAR,2.5,Read,2026-01-02,2026-02-03,5,4,Yes'));
    expect(csv, contains('"Loved it.\n""Really"" 💕 é"'));
    expect(csv, contains('\'=1+1,"A, B",,,Want to read'));
  });

  group('panel', () {
    testWidgets('saves, then restores a deleted book after asking', (tester) async {
      tester.view.physicalSize = const Size(900, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final picker = _FakePicker(folder);
      late DatabaseHelper library;
      late PictureStore pictures;
      late Book book;
      await tester.runAsync(() async {
        (library, pictures) = await computer('a');
        await library.insertBook(Book(title: 'Emma', author: 'Jane Austen'));
        book = await library.insertBook(Book(title: 'Dune', author: 'Frank Herbert'));
      });
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
          await tester.pump();
        }
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: BackupPanel(
              library: library,
              pictures: pictures,
              picker: picker,
              syncFirst: () async => throw StateError('offline'),
            ),
          ),
        ),
      ));
      await settle();
      expect(find.text('Not backed up yet'), findsOneWidget);
      picker.cancel = true;
      await tester.tap(find.text('Save a backup'));
      await settle();
      expect(find.text('Not backed up yet'), findsOneWidget);
      picker.cancel = false;
      await tester.tap(find.text('Save a backup'));
      await settle();
      expect(find.text('2 books backed up.'), findsOneWidget);
      expect(find.textContaining('Last backup:'), findsOneWidget);

      await tester.runAsync(() => library.deleteBook(book.id!));
      await tester.tap(find.text('Restore a backup'));
      await settle();
      expect(find.textContaining('It has 2 books. 1 is already here.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle();
      expect(await tester.runAsync(() => titles(library)), ['Emma']);

      await tester.tap(find.text('Restore a backup'));
      await settle();
      await tester.tap(find.text('Restore'));
      await settle();
      expect(find.text('1 book added.'), findsOneWidget);
      expect(await tester.runAsync(() => titles(library)), ['Emma', 'Dune']);

      await tester.tap(find.text('Restore a backup'));
      await settle();
      expect(find.textContaining('Nothing is missing'), findsOneWidget);
      expect(find.text('Restore'), findsNothing);
      await tester.tap(find.text('Done'));
      await settle();

      await tester.tap(find.text('Export as a spreadsheet'));
      await settle();
      expect(find.text('2 books exported.'), findsOneWidget);
      expect(folder.listSync().map((f) => f.path).where((p) => p.endsWith('.part')), isEmpty);
    });
  });
}

class _FakePicker extends FilePicker {
  final Directory folder;
  bool cancel = false;

  _FakePicker(this.folder);

  @override
  Future<String?> whereToSave(String name) async =>
      cancel ? null : join(folder.path, name.endsWith('zip') ? 'b.zip' : 'b.csv');

  @override
  Future<Uint8List?> openBackup() => File(join(folder.path, 'b.zip')).readAsBytes();
}
