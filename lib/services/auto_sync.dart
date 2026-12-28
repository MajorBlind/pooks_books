import 'dart:async';

import 'package:flutter/widgets.dart';

import '../database/database_helper.dart';
import 'account_service.dart';
import 'sync_service.dart';

// Decides when to sync. Does nothing while signed out.
class AutoSync {
  static final AutoSync instance = AutoSync(DatabaseHelper.instance);

  final DatabaseHelper _library;
  final Future<AccountService> Function() _openAccount;
  final SyncService Function(AccountService account) _createSync;
  final DateTime Function() _now;

  // True when syncing needs the user, not for passing faults like being offline
  final ValueNotifier<bool> needsAttention = ValueNotifier(false);
  // Null while signed out
  final ValueNotifier<SyncStatus?> status = ValueNotifier(null);

  AccountService? _account;
  SyncService? _sync;
  StreamSubscription<void>? _accountChanges;
  AppLifecycleListener? _lifecycle;
  Timer? _everyMinute;
  Timer? _afterEdit;
  DateTime? _lastTry;
  bool _busy = false;
  bool _again = false;

  AutoSync(
    this._library, {
    Future<AccountService> Function()? openAccount,
    SyncService Function(AccountService account)? createSync,
    DateTime Function()? now,
  }) : _openAccount = openAccount ?? AccountService.open,
       _createSync =
           createSync ?? ((account) => SyncService.shared(account.client)),
       _now = now ?? DateTime.now;

  Future<void> start() async {
    try {
      final account = _account = await _openAccount();
      final sync = _sync = _createSync(account);
      sync.status.addListener(_updateAttention);
      _library.localEdits.addListener(_onEdit);
      // Also fires once at the start, which covers launching the app
      _accountChanges = account.changes.listen((_) {
        _updateAttention();
        _run();
      }, onError: (_) {});
      _lifecycle = AppLifecycleListener(onResume: _onResume);
      _everyMinute = Timer.periodic(const Duration(minutes: 1), (_) {
        final state = WidgetsBinding.instance.lifecycleState;
        final hidden =
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused;
        if (!hidden) _run();
      });
      _run();
    } catch (e) {
      // The app works without syncing, and the account screen can try again
      debugPrint('Automatic sync could not start: $e');
    }
  }

  void dispose() {
    _sync?.status.removeListener(_updateAttention);
    _library.localEdits.removeListener(_onEdit);
    _accountChanges?.cancel();
    _lifecycle?.dispose();
    _everyMinute?.cancel();
    _afterEdit?.cancel();
  }

  void _updateAttention() {
    needsAttention.value =
        _account?.email != null && _sync!.status.value.needsAttention;
    status.value = _account?.email == null ? null : _sync!.status.value;
  }

  // Waits for a short pause, so several quick changes are sent together
  void _onEdit() {
    _afterEdit?.cancel();
    _afterEdit = Timer(const Duration(seconds: 2), _run);
  }

  // Switching between windows can bring the app back many times in a row
  void _onResume() {
    final last = _lastTry;
    if (last == null || _now().difference(last).inSeconds >= 10) _run();
  }

  Future<void> _run() async {
    if (_account?.email == null) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        // A sync already under way may have missed the latest change
        _again = _sync!.status.value.running;
        _lastTry = _now();
        await _sync!.sync();
      } while (_again && _account?.email != null);
    } on AccountError {
      // Shown on the account screen, and tried again within a minute
    } finally {
      _busy = false;
      _again = false;
    }
  }
}
