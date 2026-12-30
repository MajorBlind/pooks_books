import 'package:supabase_flutter/supabase_flutter.dart';

import '../database/database_helper.dart';
import 'account_service.dart';

// Copies yearly reading goals to and from the account. Runs after the books
// have synced. There's one small row per year, so it reads them all each time.
class GoalSync {
  final DatabaseHelper _library;
  final SupabaseClient _client;

  const GoalSync(this._library, this._client);

  Future<void> sync(String userId) async {
    final rows = await runRequest(
      () async => await _client
          .from('reading_goals')
          .select('year,goal,updated_at')
          .eq('user_id', userId),
    );
    await _library.mergeGoals(userId, [
      for (final row in rows)
        (
          year: row['year'] as int,
          goal: row['goal'] as int?,
          updatedAt: row['updated_at'] as int,
        ),
    ]);

    final unsent = await _library.unsentGoals();
    if (unsent.isEmpty) return;
    // Leaves out any goal the server has a newer copy of. The next sync reads it.
    final stored = await runRequest(
      () async => await _client
          .from('reading_goals')
          .upsert([
            for (final goal in unsent)
              {
                'user_id': userId,
                'year': goal.year,
                'goal': goal.goal,
                'updated_at': goal.updatedAt,
              },
          ], onConflict: 'user_id,year')
          .select('year,updated_at'),
    );
    await _library.markGoalsSent({
      for (final row in stored) row['year'] as int: row['updated_at'] as int,
    });
  }
}
