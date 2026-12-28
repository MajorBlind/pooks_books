// File systems access
import 'dart:io';
// Desktop SQLite bridge
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
// File path helper
import 'package:path/path.dart';
// Book model
import '../models/book.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

// Version 2 added the sync columns: uuid, updatedAt and deletedAt
const _schemaVersion = 2;

// Singleton pattern - Assures only one database connection open for entire app
class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();

  // Folder holding books.db. Null means the app's own support folder.
  final String? _folder;
  // Holds the pending open, so screens loading together share one upgrade
  Future<Database>? _database;

  DatabaseHelper._init() : _folder = null;

  @visibleForTesting
  DatabaseHelper.inFolder(String folder) : _folder = folder;

    // Getter function for database
    Future<Database> get database async{
        final opening = _database ??= _initDB('books.db');
        try {
            return await opening;
        } catch (_) {
            // Forget a failed open so the next call can try again
            if (identical(_database, opening)) _database = null;
            rethrow;
        }
    }

    // Initializes database
    Future<Database> _initDB(String fileName) async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    final folder = _folder ?? (await getApplicationSupportDirectory()).path;
    final path = join(folder, fileName);

    await _backUpBeforeUpgrade(path);

    return await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _schemaVersion,
        onCreate: _createDB,
        onUpgrade: _upgradeDB,
        // Without this, a library from a newer app would be opened and
        // silently marked as an older version
        onDowngrade: onDatabaseVersionChangeError,
      ),
    );
  }

    // Copies an older database before it is upgraded.
    // If this fails, the upgrade doesn't run.
    Future<void> _backUpBeforeUpgrade(String path) async{
        if (!await File(path).exists()) return;

        final db = await databaseFactory.openDatabase(
          path,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        try {
            final version = await db.getVersion();
            if (version == 0 || version >= _schemaVersion) return;

            final time = DateTime.now().millisecondsSinceEpoch;
            final backupPath = join(dirname(path), 'books-v$version-backup-$time.db');
            // Unlike a file copy, this includes changes still in SQLite's journal
            await db.execute('VACUUM INTO ?', [backupPath]);
        } finally {
            await db.close();
        }
    }

    // sqflite runs this in a transaction, so a failure leaves the old version intact
    Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async{
        if (oldVersion < 2) await _addSyncColumns(db);
    }

    // uuid: the same on every device, unlike id
    // updatedAt: last edit, in milliseconds since 1970 (UTC)
    // deletedAt: set when a book is deleted, so the deletion can sync too
    //
    // Must be safe to repeat: app version 1.0.2 opens an upgraded library and
    // marks it as version 1 again, leaving these columns in place.
    Future<void> _addSyncColumns(Database db) async{
        final info = await db.rawQuery('PRAGMA table_info(books)');
        final existing = info.map((column) => column['name']).toSet();
        const syncColumns = {
          'uuid': 'TEXT',
          'updatedAt': 'INTEGER',
          'deletedAt': 'INTEGER',
        };
        for (final MapEntry(key: name, value: type) in syncColumns.entries) {
            if (!existing.contains(name)) {
                await db.execute('ALTER TABLE books ADD COLUMN $name $type');
            }
        }

        final now = _now();
        // 1.0.2 shows deleted books as blank ones. If someone filled one in,
        // treat it as a book again instead of hiding what they wrote.
        await db.update(
          'books',
          {'deletedAt': null, 'updatedAt': now},
          where: "deletedAt IS NOT NULL AND title <> ''",
        );
        final missingId = await db.query(
          'books',
          columns: ['id'],
          where: 'uuid IS NULL',
        );
        for (final row in missingId) {
            await db.update(
              'books',
              {'uuid': const Uuid().v4(), 'updatedAt': now},
              where: 'id = ?',
              whereArgs: [row['id']],
            );
        }
        await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS books_uuid ON books(uuid)');
    }

    int _now() => DateTime.now().millisecondsSinceEpoch;

    // Defines 'books' table
    Future<void> _createDB(Database db, int version) async{
        await db.execute('''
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
        ''');
        await _addSyncColumns(db);
    }

    // Method to actually save Book to database
    Future<Book> insertBook(Book book) async{
        final db = await database;
        final id = await db.insert('books', {
          ...book.toMap(),
          'uuid': const Uuid().v4(),
          'updatedAt': _now(),
        });
        return book.toMap()['id'] == null
            ? Book.fromMap({...book.toMap(), 'id': id})
            : book;
    }

    // Reads every saved book back out of the database
    Future<List<Book>> getAllBooks() async{
      final db = await database;
      final result = await db.query('books', where: 'deletedAt IS NULL');
      return result.map((map) => Book.fromMap(map)).toList();
    }

    // Takes book object to overwrite matching database row with new values
    Future<int> updateBook(Book book) async{
      final db = await database;
      return db.update(
        'books',
        {...book.toMap(), 'updatedAt': _now()},
        where: 'id = ? AND deletedAt IS NULL',
        whereArgs: [book.id],
      );
    }

    // Erases the book's contents but keeps an empty, hidden row, so other
    // devices can learn that it was deleted
    Future<int> deleteBook(int id) async{
      final db = await database;
      final now = _now();
      final erased = Book(id: id, title: '', author: '').toMap();
      return db.update(
        'books',
        {...erased, 'updatedAt': now, 'deletedAt': now},
        where: 'id = ? AND deletedAt IS NULL',
        whereArgs: [id],
      );
    }
}