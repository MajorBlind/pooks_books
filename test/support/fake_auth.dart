import 'dart:convert';

const fakeUserId = 'aaaaaaaa-0000-4000-8000-000000000001';
const fakeEmail = 'reader@example.com';

String _part(Object value) =>
    base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');

Map<String, Object?> fakeUser({bool existing = false}) => {
  'id': fakeUserId,
  'aud': 'authenticated',
  'email': fakeEmail,
  'created_at': '2026-12-28T00:00:00Z',
  'app_metadata': <String, Object?>{},
  'user_metadata': <String, Object?>{},
  'identities': existing
      ? <Object>[]
      : [
          {
            'id': '1',
            'identity_id': '1',
            'user_id': fakeUserId,
            'provider': 'email',
            'identity_data': <String, Object?>{},
            'created_at': '2026-12-28T00:00:00Z',
            'last_sign_in_at': '2026-12-28T00:00:00Z',
          },
        ],
};

Map<String, Object?> get fakeSession {
  final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
  return {
    'access_token':
        '${_part({'alg': 'HS256', 'typ': 'JWT'})}.${_part({'exp': expires, 'sub': fakeUserId})}.c2ln',
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at': expires,
    'refresh_token': 'refresh',
    'user': fakeUser(),
  };
}
