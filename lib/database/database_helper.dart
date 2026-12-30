// File systems access
import 'dart:io';
import 'dart:math';
// Desktop SQLite bridge
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
// File path helper
import 'package:path/path.dart';
// Book model
import '../models/book.dart';
import '../models/duplicate_pair.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

// Version 2 added what sync needs: extra columns on books, and sync_state
const _schemaVersion = 2;

// Books and goals on their way to or from a backup. Books are rows without the
// columns that only matter on this device.
typedef LibraryCopy = ({
  List<Map<String, Object?>> books,
  List<({int year, int goal, int updatedAt})> goals,
});

// How much a backup adds, and the covers of the books it adds
typedef RestoreCount = ({int books, int goals, List<String> covers});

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
  // Goes up when the user adds, edits or deletes a book, so it can be synced
  final ValueNotifier<int> localEdits = ValueNotifier(0);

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
        onOpen: _addGoals,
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
    // checkDuplicate: 1 for books that were here before the library joined an
    //   account, until they've been compared with the online library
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
          'checkDuplicate': 'INTEGER',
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

        // One row: the account this library belongs to, how far through the
        // server's changes it has read, and when it last finished syncing
        await db.execute('''
        CREATE TABLE IF NOT EXISTS sync_state(
            id INTEGER PRIMARY KEY CHECK (id = 1),
            userId TEXT,
            pulledTo TEXT,
            lastSynced INTEGER
            )
        ''');
        await db.execute('INSERT OR IGNORE INTO sync_state(id) VALUES (1)');
        // After a spell on 1.0.2, read everything again in case it removed books
        await db.execute('UPDATE sync_state SET pulledTo = NULL');
    }

    // One yearly reading goal per row. A removed goal keeps its row with an
    // empty goal, so other devices can learn about it. The times work as they
    // do for books.
    //
    // This is apart from the numbered upgrades, because versions without goals
    // can open the library as usual and leave this table alone.
    Future<void> _addGoals(Database db) => db.execute('''
        CREATE TABLE IF NOT EXISTS goals(
            year INTEGER PRIMARY KEY,
            goal INTEGER,
            updatedAt INTEGER NOT NULL,
            syncedAt INTEGER
            )
        ''');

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
        localEdits.value++;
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
      final count = await db.transaction((txn) async => txn.update(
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
      localEdits.value++;
      return count;
    }

    // Erases the book's contents but keeps an empty, hidden row, so other
    // devices can learn that it was deleted. Returns the book as it was, which
    // updateBook can bring back, or null if it was already gone.
    Future<Book?> deleteBook(int id) async{
      final db = await database;
      final erased = Book(id: id, title: '', author: '').toMap();
      final deleted = await db.transaction((txn) async {
        final rows = await txn.query(
          'books',
          where: 'id = ? AND deletedAt IS NULL',
          whereArgs: [id],
        );
        if (rows.isEmpty) return null;
        final time = await _nextEditTime(txn, id);
        await txn.update(
          'books',
          {...erased, 'updatedAt': time, 'deletedAt': time},
          where: 'id = ?',
          whereArgs: [id],
        );
        return Book.fromMap(rows.single);
      });
      localEdits.value++;
      return deleted;
    }

    // Reading goals by year
    Future<Map<int, int>> getGoals() async{
      final rows = await (await database).query('goals', where: 'goal IS NOT NULL');
      return {for (final row in rows) row['year'] as int: row['goal'] as int};
    }

    // Null removes the year's goal
    Future<void> setGoal(int year, int? goal) async{
      final db = await database;
      await db.transaction((txn) async {
        final rows = await txn.query('goals', where: 'year = ?', whereArgs: [year]);
        final last = rows.isEmpty ? 0 : rows.single['updatedAt'] as int;
        await txn.insert('goals', {
          'year': year,
          'goal': goal,
          'updatedAt': max(_now(), last + 1),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      });
      localEdits.value++;
    }

    Future<LibraryCopy> copyForBackup() async{
      final db = await database;
      return db.transaction((txn) async {
        final books = await txn.query(
          'books',
          where: 'deletedAt IS NULL',
          orderBy: 'id',
        );
        final goals = await txn.query(
          'goals',
          where: 'goal IS NOT NULL',
          orderBy: 'year',
        );
        return (
          books: [
            for (final row in books)
              {
                ...Book.fromMap(row).toMap()..remove('id'),
                'uuid': row['uuid'],
                'updatedAt': row['updatedAt'],
              },
          ],
          goals: [
            for (final row in goals)
              (
                year: row['year'] as int,
                goal: row['goal'] as int,
                updatedAt: row['updatedAt'] as int,
              ),
          ],
        );
      });
    }

    // Adds the books and goals that aren't here, including deleted ones, and
    // changes nothing else. A preview only counts them.
    //
    // onlineIsKnown means this library has just synced, so a book it has never
    // heard of can only have been deleted online. It's then dated now, to win
    // over that deletion. Otherwise it keeps its old date, so that a newer
    // version found online later isn't replaced.
    Future<RestoreCount> restore(
      LibraryCopy copy, {
      bool preview = false,
      bool onlineIsKnown = false,
    }) async{
      final db = await database;
      final result = await db.transaction((txn) async {
        final now = _now();
        int dateOf(int saved) => onlineIsKnown ? now : min(saved, now);

        final rows = await txn.query('books');
        final byUuid = {for (final row in rows) row['uuid']: row};
        final inCopy = {for (final book in copy.books) book['uuid']};
        // Books typed in again by hand have another ID. Each stands for one
        // book in the backup, so a reread saved as a second copy still counts.
        final typedAgain = <String, int>{};
        for (final row in rows) {
          if (row['deletedAt'] != null || inCopy.contains(row['uuid'])) continue;
          final key = DuplicatePair.matchKey(Book.fromMap(row));
          typedAgain[key] = (typedAgain[key] ?? 0) + 1;
        }

        final covers = <String>[];
        var books = 0;
        for (final saved in copy.books) {
          final local = byUuid[saved['uuid']];
          if (local != null && local['deletedAt'] == null) continue;
          final book = Book.fromMap(saved);
          final key = DuplicatePair.matchKey(book);
          if ((typedAgain[key] ?? 0) > 0) {
            typedAgain[key] = typedAgain[key]! - 1;
            continue;
          }
          books++;
          if (book.coverPath case final cover?) covers.add(cover);
          if (preview) continue;

          final values = {...book.toMap()..remove('id'), 'uuid': saved['uuid']};
          if (local == null) {
            await txn.insert('books', {
              ...values,
              'updatedAt': dateOf(saved['updatedAt'] as int),
            });
          } else {
            final id = local['id'] as int;
            await txn.update(
              'books',
              {
                ...values,
                'deletedAt': null,
                'updatedAt': await _nextEditTime(txn, id),
              },
              where: 'id = ?',
              whereArgs: [id],
            );
          }
        }

        final goalsHere = {
          for (final row in await txn.query('goals')) row['year']: row,
        };
        var goals = 0;
        for (final (:year, :goal, :updatedAt) in copy.goals) {
          final local = goalsHere[year];
          if (local?['goal'] != null) continue;
          goals++;
          if (preview) continue;
          await txn.insert('goals', {
            'year': year,
            'goal': goal,
            'updatedAt': local == null
                ? dateOf(updatedAt)
                : max(now, (local['updatedAt'] as int) + 1),
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        return (books: books, goals: goals, covers: covers);
      });
      if (!preview) localEdits.value++;
      return result;
    }

    // ---- Used by SyncService ----

    Future<List<({int year, int? goal, int updatedAt})>> unsentGoals() async{
      final db = await database;
      // As for books, the server refuses times far in the future
      final now = _now();
      await db.update(
        'goals',
        {'updatedAt': now},
        where: 'updatedAt > ?',
        whereArgs: [now + const Duration(days: 1).inMilliseconds],
      );
      final rows = await db.query(
        'goals',
        where: 'syncedAt IS NULL OR syncedAt <> updatedAt',
      );
      return [
        for (final row in rows)
          (
            year: row['year'] as int,
            goal: row['goal'] as int?,
            updatedAt: row['updatedAt'] as int,
          ),
      ];
    }

    // Records what the server stored, unless the goal has changed since
    Future<void> markGoalsSent(Map<int, int> updatedAtByYear) async{
      final db = await database;
      for (final MapEntry(key: year, value: time) in updatedAtByYear.entries) {
        await db.update(
          'goals',
          {'syncedAt': time},
          where: 'year = ? AND updatedAt = ?',
          whereArgs: [year, time],
        );
      }
    }

    // The newest edit wins, and the server's copy wins a tie
    Future<void> mergeGoals(
      String userId,
      List<({int year, int? goal, int updatedAt})> incoming,
    ) async{
      final db = await database;
      final changed = await db.transaction((txn) async {
        final state = (await txn.query('sync_state')).single;
        if (state['userId'] != userId) {
          throw StateError('This library now belongs to another account.');
        }
        final here = {for (final row in await txn.query('goals')) row['year']: row};
        var changed = false;
        for (final (:year, :goal, :updatedAt) in incoming) {
          final local = here[year];
          if (local != null && updatedAt < (local['updatedAt'] as int)) continue;
          await txn.insert('goals', {
            'year': year,
            'goal': goal,
            'updatedAt': updatedAt,
            'syncedAt': updatedAt,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
          if (goal != local?['goal']) changed = true;
        }
        return changed;
      });
      if (changed) revision.value++;
    }

    Future<({String? userId, String? pulledTo, DateTime? lastSynced})>
    syncState() async{
      final row = (await (await database).query('sync_state')).single;
      return (
        userId: row['userId'] as String?,
        pulledTo: row['pulledTo'] as String?,
        lastSynced: switch (row['lastSynced']) {
          final int time => DateTime.fromMillisecondsSinceEpoch(time),
          _ => null,
        },
      );
    }

    // Records that a sync finished and returns the time it did
    Future<DateTime> markSynced() async{
      final now = _now();
      await (await database).update('sync_state', {'lastSynced': now});
      return DateTime.fromMillisecondsSinceEpoch(now);
    }

    // Ties this library to an account, or to none. Every book counts as unsent
    // for the new account.
    Future<void> linkTo(String? userId) async{
      final db = await database;
      await db.transaction((txn) async {
        await txn.update('sync_state', {
          'userId': userId,
          'pulledTo': null,
          'lastSynced': null,
        });
        await txn.update('books', {
          'syncedAt': null,
          'checkDuplicate': userId == null ? null : 1,
        });
        await txn.update('goals', {'syncedAt': null});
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
        where:
            'checkDuplicate IS NULL AND (syncedAt IS NULL OR syncedAt <> updatedAt)',
        orderBy: 'id',
      );
    }

    // Finds books that were already here and also exist online under another
    // ID. They aren't sent until the user decides. Call this only after reading
    // the whole online library, because every other book is cleared for sending.
    Future<List<DuplicatePair>> findDuplicates() async{
      final db = await database;
      return db.transaction((txn) async {
        final waiting = await txn.query(
          'books',
          where: 'checkDuplicate = 1 AND deletedAt IS NULL',
          orderBy: 'id',
        );
        if (waiting.isEmpty) {
          await txn.update('books', {'checkDuplicate': null});
          return const [];
        }

        final online = <String, List<Map<String, Object?>>>{};
        for (final row in await txn.query(
          'books',
          where: 'syncedAt IS NOT NULL AND deletedAt IS NULL',
          orderBy: 'id',
        )) {
          online.putIfAbsent(DuplicatePair.matchKey(Book.fromMap(row)), () => []).add(row);
        }

        final pairs = <DuplicatePair>[];
        for (final row in waiting) {
          final here = Book.fromMap(row);
          final matches = online[DuplicatePair.matchKey(here)] ?? [];
          if (matches.isEmpty) {
            await txn.update(
              'books',
              {'checkDuplicate': null},
              where: 'id = ?',
              whereArgs: [here.id],
            );
            continue;
          }
          // With several copies, such as a reread, pair the most alike
          DuplicatePair pairWith(Map<String, Object?> match) => DuplicatePair(
            here: here,
            online: Book.fromMap(match),
            hereEdited: row['updatedAt'] as int,
            onlineEdited: match['updatedAt'] as int,
          );
          final best = matches.reduce(
            (a, b) =>
                pairWith(b).differences.length < pairWith(a).differences.length
                ? b
                : a,
          );
          matches.remove(best);
          pairs.add(pairWith(best));
        }
        await txn.update(
          'books',
          {'checkDuplicate': null},
          where: 'deletedAt IS NOT NULL',
        );
        return pairs;
      });
    }

    // Skips any pair where either copy has changed since the user was asked.
    // The next sync asks about it again.
    Future<void> resolveDuplicates(
      Map<DuplicatePair, DuplicateChoice> choices,
    ) async{
      final db = await database;
      await db.transaction((txn) async {
        Future<bool> unchanged(int? id, int edited) async => (await txn.query(
          'books',
          where: 'id = ? AND updatedAt = ? AND deletedAt IS NULL',
          whereArgs: [id, edited],
        )).isNotEmpty;

        for (final MapEntry(key: pair, value: choice) in choices.entries) {
          if (!await unchanged(pair.here.id, pair.hereEdited) ||
              !await unchanged(pair.online.id, pair.onlineEdited)) {
            continue;
          }
          if (choice == DuplicateChoice.keepBoth) {
            await txn.update(
              'books',
              {'checkDuplicate': null},
              where: 'id = ?',
              whereArgs: [pair.here.id],
            );
            continue;
          }
          final combined = pair.combine(
            keepHere: choice == DuplicateChoice.combineKeepingHere,
          );
          await txn.update(
            'books',
            {
              ...combined.toMap(),
              'updatedAt': await _nextEditTime(txn, pair.online.id),
            },
            where: 'id = ?',
            whereArgs: [pair.online.id],
          );
          // This copy was never sent anywhere, so no deletion marker is needed
          await txn.delete('books', where: 'id = ?', whereArgs: [pair.here.id]);
        }
      });
      revision.value++;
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