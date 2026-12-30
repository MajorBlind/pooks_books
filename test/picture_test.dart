import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:pooks_rev/database/database_helper.dart';
import 'package:pooks_rev/models/book.dart';
import 'package:pooks_rev/models/cover_color.dart';
import 'package:pooks_rev/screens/add_book_screen.dart';
import 'package:pooks_rev/services/account_service.dart';
import 'package:pooks_rev/services/picture_store.dart';
import 'package:pooks_rev/services/picture_sync.dart';
import 'package:pooks_rev/theme.dart';
import 'package:pooks_rev/widgets/book_cover.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/fake_auth.dart';

const _root = '/storage/v1/object';

// Follows the rules in supabase/migrations/20261229000000_create_covers.sql
class _FakeStorage {
  final files = <String, ({Uint8List bytes, DateTime created})>{};
  final requests = <String>[];
  DateTime now = DateTime.utc(2026, 12, 29);
  bool online = true;
  bool hasBucket = true;

  Future<http.Response> handle(http.Request request) async {
    http.Response json(int status, Object body) => http.Response(
      jsonEncode(body), status,
      headers: {'content-type': 'application/json'}, request: request);
    final path = request.url.path;
    if (path == '/auth/v1/token') return json(200, fakeSession);
    if (path == '/auth/v1/logout' || path.endsWith('/rpc/delete_my_account')) {
      requests.add(path);
      return http.Response('', 204, request: request);
    }
    if (!online) throw http.ClientException('offline');
    requests.add('${request.method} $path');
    final missing = json(400, {'statusCode': '404', 'error': 'not_found', 'message': 'Object not found'});
    if (path == '$_root/list/covers') {
      final body = jsonDecode(request.body) as Map;
      final prefix = '${body['prefix']}/';
      return json(200, [
        if (hasBucket)
          for (final MapEntry(key: name, value: file)
              in files.entries.skip(body['offset'] as int).take(body['limit'] as int))
            if (name.startsWith(prefix))
              {'name': name.substring(prefix.length), 'id': name, 'created_at': file.created.toIso8601String()},
      ]);
    }
    if (request.method == 'DELETE') {
      for (final name in (jsonDecode(request.body) as Map)['prefixes'] as List) {
        expect(name, startsWith('$fakeUserId/'));
        files.remove(name);
      }
      return json(200, <Object>[]);
    }
    final name = path.split('/covers/').last;
    expect(name, startsWith('$fakeUserId/'));
    if (request.method == 'GET') {
      final file = files[name];
      return file == null ? missing : http.Response.bytes(file.bytes, 200, request: request);
    }
    if (!hasBucket) return json(400, {'statusCode': '404', 'error': 'Bucket not found', 'message': 'Bucket not found'});
    if (files.containsKey(name)) {
      return json(400, {'statusCode': '409', 'error': 'Duplicate', 'message': 'The resource already exists'});
    }
    // The picture is the last part of the form that's sent
    final text = latin1.decode(request.bodyBytes);
    final start = text.lastIndexOf('\r\n\r\n') + 4;
    files[name] = (
      bytes: request.bodyBytes.sublist(start, text.indexOf('\r\n--', start)),
      created: now,
    );
    return json(200, {'Key': 'covers/$name', 'Id': '1'});
  }
}

Uint8List _png(int width, int height) => img.encodePng(
  img.fill(img.Image(width: width, height: height), color: img.ColorRgb8(200, 30, 60)));

