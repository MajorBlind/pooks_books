import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooks_rev/database/database_helper.dart';
import 'package:pooks_rev/services/account_service.dart';
import 'package:pooks_rev/services/auto_sync.dart';
import 'package:pooks_rev/services/sync_service.dart';

class _FakeAccount implements AccountService {
  final _changes = StreamController<void>.broadcast();
  @override
  String? email = 'reader@example.com';

  @override
  Stream<void> get changes => _changes.stream;

  void become(String? value) {
    email = value;
    _changes.add(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSync implements SyncService {
  @override
  final status = ValueNotifier(const SyncStatus());
  int count = 0;
  Completer<void>? hold;
  AccountError? error;

  @override
  Future<SyncResult> sync() async {
    count++;
    status.value = const SyncStatus(running: true);
    await hold?.future;
    status.value = SyncStatus(needsAttention: error?.differentAccount ?? false);
    if (error case final error?) throw error;
    return const SyncResult();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // Only its change signals are used, so no database is opened
  late DatabaseHelper library;
  late _FakeAccount account;
  late _FakeSync sync;
  late AutoSync auto;

  setUp(() {
    library = DatabaseHelper.inFolder('unused');
    account = _FakeAccount();
    sync = _FakeSync();
  });

  Future<void> start(WidgetTester tester) async {
    auto = AutoSync(
      library,
      openAccount: () async => account,
      createSync: (_) => sync,
      now: () => tester.binding.clock.now(),
    );
    await auto.start();
    await tester.pump();
  }

  testWidgets('syncs at launch and every minute', (tester) async {
    await start(tester);
    expect(sync.count, 1);
    await tester.pump(const Duration(seconds: 59));
    expect(sync.count, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(sync.count, 2);
    auto.dispose();
  });

  testWidgets('does nothing while signed out', (tester) async {
    account.email = null;
    await start(tester);
    library.localEdits.value++;
    await tester.pump(const Duration(minutes: 5));
    expect(sync.count, 0);

    account.become('reader@example.com');
    await tester.pump();
    expect(sync.count, 1);
    auto.dispose();
  });

  testWidgets('sends several quick changes together', (tester) async {
    await start(tester);
    for (var i = 0; i < 3; i++) {
      library.localEdits.value++;
      await tester.pump(const Duration(seconds: 1));
    }
    expect(sync.count, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(sync.count, 2);
    auto.dispose();
  });

  testWidgets('a change made during a sync is sent afterwards', (tester) async {
    sync.hold = Completer();
    await start(tester);
    library.localEdits.value++;
    await tester.pump(const Duration(seconds: 2));
    expect(sync.count, 1);
    sync.hold!.complete();
    await tester.pump();
    expect(sync.count, 2);
    auto.dispose();
  });

  testWidgets('syncs on returning to the app, but not constantly', (
    tester,
  ) async {
    void leaveAndReturn() {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }

    leaveAndReturn();
    await start(tester);
    leaveAndReturn();
    await tester.pump();
    expect(sync.count, 1);
    await tester.pump(const Duration(seconds: 10));
    leaveAndReturn();
    await tester.pump();
    expect(sync.count, 2);
    auto.dispose();
  });

  testWidgets('keeps trying after a failure', (tester) async {
    sync.error = const AccountError('offline');
    await start(tester);
    expect(auto.needsAttention.value, isFalse);
    sync.error = null;
    await tester.pump(const Duration(minutes: 1));
    expect(sync.count, 2);
    auto.dispose();
  });

  testWidgets('asks for attention only while signed in', (tester) async {
    sync.error = const AccountError('other', differentAccount: true);
    await start(tester);
    expect(auto.needsAttention.value, isTrue);
    account.become(null);
    await tester.pump();
    expect(auto.needsAttention.value, isFalse);
    auto.dispose();
  });

  testWidgets('a failure to open accounts does not stop the app', (
    tester,
  ) async {
    auto = AutoSync(library, openAccount: () async => throw StateError('no'));
    await auto.start();
    expect(tester.takeException(), isNull);
    auto.dispose();
  });
}
