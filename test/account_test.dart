import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pooks_rev/models/book.dart';
import 'package:pooks_rev/models/duplicate_pair.dart';
import 'package:pooks_rev/screens/account_screen.dart';
import 'package:pooks_rev/services/account_service.dart';
import 'package:pooks_rev/services/sync_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/fake_auth.dart';

// Replaces syncing, which has its own tests
class _FakeSync implements SyncService {
  @override
  final status = ValueNotifier(const SyncStatus());

  SyncResult result = const SyncResult();
  bool unlinked = false;
  bool belongsToAnother = false;
  Map<DuplicatePair, DuplicateChoice>? choices;

  @override
  Future<SyncResult> sync() async {
    if (belongsToAnother) {
      throw const AccountError('A different account.', differentAccount: true);
    }
    status.value = SyncStatus(
      lastSynced: DateTime.now(),
      error: result.problems.isEmpty ? null : result.problems.join('\n'),
      waiting: result.duplicates.length,
    );
    return result;
  }

  @override
  Future<void> relink() async => belongsToAnother = false;

  @override
  Future<void> resolveDuplicates(
    Map<DuplicatePair, DuplicateChoice> choices,
  ) async {
    this.choices = choices;
    result = const SyncResult();
  }

  @override
  Future<void> unlink() async => unlinked = true;
}

// Stands in for Supabase, so tests never touch real accounts or send email
class _FakeServer {
  final requests = <String>[];
  final bodies = <Map<String, dynamic>>[];
  final replies = <String, List<(int, Object?)>>{};

  // Queues replies for a path; the last one repeats
  void on(String path, List<(int, Object?)> answers) => replies[path] = answers;