void main() {
  late Directory temp;
  late _FakeStorage server;
  final clients = <SupabaseClient>[];
  final libraries = <DatabaseHelper>[];

  setUpAll(sqfliteFfiInit);
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('pooks_pictures');
    server = _FakeStorage();
  });
  tearDown(() async {
    for (final library in libraries) {
      await (await library.database).close();
    }
    for (final client in clients) {
      await client.dispose();
    }
    libraries.clear();
    clients.clear();
    await temp.delete(recursive: true);
  });

  Future<SupabaseClient> signIn() async {
    final client = SupabaseClient(
      'https://example.supabase.co', 'sb_publishable_test',
      authOptions: const AuthClientOptions(
        autoRefreshToken: false, authFlowType: AuthFlowType.implicit),
      httpClient: MockClient(server.handle),
    );
    clients.add(client);
    await client.auth.signInWithPassword(email: fakeEmail, password: 'x');
    return client;
  }

  Future<({DatabaseHelper library, PictureStore pictures, PictureSync sync})> computer(String name) async {
    final folder = await Directory('${temp.path}/$name').create();
    final library = DatabaseHelper.inFolder(folder.path);
    libraries.add(library);
    final pictures = PictureStore(Directory('${folder.path}/pictures'));
    return (library: library, pictures: pictures, sync: PictureSync(library, await signIn(), pictures));
  }

  final bytes = Uint8List.fromList(List.generate(500, (i) => 65 + i % 26));
  const name = '11111111-1111-4111-8111-111111111111.jpg';
  final book = Book(id: 1, title: 'Emma', author: 'A', coverPath: PictureStore.addressOf(name));

  test('a picture reaches the other computer, then nothing more is sent', () async {
    final a = await computer('a'), b = await computer('b');
    await a.pictures.save(name, bytes);
    await a.library.insertBook(book);
    await b.library.insertBook(book);

    // The book arrived first; its picture isn't online yet
    await b.sync.sync(fakeUserId);
    expect(await b.pictures.names(), isEmpty);

    await a.sync.sync(fakeUserId);
    expect(server.files.keys, ['$fakeUserId/$name']);
    await b.sync.sync(fakeUserId);
    expect(await b.pictures.file(name).readAsBytes(), bytes);
    expect(b.library.revision.value, 1);

    server.requests.clear();
    await a.sync.sync(fakeUserId);
    await b.sync.sync(fakeUserId);
    expect(server.requests, isEmpty);
    // Already online from an earlier run of the app
    server.files['$fakeUserId/$name'] = (bytes: bytes, created: server.now);
    await PictureSync(a.library, await signIn(), a.pictures).sync(fakeUserId);
  });

  test('libraries without own pictures ask the server nothing', () async {
    final a = await computer('a');
    await a.library.insertBook(Book(title: 'Dune', author: 'F', coverPath: 'https://example.com/a.jpg'));
    server.requests.clear();
    await a.sync.sync(fakeUserId);
    expect(server.requests, isEmpty);
  });

  test('unused pictures are removed online only after a week', () async {
    final a = await computer('a');
    await a.pictures.save(name, bytes);
    server.files['$fakeUserId/$name'] = (bytes: bytes, created: server.now);
    Future<void> syncAt(int days) async => PictureSync(a.library, await signIn(), a.pictures)
        .sync(fakeUserId, now: server.now.add(Duration(days: days)));
    await syncAt(6);
    expect(server.files, hasLength(1));
    await syncAt(8);
    expect(server.files, isEmpty);
  });

  test('a used picture is never removed, however old', () async {
    final a = await computer('a');
    await a.pictures.save(name, bytes);
    await a.library.insertBook(book);
    server.files['$fakeUserId/$name'] = (bytes: bytes, created: DateTime.utc(2020));
    await a.pictures.file(name).setLastModified(DateTime(2020));
    await a.sync.sync(fakeUserId);
    expect(server.files, hasLength(1));
    expect(await a.pictures.names(), [name]);
    await a.pictures.removeUnused({});
    expect(await a.pictures.names(), isEmpty);
  });

  test('missing storage and being offline are reported, and tried again', () async {
    final a = await computer('a');
    await a.pictures.save(name, bytes);
    await a.library.insertBook(book);
    server.hasBucket = false;
    await expectLater(a.sync.sync(fakeUserId), throwsA(isA<AccountError>()));
    server.hasBucket = true;
    server.online = false;
    await expectLater(a.sync.sync(fakeUserId), throwsA(isA<AccountError>()));
    server.online = true;
    await a.sync.sync(fakeUserId);
    expect(server.files['$fakeUserId/$name']!.bytes, bytes);
  });

  test('deleting an account removes its pictures first', () async {
    server.files['$fakeUserId/$name'] = (bytes: bytes, created: server.now);
    final client = await signIn();
    server.online = false;
    await expectLater(AccountService(client).deleteAccount(), throwsA(isA<AccountError>()));
    expect(server.requests.where((r) => r.contains('delete_my_account')), isEmpty);
    server.online = true;
    await AccountService(client).deleteAccount();
    expect(server.files, isEmpty);
    expect(server.requests, contains('/rest/v1/rpc/delete_my_account'));
  });

  test('only safe picture names are accepted', () {
    expect(PictureStore.nameOf(book.coverPath), name);
    for (final bad in ['../../secret.jpg', 'a.jpg', '$name/..', '']) {
      expect(PictureStore.nameOf('pooks-picture:$bad'), isNull, reason: bad);
      expect(coverImage('pooks-picture:$bad'), isNull);
    }
    // Keeps its chosen spine color too
    final colored = Book(title: 'E', author: 'A', coverPath: book.coverPath, coverColor: CoverColor.navy);
    expect(Book.fromMap(colored.toMap()).coverPath, book.coverPath);
  });

  testWidgets('a chosen picture is shrunk and shown, and a bad file is refused', (tester) async {
    tester.view.physicalSize = const Size(1100, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = PictureStore.shared = PictureStore(Directory('${temp.path}/pictures'));
    addTearDown(() => PictureStore.shared = null);
    Uint8List? choice;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(), home: AddBookScreen(pickPicture: () async => choice)));
    String? cover() => tester.widget<BookCover>(find.byType(BookCover)).book.coverPath;
    Future<void> choose(Uint8List? bytes) async {
      choice = bytes;
      await tester.tap(find.text('Use my own picture'));
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump();
        if (find.text('Adding...').evaluate().isEmpty) break;
      }
      await tester.pumpAndSettle();
    }

    await choose(null);
    expect(cover(), isNull);
    await choose(_png(1200, 1800));
    final name = PictureStore.nameOf(cover())!;
    final saved = img.decodeJpg(store.file(name).readAsBytesSync())!;
    expect((saved.width, saved.height), (600, 900));
    final color = saved.getPixel(300, 450);
    expect((color.r - 200).abs() + (color.g - 30).abs() + (color.b - 60).abs(), lessThan(12));
    expect(find.byWidgetPredicate((w) => w is Image && w.image is FileImage), findsOneWidget);

    await choose(Uint8List.fromList(utf8.encode('not a picture')));
    expect(find.textContaining("couldn't be opened"), findsOneWidget);
    expect(PictureStore.nameOf(cover()), name);
  });
}
