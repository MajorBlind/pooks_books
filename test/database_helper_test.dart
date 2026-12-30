import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';
import 'package:pooks_rev/database/database_helper.dart';
import 'package:pooks_rev/models/book.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// The table exactly as version 1.0.2 of the app created it
const _v1Table = '''
CREATE TABLE books(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    author TEXT NOT NULL,
    series TEXT,
    status TEXT NOT NULL,
    startDate TEXT,
    finishDate TEXT,
    rating REAL,
    spiceRating INTEGER,
    notes TEXT,
    summary TEXT,
    coverPath TEXT,
    characters TEXT,
    feelings TEXT,
    wouldRecommend INTEGER,
    quote TEXT
    )
''';

final _fullBook = Book(
  id: 1,
  title: "Howl's Moving Castle",
  author: 'Diana Wynne Jones',
  series: 'Howl',
  status: ReadingStatus.read,
  startDate: DateTime(2026, 8, 1),
  finishDate: DateTime(2026, 8, 9),
  rating: 5,
  spiceRating: 1,
  notes: 'Loved it 💕',
  summary: 'A hatter is cursed.',
  coverPath: 'https://example.com/cover.jpg',
  characters: ['Sophie', 'Calcifer'],
  feelings: ['Hopeful', 'cozy'],
  wouldRecommend: true,
  quote: '"I feel ill," he announced.',
);
final _minimalBook = Book(id: 5, title: 'Dune', author: 'Frank Herbert');

