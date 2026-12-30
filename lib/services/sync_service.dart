import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../database/database_helper.dart';
import '../models/duplicate_pair.dart';
import 'account_service.dart';
import 'goal_sync.dart';
import 'picture_store.dart';
import 'picture_sync.dart';

const _pullSize = 200;
const _pushSize = 50;

// The server stamps a change just before it becomes visible, so read a little
// further back each time to avoid missing one. Seeing a change twice is harmless.
const _overlap = Duration(minutes: 5);

class SyncResult {
  final int received;
  final int sent;
  // Books the server refused, described for the user
  final List<String> problems;
  // Books held back until the user chooses whether to combine them
  final List<DuplicatePair> duplicates;
  // Set when the books synced but some of the user's own pictures didn't.
  // They're tried again at the next sync.
  final String? pictureProblem;
  // The same for reading goals
  final String? goalProblem;

  const SyncResult({
    this.received = 0,
    this.sent = 0,
    this.problems = const [],
    this.duplicates = const [],
    this.pictureProblem,
    this.goalProblem,
  });
}

class SyncStatus {
  final bool running;
  final DateTime? lastSynced;
  final String? error;
  // How many books are waiting for the user to choose whether to combine them
  final int waiting;
  // True when syncing can't finish without the user
  final bool needsAttention;

  const SyncStatus({
    this.running = false,
    this.lastSynced,
    this.error,
    this.waiting = 0,
    this.needsAttention = false,
  });
}

class SyncService {
  final ValueNotifier<SyncStatus> status = ValueNotifier(const SyncStatus());

  final DatabaseHelper _library;
  final SupabaseClient _client;
  final PictureSync? _pictures;
  Future<SyncResult>? _running;

  SyncService(this._library, this._client, {PictureStore? pictures})
    : _pictures = pictures == null
          ? null
          : PictureSync(_library, _client, pictures);

  static SyncService? _shared;

  static SyncService shared(SupabaseClient client) =>
      _shared ??= SyncService(
        DatabaseHelper.instance,
        client,
        pictures: PictureStore.shared,
      );

  // Only one sync runs at a time; asking again joins the one in progress
  Future<SyncResult> sync() =>
      _running ??= _syncAndReport().whenComplete(() => _running = null);

  Future<SyncResult> _syncAndReport() async {
    final before = status.value;
    status.value = SyncStatus(
      running: true,
      lastSynced: before.lastSynced,
      error: before.error,
      waiting: before.waiting,
      needsAttention: before.needsAttention,
    );
    try {
      final result = await _sync();
      status.value = SyncStatus(
        lastSynced: await _library.markSynced(),
        error: [
          ...result.problems,
          ?result.goalProblem,
          ?result.pictureProblem,
        ].join('\n').nullIfEmpty,
        waiting: result.duplicates.length,
        needsAttention:
            result.problems.isNotEmpty || result.duplicates.isNotEmpty,
      );
      return result;
    } catch (e) {
      final error = e is AccountError
          ? e
          : AccountError('Something went wrong: $e');
      status.value = SyncStatus(
        lastSynced: await _lastSynced(),
        error: error.message,
        waiting: before.waiting,
        needsAttention: before.waiting > 0 || error.differentAccount,
      );
      throw error;
    }
  }

  // Read from the library, so it's known even when starting offline
  Future<DateTime?> _lastSynced() async {
    try {
      return (await _library.syncState()).lastSynced;
    } catch (_) {
      return null;
    }
  }

  // Forgets which account this library belongs to. Books are kept.
  Future<void> unlink() async {
    // A sync still finishing could otherwise link it again
    try {
      await _running;
    } catch (_) {}
    await _library.linkTo(null);
    status.value = const SyncStatus();
  }

  // Moves this library to the signed-in account. The old account keeps its
  // online books.
  Future<void> relink() => _library.linkTo(_client.auth.currentUser?.id);

  Future<void> resolveDuplicates(Map<DuplicatePair, DuplicateChoice> choices) =>
      _library.resolveDuplicates(choices);

  Future<SyncResult> _sync() async {
    final userId = _client.auth.currentUser?.id;
    if (userId == null) throw const AccountError('Sign in to sync your library.');

    final state = await _library.syncState();
    if (state.userId == null) {
      await _library.linkTo(userId);
    } else if (state.userId != userId) {
      throw const AccountError(
        'The library on this device belongs to a different account.',
        differentAccount: true,
      );
    }

    // Read first, so books changed on both sides are settled before sending
    var received = await _pull(userId);
    final duplicates = await _library.findDuplicates();
    final push = await _push(userId);
    // The server kept its own copy of some books, so fetch those
    if (push.skipped) received += await _pull(userId);
    String? goalProblem;
    try {
      await GoalSync(_library, _client).sync(userId);
    } catch (e) {
      // Never holds back the books
      goalProblem = "Your books are synced, but your reading goal isn't yet. $e";
    }
    String? pictureProblem;
    try {
      await _pictures?.sync(userId);
    } catch (e) {
      // Never holds back the books
      pictureProblem = "Your books are synced, but some of your own pictures aren't yet. $e";
    }
    return SyncResult(
      pictureProblem: pictureProblem,
      goalProblem: goalProblem,
      received: received,
      sent: push.sent,
      problems: push.problems,
      duplicates: duplicates,
    );
  }

