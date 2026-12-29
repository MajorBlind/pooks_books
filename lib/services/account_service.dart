import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'picture_sync.dart';

// Both values are meant to be public. The database's own rules are what keep
// each user's books private. Never put a secret or service_role key here.
const _supabaseUrl = 'https://axshdrmkeehpdcthqaps.supabase.co';
const _supabaseKey = 'sb_publishable_Hr-ZxXBbiUe9KQGxHOtjgQ_-xX45dlN';

const _timeout = Duration(seconds: 20);

// A problem described in words that can be shown to the user
class AccountError implements Exception {
  final String message;
  // True when the account exists but its email hasn't been confirmed yet
  final bool needsConfirmation;
  // True when the library on this device was synced with another account
  final bool differentAccount;

  const AccountError(
    this.message, {
    this.needsConfirmation = false,
    this.differentAccount = false,
  });

  @override
  String toString() => message;
}

const _offline = AccountError(
  "Couldn't reach the server. Check your internet connection and try again.",
);

// Runs a request and turns any failure into an AccountError
Future<T> runRequest<T>(Future<T> Function() action) async {
  try {
    return await action().timeout(_timeout);
  } on AccountError {
    rethrow;
  } on AuthRetryableFetchException {
    throw _offline;
  } on TimeoutException {
    throw _offline;
  } on http.ClientException {
    throw _offline;
  } on SocketException {
    throw _offline;
  } on AuthException catch (e) {
    throw _describe(e);
  } on PostgrestException catch (e) {
    if (e.message.contains('device_clock_ahead')) {
      throw const AccountError(
        "This device's date or time looks wrong. Fix it, then try again.",
      );
    }
    throw AccountError('Something went wrong: ${e.message}');
  } catch (e) {
    throw AccountError('Something went wrong: $e');
  }
}

class AccountService {
  final SupabaseClient _client;
  // A reset code works only once, so remember it if a later step fails
  String? _acceptedResetCode;

  AccountService(this._client);

  static Future<AccountService>? _opening;

  // Starts Supabase the first time it's needed and restores a saved sign-in
  static Future<AccountService> open() async {
    final opening = _opening ??= _start();
    try {
      return await opening;
    } catch (_) {
      if (identical(_opening, opening)) _opening = null;
      rethrow;
    }
  }

  static Future<AccountService> _start() async {
    final supabase = await Supabase.initialize(
      url: _supabaseUrl,
      publishableKey: _supabaseKey,
      // Emails use codes, so the app doesn't need to open links
      authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
      debug: false,
    );
    return AccountService(supabase.client);
  }

  SupabaseClient get client => _client;

  // The signed-in user's email, or null when signed out
  String? get email => _client.auth.currentUser?.email;

  Stream<void> get changes => _client.auth.onAuthStateChange;

  // Returns true if a code was emailed and must be entered to finish
  Future<bool> createAccount(String email, String password) => runRequest(() async {
    final result = await _client.auth.signUp(email: email, password: password);
    // Supabase reports an existing account as a user with no identities
    if (result.session == null && (result.user?.identities?.isEmpty ?? false)) {
      throw const AccountError(
        'This email already has an account. Try signing in instead.',
      );
    }
    return result.session == null;
  });

  Future<void> confirmEmail(String email, String code) => runRequest(
    () => _client.auth.verifyOTP(
      email: email,
      token: code,
      type: OtpType.signup,
    ),
  );

  Future<void> resendConfirmation(String email) =>
      runRequest(() => _client.auth.resend(email: email, type: OtpType.signup));

  Future<void> signIn(String email, String password) => runRequest(
    () => _client.auth.signInWithPassword(email: email, password: password),
  );

  Future<void> sendPasswordReset(String email) =>
      runRequest(() => _client.auth.resetPasswordForEmail(email));

  Future<void> resetPassword(String email, String code, String password) =>
      runRequest(() async {
        if (_acceptedResetCode != code) {
          await _client.auth.verifyOTP(
            email: email,
            token: code,
            type: OtpType.recovery,
          );
          _acceptedResetCode = code;
        }
        await _client.auth.updateUser(UserAttributes(password: password));
        _acceptedResetCode = null;
      });

  // Signs out this device only, and works offline
  Future<void> signOut() async {
    try {
      await _client.auth.signOut().timeout(_timeout);
    } catch (_) {
      // The device is already signed out; only telling the server failed
    }
  }

  // Deletes the account and its online books and pictures. Books on this device are kept.
  Future<void> deleteAccount() async {
    // First, because only the account itself is allowed to remove them
    if (_client.auth.currentUser?.id case final id?) {
      await PictureSync.removeAll(_client, id);
    }
    await runRequest(() => _client.rpc('delete_my_account'));
    await signOut();
  }
}

AccountError _describe(AuthException e) => switch (e.code) {
  'invalid_credentials' => const AccountError(
    "That email and password don't match an account.",
  ),
  'email_not_confirmed' => const AccountError(
    'Confirm your email address before signing in.',
    needsConfirmation: true,
  ),
  'user_already_exists' || 'email_exists' => const AccountError(
    'This email already has an account. Try signing in instead.',
  ),
  'otp_expired' => const AccountError(
    'That code is wrong or has expired. Check it, or ask for a new one.',
  ),
  'weak_password' => const AccountError(
    'That password is too easy to guess. Try a longer one.',
  ),
  'same_password' => const AccountError(
    'Choose a password that is different from your old one.',
  ),
  'email_address_invalid' || 'validation_failed' => const AccountError(
    "That email address doesn't look right.",
  ),
  'email_address_not_authorized' => const AccountError(
    "The app can't send email to this address yet.",
  ),
  'over_email_send_rate_limit' ||
  'over_request_rate_limit' => const AccountError(
    'Too many attempts. Wait a while, then try again.',
  ),
  _ => AccountError('Something went wrong: ${e.message}'),
};
