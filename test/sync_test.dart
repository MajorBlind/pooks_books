import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pooks_rev/database/database_helper.dart';
import 'package:pooks_rev/models/book.dart';
import 'package:pooks_rev/models/duplicate_pair.dart';
import 'package:pooks_rev/services/account_service.dart';
import 'package:pooks_rev/services/sync_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/fake_auth.dart';

const _otherUserId = 'bbbbbbbb-0000-4000-8000-000000000002';

// Follows the same rules as supabase/migrations/20261228000000_create_books.sql
class _FakeServer {
  final books = <String, Map<String, dynamic>>{};
  int time = 1000000;
  int _changes = 0;
  bool online = true;
  bool loseNextReply = false;
  int requests = 0;
  // By user and year. Null until the table has been added to the server.
  Map<String, Map<String, dynamic>>? goals = {};

  String _nextChange() => DateTime.utc(2026, 12, 28)
      .add(Duration(microseconds: ++_changes))
      .toIso8601String()
      .replaceFirst('Z', '+00:00');

  http.Response _json(int status, Object body, http.BaseRequest request) =>
      http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: {'content-type': 'application/json; charset=utf-8'},
        request: request,
      );

  Future<http.Response> handle(http.Request request, String userId) async {
    if (request.url.path == '/auth/v1/token') {
      final user = {...fakeUser(), 'id': userId};
      return _json(200, {...fakeSession, 'user': user}, request);
    }
    if (request.url.path == '/rest/v1/reading_goals' && online) {
      return _handleGoals(request, userId);
    }
    requests++;
    if (!online) throw http.ClientException('offline');
    final query = request.url.queryParameters;
    if (request.method == 'GET') {
      return _json(200, _read(query, userId), request);
    }

    expect(query['on_conflict'], 'user_id,uuid');
    final incoming = (jsonDecode(request.body) as List)
        .cast<Map<String, dynamic>>();
    if (incoming.any((b) => (b['title'] as String).length > 2000)) {
      return _json(400, {'code': '23514', 'message': 'check'}, request);
    }
    if (incoming.any((b) => b['updated_at'] > time + 86400000)) {
      return _json(400, {
        'code': 'P0001',
        'message': 'device_clock_ahead',
      }, request);
    }
    final stored = <Map<String, dynamic>>[];
    for (final book in incoming) {
      expect(book['user_id'], userId);
      final key = '$userId ${book['uuid']}';
      final current = books[key];
      if (current != null && book['updated_at'] <= current['updated_at']) {
        continue;
      }
      books[key] = {...book, 'changed_at': _nextChange()};
      stored.add({'uuid': book['uuid'], 'updated_at': book['updated_at']});
    }
    if (loseNextReply) {
      loseNextReply = false;
      throw http.ClientException('connection lost');
    }
    return _json(201, stored, request);
  }

  // Follows supabase/migrations/20261230000000_create_reading_goals.sql
  http.Response _handleGoals(http.Request request, String userId) {
    final goals = this.goals;
    if (goals == null) {
      return _json(404, {'code': 'PGRST205', 'message': 'no such table'}, request);
    }
    final query = request.url.queryParameters;
    if (request.method == 'GET') {
      expect(query['user_id'], 'eq.$userId');
      return _json(200, [
        for (final row in goals.values)
          if (row['user_id'] == userId) row,
      ], request);
    }
    expect(query['on_conflict'], 'user_id,year');
    final stored = <Map<String, dynamic>>[];
    for (final row in (jsonDecode(request.body) as List).cast<Map<String, dynamic>>()) {
      expect(row['user_id'], userId);
      final key = '$userId ${row['year']}';
      if (row['updated_at'] <= (goals[key]?['updated_at'] ?? 0)) continue;
      goals[key] = row;
      stored.add({'year': row['year'], 'updated_at': row['updated_at']});
    }
    return _json(201, stored, request);
  }

  List<Map<String, dynamic>> _read(Map<String, String> query, String userId) {
    expect(query['user_id'], 'eq.$userId');
    expect(query['order'], startsWith('changed_at.asc'));
    final rows = books.values.where((b) => b['user_id'] == userId).toList()
      ..sort(
        (a, b) =>
            (a['changed_at'] as String).compareTo(b['changed_at'] as String),
      );
    if (query['changed_at'] case final from?) {
      final time = DateTime.parse(from.replaceFirst('gte.', ''));
      rows.removeWhere((b) => DateTime.parse(b['changed_at']).isBefore(time));
    }
    if (query['or'] case final after?) {
      final time = RegExp(r'gt\."([^"]+)"').firstMatch(after)!.group(1)!;
      rows.removeWhere(
        (b) => (b['changed_at'] as String).compareTo(time) <= 0,
      );
    }
    return rows.take(int.parse(query['limit']!)).toList();
  }
}