  Future<int> _pull(String userId) async {
    final start = (await _library.syncState()).pulledTo;
    var changed = 0;
    Map<String, dynamic>? last;

    while (true) {
      final previous = last;
      final rows = await runRequest(() async {
        var query = _client.from('books').select().eq('user_id', userId);
        if (previous != null) {
          final time = previous['changed_at'];
          query = query.or(
            'changed_at.gt."$time",'
            'and(changed_at.eq."$time",uuid.gt.${previous['uuid']})',
          );
        } else if (start != null) {
          final from = DateTime.parse(start).toUtc().subtract(_overlap);
          query = query.gte('changed_at', from.toIso8601String());
        }
        return await query
            .order('changed_at', ascending: true)
            .order('uuid', ascending: true)
            .limit(_pullSize);
      });
      if (rows.isEmpty) return changed;

      last = rows.last;
      final reached = rows.last['changed_at'] as String;
      final isFurther =
          start == null || DateTime.parse(reached).isAfter(DateTime.parse(start));
      changed += await _library.mergeFromServer(
        userId,
        rows.map(_fromServer).toList(),
        isFurther ? reached : start,
      );
      if (rows.length < _pullSize) return changed;
    }
  }

  Future<({int sent, bool skipped, List<String> problems})> _push(
    String userId,
  ) async {
    final unsent = await _library.unsentBooks();
    final problems = <String>[];
    var sent = 0;
    var refused = 0;

    for (var i = 0; i < unsent.length; i += _pushSize) {
      final batch = unsent.skip(i).take(_pushSize).toList();
      final stored = await _send(userId, batch);
      if (stored != null) {
        sent += stored;
        continue;
      }
      // One bad book makes the server refuse the whole batch, so send them
      // one at a time to let the others through
      for (final book in batch) {
        final one = await _send(userId, [book]);
        if (one != null) {
          sent += one;
        } else {
          refused++;
          problems.add(
            '"${book['title']}" could not be synced. '
            'One of its fields may be too long.',
          );
        }
      }
    }
    return (
      sent: sent,
      skipped: sent + refused < unsent.length,
      problems: problems,
    );
  }

  // Returns how many books the server stored, or null if it refused the data.
  // The server silently skips books when its own copy is as new or newer.
  Future<int?> _send(String userId, List<Map<String, Object?>> books) async {
    final stored = await runRequest(() async {
      try {
        return await _client
            .from('books')
            .upsert(
              books.map((book) => _toServer(userId, book)).toList(),
              onConflict: 'user_id,uuid',
            )
            .select('uuid,updated_at');
      } on PostgrestException catch (e) {
        // Classes 22 and 23 mean invalid data, rather than a passing fault
        final code = e.code ?? '';
        if (code.startsWith('22') || code.startsWith('23')) return null;
        rethrow;
      }
    });
    if (stored == null) return null;
    await _library.markSent({
      for (final row in stored) row['uuid'] as String: row['updated_at'] as int,
    });
    return stored.length;
  }
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}

Map<String, Object?> _toServer(String userId, Map<String, Object?> book) => {
  'user_id': userId,
  'uuid': book['uuid'],
  'title': book['title'],
  'author': book['author'],
  'series': book['series'],
  'status': book['status'],
  // The app stores local midnight; only the day matters
  'start_date': (book['startDate'] as String?)?.substring(0, 10),
  'finish_date': (book['finishDate'] as String?)?.substring(0, 10),
  'rating': book['rating'],
  'spice_rating': book['spiceRating'],
  'notes': book['notes'],
  'summary': book['summary'],
  'quote': book['quote'],
  'cover_path': book['coverPath'],
  'characters': jsonDecode(book['characters'] as String? ?? '[]'),
  'feelings': jsonDecode(book['feelings'] as String? ?? '[]'),
  'would_recommend': switch (book['wouldRecommend']) {
    null => null,
    final value => value == 1,
  },
  'updated_at': book['updatedAt'],
  'deleted_at': book['deletedAt'],
};

Map<String, Object?> _fromServer(Map<String, dynamic> row) => {
  'uuid': row['uuid'],
  'title': row['title'],
  'author': row['author'],
  'series': row['series'],
  'status': row['status'],
  'startDate': _localMidnight(row['start_date']),
  'finishDate': _localMidnight(row['finish_date']),
  'rating': (row['rating'] as num?)?.toDouble(),
  'spiceRating': row['spice_rating'],
  'notes': row['notes'],
  'summary': row['summary'],
  'quote': row['quote'],
  'coverPath': row['cover_path'],
  'characters': jsonEncode(row['characters']),
  'feelings': jsonEncode(row['feelings']),
  'wouldRecommend': switch (row['would_recommend']) {
    null => null,
    final value => value == true ? 1 : 0,
  },
  'updatedAt': row['updated_at'],
  'deletedAt': row['deleted_at'],
};

String? _localMidnight(Object? date) =>
    date == null ? null : DateTime.parse(date as String).toIso8601String();