  late final client = SupabaseClient(
    'https://example.supabase.co',
    'sb_publishable_test',
    authOptions: const AuthClientOptions(
      autoRefreshToken: false,
      authFlowType: AuthFlowType.implicit,
    ),
    httpClient: MockClient((request) async {
      final path = request.url.path;
      requests.add(path);
      bodies.add(
        request.body.isEmpty ? {} : jsonDecode(request.body) ?? {},
      );
      final queue = replies[path];
      if (queue == null) throw http.ClientException('offline');
      final (status, body) = queue.length > 1 ? queue.removeAt(0) : queue.first;
      return http.Response(
        body == null ? '' : jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    }),
  );

  late final service = AccountService(client);
}

(int, Object?) _problem(int status, String code) => (
  status,
  {'code': status, 'error_code': code, 'msg': code},
);

const _token = '/auth/v1/token';
const _signUp = '/auth/v1/signup';
const _verify = '/auth/v1/verify';
const _userPath = '/auth/v1/user';
const _logout = '/auth/v1/logout';
const _recover = '/auth/v1/recover';
const _delete = '/rest/v1/rpc/delete_my_account';

void main() {
  late _FakeServer server;

  late _FakeSync sync;

  setUp(() {
    server = _FakeServer();
    sync = _FakeSync();
  });

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: AccountScreen(service: server.service, sync: sync)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String label, String text) =>
      tester.enterText(find.widgetWithText(TextField, label), text);

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester) async {
    server.on(_token, [(200, fakeSession)]);
    await show(tester);
    await enter(tester, 'Email', ' $fakeEmail ');
    await enter(tester, 'Password', 'correct horse');
    await tap(tester, 'Sign in');
  }

  testWidgets('signs in, then signs out even when offline', (tester) async {
    await signIn(tester);
    expect(find.text(fakeEmail), findsOneWidget);
    expect(server.bodies.first['email'], fakeEmail);
    expect(server.bodies.first['password'], 'correct horse');

    // No reply is set for signing out, so the server can't be reached
    await tap(tester, 'Sign out');
    expect(server.requests, contains(_logout));
    expect(server.service.email, isNull);
    expect(find.text('Forgot your password?'), findsOneWidget);
  });

  testWidgets('explains a wrong password and lost connection', (tester) async {
    server.on(_token, [_problem(400, 'invalid_credentials')]);
    await show(tester);
    await enter(tester, 'Email', fakeEmail);
    await enter(tester, 'Password', 'wrong');
    await tap(tester, 'Sign in');
    expect(find.textContaining("don't match an account"), findsOneWidget);

    server.replies.clear();
    await tap(tester, 'Sign in');
    expect(find.textContaining("Couldn't reach the server"), findsOneWidget);
    expect(server.service.email, isNull);
  });

  testWidgets('creates an account after confirming the code', (tester) async {
    server.on(_signUp, [(200, fakeUser())]);
    server.on(_verify, [_problem(403, 'otp_expired'), (200, fakeSession)]);
    await show(tester);
    await tap(tester, 'Create an account');
    await enter(tester, 'Email', fakeEmail);
    await enter(tester, 'New password', 'short');
    await tap(tester, 'Create account');
    expect(find.textContaining('at least 8 characters'), findsOneWidget);
    expect(server.requests, isEmpty);

    await enter(tester, 'New password', 'long enough');
    await tap(tester, 'Create account');
    expect(find.text('Confirm Your Email'), findsOneWidget);

    await enter(tester, 'Code', '000000');
    await tap(tester, 'Confirm');
    expect(find.textContaining('wrong or has expired'), findsOneWidget);

    await enter(tester, 'Code', '123456');
    await tap(tester, 'Confirm');
    expect(server.bodies.last['token'], '123456');
    expect(server.bodies.last['type'], 'signup');
    expect(find.text('Signed In'), findsOneWidget);
  });

  testWidgets('says when an email already has an account', (tester) async {
    server.on(_signUp, [(200, fakeUser(existing: true))]);
    await show(tester);
    await tap(tester, 'Create an account');
    await enter(tester, 'Email', fakeEmail);
    await enter(tester, 'New password', 'long enough');
    await tap(tester, 'Create account');
    expect(find.textContaining('already has an account'), findsOneWidget);
  });

  testWidgets('an unconfirmed account is asked for its code', (tester) async {
    server.on(_token, [_problem(400, 'email_not_confirmed')]);
    await show(tester);
    await enter(tester, 'Email', fakeEmail);
    await enter(tester, 'Password', 'correct horse');
    await tap(tester, 'Sign in');
    expect(find.text('Confirm Your Email'), findsOneWidget);
    expect(find.textContaining('before signing in'), findsOneWidget);
  });

  testWidgets('a rejected new password does not waste the code', (tester) async {
    server.on(_recover, [(200, {})]);
    server.on(_verify, [(200, fakeSession), _problem(403, 'otp_expired')]);
    server.on(_userPath, [_problem(422, 'same_password'), (200, fakeUser())]);
    await show(tester);
    await tap(tester, 'Forgot your password?');
    await enter(tester, 'Email', fakeEmail);
    await tap(tester, 'Send code');
    await enter(tester, 'Code', '123456');
    await enter(tester, 'New password', 'old password');
    await tap(tester, 'Change password');
    expect(find.textContaining('different from your old one'), findsOneWidget);
    expect(find.text('Choose a New Password'), findsOneWidget);

    await enter(tester, 'New password', 'new password');
    await tap(tester, 'Change password');
    expect(find.text('Your password was changed.'), findsOneWidget);
    expect(find.text('Signed In'), findsOneWidget);
    expect(server.requests.where((r) => r == _verify), hasLength(1));
    expect(server.bodies.last['password'], 'new password');
  });

  testWidgets('deletes an account only after confirming', (tester) async {
    await signIn(tester);
    server.on(_logout, [(204, null)]);
    await tap(tester, 'Delete account');
    await tap(tester, 'Cancel');
    expect(server.requests, isNot(contains(_delete)));

    // A failed deletion must not look like it worked
    await tap(tester, 'Delete account');
    await tap(tester, 'Delete account');
    expect(find.textContaining("Couldn't reach the server"), findsOneWidget);
    expect(server.service.email, fakeEmail);
    expect(sync.unlinked, isFalse);

    server.on('/storage/v1/object/list/covers', [(200, <Object>[])]);
    server.on(_delete, [(204, null)]);
    await tap(tester, 'Delete account');
    await tap(tester, 'Delete account');
    expect(find.text('Your account was deleted.'), findsOneWidget);
    expect(sync.unlinked, isTrue);
    expect(server.service.email, isNull);
  });

  testWidgets('Sync now reports success and problems', (tester) async {
    await signIn(tester);
    await tap(tester, 'Sync now');
    expect(find.text('Your library is up to date.'), findsOneWidget);

    sync.result = const SyncResult(problems: ['"Dune" could not be synced.']);
    await tap(tester, 'Sync now');
    expect(find.text('"Dune" could not be synced.'), findsOneWidget);
    expect(find.text('Your library is up to date.'), findsNothing);
  });

  testWidgets('asks about duplicates, and can decide later', (tester) async {
    DuplicatePair pair(String title, double here, double online) =>
        DuplicatePair(
          here: Book(id: 1, title: title, author: 'x', rating: here),
          online: Book(id: 2, title: title, author: 'x', rating: online),
          hereEdited: 1,
          onlineEdited: 1,
        );
    final differs = pair('Dune', 4, 5), same = pair('Emma', 3, 3);
    await signIn(tester);
    sync.result = SyncResult(duplicates: [differs, same]);

    await tap(tester, 'Sync now');
    expect(find.text('This device'), findsOneWidget);
    expect(find.text('4/5'), findsOneWidget);
    expect(find.text('5/5'), findsOneWidget);
    await tap(tester, 'Decide later');
    expect(sync.choices, isNull);
    expect(find.textContaining('2 books are on this device'), findsOneWidget);

    await tap(tester, 'Sync now');
    await tester.ensureVisible(find.text('Combine, using the online details'));
    await tester.pumpAndSettle();
    await tap(tester, 'Combine, using the online details');
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    await tap(tester, 'Keep both');
    await tap(tester, 'Continue');
    expect(sync.choices, {
      differs: DuplicateChoice.combineKeepingOnline,
      same: DuplicateChoice.keepBoth,
    });
    expect(find.text('Your library is up to date.'), findsOneWidget);
  });

  testWidgets('moves a library to another account only if asked', (tester) async {
    await signIn(tester);
    sync.belongsToAnother = true;
    await tap(tester, 'Sync now');
    await tap(tester, 'Cancel');
    expect(sync.belongsToAnother, isTrue);
    expect(find.text('A different account.'), findsOneWidget);

    await tap(tester, 'Sync now');
    await tap(tester, 'Add to this account');
    expect(sync.belongsToAnother, isFalse);
    expect(find.text('Your library is up to date.'), findsOneWidget);
  });

  testWidgets('shows sync progress, time and errors', (tester) async {
    await signIn(tester);
    expect(find.text('Not synced yet'), findsOneWidget);

    sync.status.value = const SyncStatus(running: true);
    await tester.pump();
    expect(find.text('Syncing...'), findsOneWidget);

    sync.status.value = SyncStatus(
      lastSynced: DateTime.now().subtract(const Duration(minutes: 5)),
      error: 'No connection.',
    );
    await tester.pump();
    expect(find.text('Last synced 5 minutes ago'), findsOneWidget);
    expect(find.text('No connection.'), findsOneWidget);

    sync.status.value = SyncStatus(lastSynced: DateTime(2026, 1, 2, 0, 5));
    await tester.pump();
    expect(find.text('Last synced 1/2/2026 at 12:05 AM'), findsOneWidget);
    expect(find.text('No connection.'), findsNothing);
  });
}
