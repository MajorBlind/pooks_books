import 'dart:math';

import 'book.dart';

const mostBooksInGoal = 1000;

// How a year's reading compares with its goal
class GoalProgress {
  final int year;
  final int goal;
  final int read;

  const GoalProgress({required this.year, required this.goal, required this.read});

  GoalProgress.of(List<Book> books, {required this.year, required this.goal})
    : read = books
          .where((b) => b.status == ReadingStatus.read && b.finishDate?.year == year)
          .length;

  bool get isReached => read >= goal;
  double get fraction => min(read / goal, 1);

  // Books that can't be placed in any year
  static int countUndated(List<Book> books) => books
      .where((b) => b.status == ReadingStatus.read && b.finishDate == null)
      .length;

  // How it's going, kindly
  String describe(DateTime now) {
    if (read > goal) return 'You did it, with ${read - goal} to spare!';
    if (isReached) return 'You did it! You reached your goal.';

    // In UTC, because a day can be 23 or 25 hours long otherwise
    final today = DateTime.utc(now.year, now.month, now.day);
    final start = DateTime.utc(year), end = DateTime.utc(year + 1);
    final expected =
        goal * today.difference(start).inDays / end.difference(start).inDays;
    final ahead = read - expected.ceil();
    if (ahead > 0) return '${_books(ahead)} ahead. Lovely pace!';

    final left = goal - read;
    final daysLeft = end.difference(today).inDays;
    if (daysLeft <= 31) return '${_books(left)} to go before the year ends.';
    final perMonth = (left / (daysLeft / 30.4)).ceil();
    return 'About ${_books(perMonth)} a month to get there.';
  }

  static String _books(int count) => count == 1 ? '1 book' : '$count books';
}
