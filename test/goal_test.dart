import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooks_rev/database/database_helper.dart';
import 'package:pooks_rev/models/book.dart';
import 'package:pooks_rev/models/reading_goal.dart';
import 'package:pooks_rev/screens/goals_screen.dart';
import 'package:pooks_rev/theme.dart';

Book _read(DateTime? finished, {ReadingStatus status = ReadingStatus.read}) =>
    Book(title: 'Emma', author: 'Jane Austen', status: status, finishDate: finished);

void main() {
  test('only books finished in the year count', () {
    final books = [
      _read(DateTime(2026, 1, 1)),
      _read(DateTime(2026, 12, 31)),
      _read(DateTime(2025, 12, 31)),
      _read(DateTime(2027, 1, 1)),
      _read(null),
      // Being read again, with the old date still there
      _read(DateTime(2026, 5, 5), status: ReadingStatus.reading),
    ];
    expect(GoalProgress.of(books, year: 2026, goal: 10).read, 2);
    expect(GoalProgress.countUndated(books), 1);
  });

  test('the words fit how the year is going', () {
    String say(int read, int goal, DateTime now) =>
        GoalProgress(year: 2026, goal: goal, read: read).describe(now);
    final july = DateTime(2026, 7, 2, 23);

    expect(say(0, 24, DateTime(2026)), 'About 2 books a month to get there.');
    expect(say(0, 12, DateTime(2026)), 'About 1 book a month to get there.');
    expect(say(1, 24, DateTime(2026)), '1 book ahead. Lovely pace!');
    expect(say(14, 24, july), '2 books ahead. Lovely pace!');
    expect(say(12, 24, july), 'About 2 books a month to get there.');
    expect(say(0, 24, july), 'About 4 books a month to get there.');
    expect(say(20, 24, DateTime(2026, 12, 20)), '4 books to go before the year ends.');
    expect(say(23, 24, DateTime(2026, 12, 31, 23)), '1 book to go before the year ends.');
    expect(say(24, 24, july), 'You did it! You reached your goal.');
    expect(say(26, 24, july), 'You did it, with 2 to spare!');
  });

  group('page', () {
    late DatabaseHelper library;

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    Future<void> show(WidgetTester tester, List<Book> books, DateTime Function() now) async {
      tester.view.physicalSize = const Size(1100, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late Directory folder;
      await tester.runAsync(() async {
        folder = await Directory.systemTemp.createTemp('pooks_goal');
        library = DatabaseHelper.inFolder(folder.path);
        await library.database;
        for (final book in books) {
          await library.insertBook(book);
        }
      });
      addTearDown(() => tester.runAsync(() async {
        await (await library.database).close();
        await folder.delete(recursive: true);
      }));
      await tester.pumpWidget(
        MaterialApp(theme: buildTheme(), home: GoalsScreen(library: library, now: now)),
      );
      await settle(tester);
    }

    testWidgets('a goal is set, changed and removed, even with no books', (tester) async {
      await show(tester, [], () => DateTime(2026, 7, 2));
      await tester.tap(find.text('Set a goal'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '0');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.enterText(find.byType(TextField), '23');
      await tester.tap(find.byTooltip('One more'));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(find.text('0 of 24 books in 2026'), findsOneWidget);

      await tester.runAsync(() => library.insertBook(_read(DateTime(2026, 3, 1))));
      await tester.runAsync(() => library.insertBook(_read(null)));
      await settle(tester);
      expect(find.text('1 of 24 books in 2026'), findsOneWidget);
      expect(find.textContaining('has no finish date'), findsOneWidget);

      await tester.tap(find.text('Change goal'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '1');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(find.text('You did it! You reached your goal.'), findsOneWidget);

      await tester.tap(find.text('Change goal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove goal'));
      await settle(tester);
      expect(find.text('Set a goal'), findsOneWidget);
    });

    testWidgets('a new year starts over and remembers the last one', (tester) async {
      var now = DateTime(2026, 12, 31, 23, 59);
      await show(tester, [_read(DateTime(2026, 12, 31))], () => now);
      await tester.runAsync(() => library.setGoal(2026, 30));
      await settle(tester);
      expect(find.text('1 of 30 books in 2026'), findsOneWidget);

      // Coming back to an app that was left open overnight
      now = DateTime(2027);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(find.text('Your 2027 reading goal'), findsOneWidget);
      expect(find.text('2026: 1 of 30 books'), findsOneWidget);

      await tester.tap(find.text('Set a goal'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '30'), findsOneWidget);
    });
  });
}