class _Device {
  final DatabaseHelper library;
  final SyncService sync;
  final SupabaseClient client;

  _Device(this.library, this.client) : sync = SyncService(library, client);

  Future<List<String>> titles() async =>
      (await library.getAllBooks()).map((b) => b.title).toList()..sort();

  Future<Book> book(String title) async =>
      (await library.getAllBooks()).singleWhere((b) => b.title == title);

  Future<void> retitle(String from, String to) async {
    final id = (await book(from)).id;
    await library.updateBook(Book(id: id, title: to, author: 'x'));
  }
}

void main() {
  late _FakeServer server;
  late List<Directory> folders;
  late List<_Device> devices;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    server = _FakeServer();
    folders = [];
    devices = [];
  });

  tearDown(() async {
    for (final device in devices) {
      await (await device.library.database).close();
      await device.client.dispose();
    }
    for (final folder in folders) {
      await folder.delete(recursive: true);
    }
  });

  Future<_Device> device({
    String userId = fakeUserId,
    int Function()? now,
    DatabaseHelper? library,
  }) async {
    if (library == null) {
      final folder = await Directory.systemTemp.createTemp('pooks_books_sync');
      folders.add(folder);
      library = DatabaseHelper.inFolder(
        folder.path,
        now: now ?? () => server.time,
      );
    }
    final client = SupabaseClient(
      'https://example.supabase.co',
      'sb_publishable_test',
      postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
      httpClient: MockClient((request) => server.handle(request, userId)),
    );
    await client.auth.signInWithPassword(email: fakeEmail, password: 'x');
    final result = _Device(library, client);
    devices.add(result);
    return result;
  }

  Future<void> add(_Device device, String title) =>
      device.library.insertBook(Book(title: title, author: 'x'));

  Matcher failsWith(String text) => throwsA(
    isA<AccountError>().having((e) => e.message, 'message', contains(text)),
  );

  final fullBook = Book(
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
    wouldRecommend: false,
    quote: '"I feel ill," he announced.',
  );

  test('a book arrives on another device with every field intact', () async {
    final a = await device(), b = await device();
    await a.library.insertBook(fullBook);
    await add(a, 'Dune');
    expect((await a.sync.sync()).sent, 2);
    expect((await b.sync.sync()).received, 2);

    final original = (await a.book(fullBook.title)).toMap()..remove('id');
    final copy = (await b.book(fullBook.title)).toMap()..remove('id');
    expect(copy, original);
    expect((await b.book('Dune')).wouldRecommend, isNull);
    expect(b.library.revision.value, 1);
  });

  test('edits and deletions travel both ways, then sync goes quiet', () async {
    final a = await device(), b = await device();
    await add(a, 'One');
    await add(a, 'Two');
    await a.sync.sync();
    await b.sync.sync();

    server.time += 1000;
    await b.retitle('One', 'One edited');
    await b.library.deleteBook((await b.book('Two')).id!);
    await b.sync.sync();
    await a.sync.sync();
    expect(await a.titles(), ['One edited']);

    for (final d in [a, b, a]) {
      final result = await d.sync.sync();
      expect((result.sent, result.received), (0, 0));
    }
  });

  test('the newest offline edit wins on every device', () async {
    final a = await device(), b = await device();
    await add(a, 'Book');
    await a.sync.sync();
    await b.sync.sync();

    server.time += 1000;
    await a.retitle('Book', 'older');
    server.time += 1000;
    await b.retitle('Book', 'newer');

    // The older edit reaches the server last
    await b.sync.sync();
    await a.sync.sync();
    await b.sync.sync();
    expect(await a.titles(), ['newer']);
    expect(await b.titles(), ['newer']);
  });

  test('a deletion beats an older edit, and a newer edit beats it', () async {
    final a = await device(), b = await device();
    await add(a, 'Gone');
    await add(a, 'Kept');
    await a.sync.sync();
    await b.sync.sync();

    server.time += 1000;
    await a.retitle('Gone', 'Gone edited');
    final kept = await a.book('Kept');
    server.time += 1000;
    await b.library.deleteBook((await b.book('Gone')).id!);
    await b.library.deleteBook((await b.book('Kept')).id!);
    await b.sync.sync();
    await a.sync.sync();
    expect(await a.titles(), isEmpty);

    // "Kept" was still open for editing on A when the deletion arrived
    server.time += 1000;
    await a.library.updateBook(Book(id: kept.id, title: 'Kept', author: 'x'));
    await a.sync.sync();
    await b.sync.sync();
    expect(await a.titles(), ['Kept']);
    expect(await b.titles(), ['Kept']);
  });

  test('an edit counts as newer even if the other clock is ahead', () async {
    final a = await device(now: () => server.time + 600000);
    final b = await device();
    await add(a, 'Book');
    await a.sync.sync();
    await b.sync.sync();
    await b.retitle('Book', 'edited after seeing it');
    await b.sync.sync();
    await a.sync.sync();
    expect(await a.titles(), ['edited after seeing it']);
  });

  test('an empty server never removes books', () async {
    final a = await device();
    await add(a, 'Book');
    await a.sync.sync();
    server.books.clear();
    await a.sync.sync();
    expect(await a.titles(), ['Book']);
  });

  test('offline sync fails clearly, and works later', () async {
    final a = await device();
    await add(a, 'Book');
    server.online = false;
    await expectLater(a.sync.sync(), failsWith('reach'));
    expect(await a.titles(), ['Book']);
    server.online = true;
    expect((await a.sync.sync()).sent, 1);
  });

  test('a lost reply causes no duplicate or lost book', () async {
    final a = await device(), b = await device();
    await add(a, 'Book');
    server.loseNextReply = true;
    await expectLater(a.sync.sync(), failsWith('reach'));

    await a.sync.sync();
    expect(await a.library.unsentBooks(), isEmpty);
    await b.sync.sync();
    expect(await a.titles(), ['Book']);
    expect(await b.titles(), ['Book']);
  });

  test('a large library syncs across several pages', () async {
    final a = await device(), b = await device();
    for (var i = 0; i < 450; i++) {
      await add(a, 'Book $i');
    }
    expect((await a.sync.sync()).sent, 450);
    expect((await b.sync.sync()).received, 450);
    expect(await b.titles(), await a.titles());
  });

  test('one refused book does not hold back the others', () async {
    final a = await device();
    await add(a, 'Good');
    await add(a, 'x' * 2001);
    await add(a, 'Also good');
    final result = await a.sync.sync();
    expect(result.sent, 2);
    expect(result.problems, hasLength(1));
    expect(server.books, hasLength(2));
  });

  test('a wrong clock is explained, and recovers once fixed', () async {
    var ahead = 400 * 86400000;
    final a = await device(now: () => server.time + ahead);
    await add(a, 'Book');
    await expectLater(a.sync.sync(), failsWith('date'));
    ahead = 0;
    expect((await a.sync.sync()).sent, 1);
  });

  test('another account cannot receive this library', () async {
    final a = await device();
    await add(a, 'Private');
    await a.sync.sync();

    final other = await device(userId: _otherUserId, library: a.library);
    await expectLater(other.sync.sync(), failsWith('different account'));
    expect(server.books.values.map((b) => b['user_id']).toSet(), {fakeUserId});

    // After its account is deleted, the library can join a new one
    server.books.clear();
    await a.sync.unlink();
    expect((await other.sync.sync()).sent, 1);
    expect(await a.titles(), ['Private']);
  });

  test('syncing twice at once runs only once', () async {
    final a = await device();
    await add(a, 'Book');
    final results = await Future.wait([a.sync.sync(), a.sync.sync()]);
    expect(identical(results[0], results[1]), isTrue);
    expect(server.requests, 2);
  });

  group('books already on both devices', () {
    final hereBook = Book(
      title: ' the  Hobbit',
      author: 'J.R.R. Tolkien',
      status: ReadingStatus.reading,
      rating: 4,
      notes: 'Notes from here',
      characters: ['Bilbo'],
      feelings: ['cozy'],
    );
    final onlineBook = Book(
      title: 'The Hobbit',
      author: 'J.R.R. Tolkien',
      status: ReadingStatus.read,
      rating: 5,
      notes: 'Notes from online',
      quote: 'In a hole in the ground',
      characters: ['Bilbo', 'Gandalf'],
      wouldRecommend: true,
    );

    // A synced first. B has its own copy, plus a book only it has.
    Future<(_Device, _Device, DuplicatePair)> bothHaveIt() async {
      final a = await device(), b = await device();
      await a.library.insertBook(onlineBook);
      await a.sync.sync();
      await b.library.insertBook(hereBook);
      await add(b, 'Only here');
      final result = await b.sync.sync();
      expect(result.sent, 1);
      return (a, b, result.duplicates.single);
    }

    test('nothing is combined or sent until the user chooses', () async {
      final (a, b, pair) = await bothHaveIt();
      expect(pair.differences.map((d) => d.label), ['Status', 'Rating']);
      expect(await b.titles(), [' the  Hobbit', 'Only here', 'The Hobbit']);

      // Still waiting, so it's asked again rather than sent
      final again = await b.sync.sync();
      expect((again.sent, again.duplicates.length), (0, 1));
      await a.sync.sync();
      expect(await a.titles(), ['Only here', 'The Hobbit']);
    });

    for (final keepHere in [true, false]) {
      test('combining keeps text from both (keepHere: $keepHere)', () async {
        final (a, b, pair) = await bothHaveIt();
        await b.sync.resolveDuplicates({
          pair: keepHere
              ? DuplicateChoice.combineKeepingHere
              : DuplicateChoice.combineKeepingOnline,
        });
        expect((await b.sync.sync()).duplicates, isEmpty);
        await a.sync.sync();

        for (final d in [a, b]) {
          final books = await d.library.getAllBooks();
          expect(books, hasLength(2));
          final book = books.singleWhere((b) => b.author != 'x');
          expect(book.rating, keepHere ? 4 : 5);
          expect(
            book.status,
            keepHere ? ReadingStatus.reading : ReadingStatus.read,
          );
          expect(book.notes, contains('Notes from here'));
          expect(book.notes, contains('Notes from online'));
          expect(book.quote, onlineBook.quote);
          expect(book.characters.toSet(), {'Bilbo', 'Gandalf'});
          expect(book.feelings, ['cozy']);
          expect(book.wouldRecommend, isTrue);
        }
      });
    }

    test('keeping both sends the second copy and never asks again', () async {
      final (a, b, pair) = await bothHaveIt();
      await b.sync.resolveDuplicates({pair: DuplicateChoice.keepBoth});
      expect((await b.sync.sync()).duplicates, isEmpty);
      expect((await b.sync.sync()).duplicates, isEmpty);
      await a.sync.sync();
      expect(await a.titles(), hasLength(3));
      expect(await b.titles(), hasLength(3));
    });

    test('a copy edited while deciding is asked about again', () async {
      final (_, b, pair) = await bothHaveIt();
      server.time += 1000;
      await b.library.updateBook(
        Book(
          id: pair.here.id,
          title: 'The Hobbit',
          author: 'J.R.R. Tolkien',
          notes: 'New words',
        ),
      );
      await b.sync.resolveDuplicates({pair: DuplicateChoice.combineKeepingOnline});
      final result = await b.sync.sync();
      expect(result.duplicates.single.here.notes, 'New words');
    });

    test('several copies are paired one to one, most alike first', () async {
      final a = await device(), b = await device();
      for (final d in [a, b]) {
        // The devices hold the same two reads in opposite order
        for (final rating in d == a ? [2.0, 5.0] : [5.0, 2.0]) {
          await d.library.insertBook(
            Book(title: 'Emma', author: 'Jane Austen', rating: rating),
          );
        }
        if (d == a) await a.sync.sync();
      }
      final pairs = (await b.sync.sync()).duplicates;
      expect(pairs, hasLength(2));
      expect(pairs.expand((p) => p.differences), isEmpty);
      expect(pairs.map((p) => p.online.id).toSet(), hasLength(2));
    });

    test('a second copy added after the first sync is left alone', () async {
      final a = await device();
      await add(a, 'Dune');
      await a.sync.sync();
      await add(a, 'Dune');
      final result = await a.sync.sync();
      expect((result.sent, result.duplicates.length), (1, 0));
    });

    test('an interrupted first sync still asks afterwards', () async {
      final a = await device(), b = await device();
      await add(a, 'Dune');
      await a.sync.sync();
      await add(b, 'Dune');
      server.online = false;
      await expectLater(b.sync.sync(), failsWith('reach'));
      server.online = true;
      expect((await b.sync.sync()).duplicates, hasLength(1));
    });
  });

  test('a library can be moved to another account on purpose', () async {
    final a = await device();
    await add(a, 'Mine');
    await a.sync.sync();
    final other = await device(userId: _otherUserId, library: a.library);
    await other.sync.relink();
    expect((await other.sync.sync()).sent, 1);
    expect(server.books, hasLength(2));
    await expectLater(a.sync.sync(), failsWith('different account'));
  });

  test('status reports success, failure and books needing a choice', () async {
    final a = await device(), b = await device();
    await add(a, 'Dune');
    final running = <bool>[];
    a.sync.status.addListener(() => running.add(a.sync.status.value.running));
    await a.sync.sync();
    expect(running, [true, false]);
    final synced = a.sync.status.value.lastSynced;
    expect(synced, DateTime.fromMillisecondsSinceEpoch(server.time));

    // A fresh start while offline still knows when it last synced
    server.time += 1000;
    server.online = false;
    final restarted = SyncService(a.library, a.client);
    await expectLater(restarted.sync(), failsWith('reach'));
    expect(restarted.status.value.lastSynced, synced);
    expect(restarted.status.value.error, contains('reach'));
    expect(restarted.status.value.needsAttention, isFalse);
    server.online = true;

    await add(b, 'Dune');
    await b.sync.sync();
    expect(b.sync.status.value.waiting, 1);
    expect(b.sync.status.value.needsAttention, isTrue);
    await b.sync.unlink();
    expect(b.sync.status.value.needsAttention, isFalse);
  });

  group('reading goals', () {
    test('a goal reaches the other computer, and so does removing it', () async {
      final a = await device(), b = await device();
      await a.library.setGoal(2026, 24);
      await a.library.setGoal(2027, 30);
      await a.sync.sync();
      final before = b.library.revision.value;
      await b.sync.sync();
      expect(await b.library.getGoals(), {2026: 24, 2027: 30});
      expect(b.library.revision.value, before + 1);

      // Nothing more to send or show
      expect(await a.library.unsentGoals(), isEmpty);
      await b.sync.sync();
      expect(b.library.revision.value, before + 1);

      server.time += 1000;
      await b.library.setGoal(2027, null);
      await b.sync.sync();
      await a.sync.sync();
      expect(await a.library.getGoals(), {2026: 24});
    });

    test('the newest goal wins, whichever computer syncs first', () async {
      final a = await device(), b = await device();
      await a.library.setGoal(2026, 10);
      server.time += 1000;
      await b.library.setGoal(2026, 20);
      await b.sync.sync();
      await a.sync.sync();
      expect(await a.library.getGoals(), {2026: 20});

      // An edit made after seeing the other one always counts as newer
      server.time -= 5000;
      await a.library.setGoal(2026, 15);
      await a.sync.sync();
      await b.sync.sync();
      expect(await b.library.getGoals(), {2026: 15});
    });

    test('a goal set before signing in joins the account', () async {
      final a = await device();
      await a.library.setGoal(2026, 12);
      await a.sync.sync();
      expect(server.goals!.values.single['goal'], 12);

      // And moves along if the library changes accounts
      final other = await device(library: a.library, userId: _otherUserId);
      await other.sync.relink();
      await other.sync.sync();
      expect(server.goals, hasLength(2));
      devices.remove(a);
      await a.client.dispose();
    });

    test('a problem with goals never holds back the books', () async {
      final a = await device(), b = await device();
      server.goals = null;
      await add(a, 'Dune');
      await a.library.setGoal(2026, 12);
      final result = await a.sync.sync();
      expect(result.sent, 1);
      expect(result.goalProblem, contains('Your books are synced'));
      expect(a.sync.status.value.error, contains('reading goal'));
      expect(a.sync.status.value.needsAttention, isFalse);

      server.goals = {};
      expect((await a.sync.sync()).goalProblem, isNull);
      await b.sync.sync();
      expect(await b.library.getGoals(), {2026: 12});
    });
  });

  test('only changes made by the user ask for a sync', () async {
    final a = await device(), b = await device();
    await add(a, 'Book');
    await a.retitle('Book', 'Edited');
    await a.library.deleteBook((await a.book('Edited')).id!);
    await add(a, 'Other');
    expect(a.library.localEdits.value, 4);
    await a.sync.sync();
    await b.sync.sync();
    expect(a.library.localEdits.value, 4);
    expect(b.library.localEdits.value, 0);
  });
}