void main() {
  late Directory folder;
  late String path;
  final opened = <Database>[];

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('pooks_books_test');
    path = join(folder.path, 'books.db');
  });

  tearDown(() async {
    for (final db in opened) {
      await db.close();
    }
    opened.clear();
    await folder.delete(recursive: true);
  });

  Future<void> createV1Library({String extraSql = ''}) async {
    final db = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => db.execute(_v1Table),
      ),
    );
    await db.insert('books', _fullBook.toMap());
    await db.insert('books', _minimalBook.toMap());
    if (extraSql.isNotEmpty) await db.execute(extraSql);
    await db.close();
  }

  Future<DatabaseHelper> openHelper() async {
    final helper = DatabaseHelper.inFolder(folder.path);
    opened.add(await helper.database);
    return helper;
  }

  List<File> backups() => folder
      .listSync()
      .whereType<File>()
      .where((f) => basename(f.path).contains('backup'))
      .toList();

  Future<List<Map<String, Object?>>> rows(DatabaseHelper helper) async =>
      (await helper.database).query('books', orderBy: 'id');

  test('upgrading a 1.0.2 library keeps every book and field', () async {
    await createV1Library();
    final helper = await openHelper();

    final books = await helper.getAllBooks();
    expect(books.map((b) => b.toMap()), [
      _fullBook.toMap(),
      _minimalBook.toMap(),
    ]);

    final upgraded = await rows(helper);
    expect(upgraded.map((r) => r['uuid']).toSet(), hasLength(2));
    for (final row in upgraded) {
      expect(row['uuid'], matches(RegExp(r'^[0-9a-f-]{36}$')));
      expect(row['updatedAt'], isA<int>());
      expect(row['deletedAt'], isNull);
    }
  });

  test('the backup is a complete 1.0.2 library', () async {
    await createV1Library();
    await openHelper();

    final backup = await databaseFactoryFfi.openDatabase(
      backups().single.path,
      options: OpenDatabaseOptions(readOnly: true),
    );
    opened.add(backup);
    expect(await backup.getVersion(), 1);
    expect(await backup.query('books', orderBy: 'id'), [
      _fullBook.toMap(),
      _minimalBook.toMap(),
    ]);
  });

  test('screens loading together cause one upgrade and one backup', () async {
    await createV1Library();
    final helper = DatabaseHelper.inFolder(folder.path);
    final results = await Future.wait([
      helper.getAllBooks(),
      helper.getAllBooks(),
    ]);
    opened.add(await helper.database);

    expect(results.map((r) => r.length), [2, 2]);
    expect(backups(), hasLength(1));
  });

  test('reopening keeps shared IDs and makes no second backup', () async {
    await createV1Library();
    final first = await openHelper();
    final before = await rows(first);
    await (await first.database).close();

    final second = await openHelper();
    expect(await rows(second), before);
    expect(backups(), hasLength(1));
  });

  test('a failed upgrade leaves the old library unchanged', () async {
    // A name clash makes the upgrade fail at its very last statement
    await createV1Library(extraSql: 'CREATE TABLE books_uuid(x)');
    final helper = DatabaseHelper.inFolder(folder.path);
    await expectLater(helper.getAllBooks(), throwsA(anything));

    final db = await databaseFactoryFfi.openDatabase(path);
    opened.add(db);
    expect(await db.getVersion(), 1);
    final books = await db.query('books');
    expect(books, hasLength(2));
    expect(books.first.containsKey('uuid'), isFalse);
    expect(backups(), hasLength(1));
  });

  test('going back to 1.0.2 and upgrading again works', () async {
    await createV1Library();
    final helper = await openHelper();
    await helper.insertBook(Book(title: 'Emma', author: 'Jane Austen'));
    await helper.deleteBook(1);
    await helper.deleteBook(5);
    final before = await rows(helper);
    await (await helper.database).close();

    // 1.0.2 opens it, marks it as version 1, adds a book and fills in a blank
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => db.execute(_v1Table),
      ),
    );
    expect(await old.getVersion(), 1);
    await old.insert('books', Book(title: 'Ulysses', author: 'Joyce').toMap());
    await old.update(
      'books',
      Book(id: 5, title: 'Persuasion', author: 'Jane Austen').toMap(),
      where: 'id = 5',
    );
    await old.close();

    final again = await openHelper();
    expect((await again.getAllBooks()).map((b) => b.title), [
      'Persuasion',
      'Emma',
      'Ulysses',
    ]);
    final after = await rows(again);
    expect(after.take(3).map((r) => r['uuid']), before.map((r) => r['uuid']));
    expect(after.last['uuid'], isNotNull);
    expect(after.first['deletedAt'], isNotNull);
  });

  test('a library from a newer app version is refused unchanged', () async {
    final db = await (await openHelper()).database;
    await db.setVersion(99);
    await db.close();

    await expectLater(
      DatabaseHelper.inFolder(folder.path).getAllBooks(),
      throwsArgumentError,
    );
    final raw = await databaseFactoryFfi.openDatabase(path);
    opened.add(raw);
    expect(await raw.getVersion(), 99);
  });

  test('a new library has the same columns as an upgraded one', () async {
    final fresh = await openHelper();
    final freshColumns = await (await fresh.database).rawQuery(
      'PRAGMA table_info(books)',
    );
    expect(backups(), isEmpty);
    await (await fresh.database).close();
    await File(path).delete();

    await createV1Library();
    final upgraded = await openHelper();
    expect(
      await (await upgraded.database).rawQuery('PRAGMA table_info(books)'),
      freshColumns,
    );
  });

  test('a library from before goals keeps its books and can hold goals', () async {
    var helper = await openHelper();
    await helper.insertBook(_minimalBook);
    final db = await helper.database;
    final version = await db.getVersion();
    await db.execute('DROP TABLE goals');
    await db.close();
    opened.clear();

    helper = await openHelper();
    expect((await helper.getAllBooks()).single.title, 'Dune');
    expect(await helper.getGoals(), isEmpty);
    await helper.setGoal(2026, 24);
    await helper.setGoal(2026, 30);
    await helper.setGoal(2027, 12);
    await helper.setGoal(2027, null);
    expect(await helper.getGoals(), {2026: 30});
    // So earlier versions of the app can still open it
    expect(await (await helper.database).getVersion(), version);
  });

  test('editing a book updates its time but not its shared ID', () async {
    final helper = await openHelper();
    final saved = await helper.insertBook(
      Book(title: 'Dune', author: 'Frank Herbert'),
    );
    await (await helper.database).update('books', {'updatedAt': 1000});
    final uuid = (await rows(helper)).single['uuid'];
    expect(uuid, isNotNull);

    await helper.updateBook(
      Book(id: saved.id, title: 'Dune', author: 'Frank Herbert', rating: 4),
    );
    final row = (await rows(helper)).single;
    expect(row['uuid'], uuid);
    expect(row['rating'], 4);
    expect(row['updatedAt'], greaterThan(1000));
  });

  test('deleting hides a book and erases what was written', () async {
    await createV1Library();
    final helper = await openHelper();
    final uuid = (await rows(helper)).first['uuid'];

    expect((await helper.deleteBook(1))?.title, _fullBook.title);
    expect(await helper.deleteBook(1), isNull);

    expect((await helper.getAllBooks()).map((b) => b.id), [5]);
    final row = (await rows(helper)).first;
    expect(row['uuid'], uuid);
    expect(row['deletedAt'], isNotNull);
    expect(row['updatedAt'], row['deletedAt']);
    expect(row['title'], '');
    for (final field in ['notes', 'summary', 'quote', 'rating', 'coverPath']) {
      expect(row[field], isNull, reason: field);
    }
    expect(row['characters'], '[]');
    expect(row['feelings'], '[]');
  });
}
