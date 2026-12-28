// File systems access
import 'dart:io';
import 'dart:math';
// Desktop SQLite bridge
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
// File path helper
import 'package:path/path.dart';
// Book model
import '../models/book.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

// Version 2 added what sync needs: extra columns on books, and sync_state
const _schemaVersion = 2;

// Singleton pattern - Assures only one database connection open for entire app
class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();

  // Folder holding books.db. Null means the app's own support folder.
  final String? _folder;
  // Holds the pending open, so screens loading together share one upgrade
  Future<Database>? _database;

  // Current time in milliseconds since 1970 (UTC)
  final int Function() _now;

  // Goes up when sync changes the library, so open screens can reload
  final ValueNotifier<int> revision = ValueNotifier(0);

  DatabaseHelper._init() : _folder = null, _now = _systemTime;

  @visibleForTesting
  DatabaseHelper.inFolder(String folder, {int Function()? now})
    : _folder = folder,
      _now = now ?? _systemTime;

  static int _systemTime() => DateTime.now().millisecondsSinceEpoch;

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
    // syncedAt: the updatedAt the server is known to have. If it differs from
    //   updatedAt, the book still needs to be sent.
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
          'syncedAt': 'INTEGER',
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

        // One row: the account this library belongs to, and how far through
        // the server's changes it has read
        await db.execute('''
        CREATE TABLE IF NOT EXISTS sync_state(
            id INTEGER PRIMARY KEY CHECK (id = 1),
            userId TEXT,
            pulledTo TEXT
            )
        ''');
        await db.execute('INSERT OR IGNORE INTO sync_state(id) VALUES (1)');
        // After a spell on 1.0.2, read everything again in case it removed books
        await db.execute('UPDATE sync_state SET pulledTo = NULL');
    }

    // Always later than the book's last edit, even if that came from a device
    // whose clock is slightly ahead of this one
    Future<int> _nextEditTime(Transaction txn, int? id) async{
        final rows = await txn.query(
          'books',
          columns: ['updatedAt'],
          where: 'id = ?',
          whereArgs: [id],
        );
        final last = rows.isEmpty ? 0 : (rows.first['updatedAt'] as int? ?? 0);
        return max(_now(), last + 1);
    }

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
      return db.transaction((txn) async => txn.update(
        'books',
        {
          ...book.toMap(),
          'updatedAt': await _nextEditTime(txn, book.id),
          // Another device may have deleted the book while it was being edited
          // here. This edit is newer, so it brings the book back.
          'deletedAt': null,
        },
        where: 'id = ?',
        whereArgs: [book.id],
      ));
    }

    // Erases the book's contents but keeps an empty, hidden row, so other
    // devices can learn that it was deleted
    Future<int> deleteBook(int id) async{
      final db = await database;
      final erased = Book(id: id, title: '', author: '').toMap();
      return db.transaction((txn) async {
        final time = await _nextEditTime(txn, id);
        return txn.update(
          'books',
          {...erased, 'updatedAt': time, 'deletedAt': time},
          where: 'id = ? AND deletedAt IS NULL',
          whereArgs: [id],
        );
      });
    }

    // ---- Used by SyncService ----

    Future<({String? userId, String? pulledTo})> syncState() async{
      final row = (await (await database).query('sync_state')).single;
      return (
        userId: row['userId'] as String?,
        pulledTo: row['pulledTo'] as String?,
      );
    }

    // Ties this library to an account, or to none. Every book counts as unsent
    // for the new account.
    Future<void> linkTo(String? userId) async{
      final db = await database;
      await db.transaction((txn) async {
        await txn.update('sync_state', {'userId': userId, 'pulledTo': null});
        await txn.update('books', {'syncedAt': null});
      });
    }

    Future<List<Map<String, Object?>>> unsentBooks() async{
      final db = await database;
      // A book saved while the clock was wrong could be dated far in the
      // future, which the server refuses
      final now = _now();
      await db.update(
        'books',
        {'updatedAt': now},
        where: 'updatedAt > ?',
        whereArgs: [now + const Duration(days: 1).inMilliseconds],
      );
      return db.query(
        'books',
        where: 'syncedAt IS NULL OR syncedAt <> updatedAt',
        orderBy: 'id',
      );
    }

    // Records what the server stored, unless the book has been edited since
    Future<void> markSent(Map<String, int> updatedAtByUuid) async{
      final db = await database;
      await db.transaction((txn) async {
        for (final MapEntry(key: uuid, value: time) in updatedAtByUuid.entries) {
          await txn.update(
            'books',
            {'syncedAt': time},
            where: 'uuid = ? AND updatedAt = ?',
            whereArgs: [uuid, time],
          );
        }
      });
    }

    // Merges books from the server and returns how many changed here. The
    // newest edit wins, and the server's copy wins a tie, as it does there.
    // Books missing from the list are never touched.
    Future<int> mergeFromServer(
      String userId,
      List<Map<String, Object?>> incoming,
      String pulledTo,
    ) async{
      final db = await database;
      final changed = await db.transaction((txn) async {
        final state = (await txn.query('sync_state')).single;
        if (state['userId'] != userId) {
          throw StateError('This library now belongs to another account.');
        }

        var count = 0;
        for (final book in incoming) {
          final time = book['updatedAt'] as int;
          final values = {...book, 'syncedAt': time};
          final matches = await txn.query(
            'books',
            where: 'uuid = ?',
            whereArgs: [book['uuid']],
          );

          if (matches.isEmpty) {
            // Nothing to delete here, so a deletion marker isn't needed
            if (book['deletedAt'] != null) continue;
            await txn.insert('books', values);
            count++;
            continue;
          }

          final local = matches.single;
          final localTime = local['updatedAt'] as int? ?? 0;
          if (time < localTime) continue;
          if (time == localTime && local['syncedAt'] == time) continue;

          await txn.update(
            'books',
            values,
            where: 'uuid = ?',
            whereArgs: [book['uuid']],
          );
          if (book.keys.any((key) => book[key] != local[key])) count++;
        }

        await txn.update('sync_state', {'pulledTo': pulledTo});
        return count;
      });
      if (changed > 0) revision.value++;
      return changed;
    }
}