import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pooks_rev/screens/account_screen.dart';
import 'package:pooks_rev/services/account_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _email = 'reader@example.com';

String _part(Object value) =>
    base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');

Map<String, Object?> _user({bool existing = false}) => {
  'id': 'aaaaaaaa-0000-4000-8000-000000000001',
  'aud': 'authenticated',
  'email': _email,
  'created_at': '2026-12-28T00:00:00Z',
  'app_metadata': <String, Object?>{},
  'user_metadata': <String, Object?>{},
  'identities': existing
      ? <Object>[]
      : [
          {
            'id': '1',
            'identity_id': '1',
            'user_id': 'aaaaaaaa-0000-4000-8000-000000000001',
            'provider': 'email',
            'identity_data': <String, Object?>{},
            'created_at': '2026-12-28T00:00:00Z',
            'last_sign_in_at': '2026-12-28T00:00:00Z',
          },
        ],
};

Map<String, Object?> get _session {
  final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
  return {
    'access_token':
        '${_part({'alg': 'HS256', 'typ': 'JWT'})}.${_part({'exp': expires, 'sub': 'a'})}.c2ln',
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at': expires,
    'refresh_token': 'refresh',
    'user': _user(),
  };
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

  setUp(() => server = _FakeServer());

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(home: AccountScreen(service: server.service)),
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
    server.on(_token, [(200, _session)]);
    await show(tester);
    await enter(tester, 'Email', ' $_email ');
    await enter(tester, 'Password', 'correct horse');
    await tap(tester, 'Sign in');
  }

  testWidgets('signs in, then signs out even when offline', (tester) async {
    await signIn(tester);
    expect(find.text(_email), findsOneWidget);
    expect(server.bodies.first['email'], _email);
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
    await enter(tester, 'Email', _email);
    await enter(tester, 'Password', 'wrong');
    await tap(tester, 'Sign in');
    expect(find.textContaining("don't match an account"), findsOneWidget);

    server.replies.clear();
    await tap(tester, 'Sign in');
    expect(find.textContaining("Couldn't reach the server"), findsOneWidget);
    expect(server.service.email, isNull);
  });

  testWidgets('creates an account after confirming the code', (tester) async {
    server.on(_signUp, [(200, _user())]);
    server.on(_verify, [_problem(403, 'otp_expired'), (200, _session)]);
    await show(tester);
    await tap(tester, 'Create an account');
    await enter(tester, 'Email', _email);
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
    server.on(_signUp, [(200, _user(existing: true))]);
    await show(tester);
    await tap(tester, 'Create an account');
    await enter(tester, 'Email', _email);
    await enter(tester, 'New password', 'long enough');
    await tap(tester, 'Create account');
    expect(find.textContaining('already has an account'), findsOneWidget);
  });

  testWidgets('an unconfirmed account is asked for its code', (tester) async {
    server.on(_token, [_problem(400, 'email_not_confirmed')]);
    await show(tester);
    await enter(tester, 'Email', _email);
    await enter(tester, 'Password', 'correct horse');
    await tap(tester, 'Sign in');
    expect(find.text('Confirm Your Email'), findsOneWidget);
    expect(find.textContaining('before signing in'), findsOneWidget);
  });

  testWidgets('a rejected new password does not waste the code', (tester) async {
    server.on(_recover, [(200, {})]);
    server.on(_verify, [(200, _session), _problem(403, 'otp_expired')]);
    server.on(_userPath, [_problem(422, 'same_password'), (200, _user())]);
    await show(tester);
    await tap(tester, 'Forgot your password?');
    await enter(tester, 'Email', _email);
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
    expect(server.service.email, _email);

    server.on(_delete, [(204, null)]);
    await tap(tester, 'Delete account');
    await tap(tester, 'Delete account');
    expect(find.text('Your account was deleted.'), findsOneWidget);
    expect(server.service.email, isNull);
  });
}
