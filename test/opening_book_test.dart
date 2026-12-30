import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pooks_rev/database/database_helper.dart';
import 'package:pooks_rev/models/book.dart';
import 'package:pooks_rev/screens/book_list_screen.dart';
import 'package:pooks_rev/screens/book_screen.dart';
import 'package:pooks_rev/theme.dart';
import 'package:pooks_rev/widgets/book_cover.dart';

const _tick = Duration(milliseconds: 50);

void main() {
  late DatabaseHelper library;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1100, 800),
    bool still = false,
    String notes = 'Badly done!',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late Directory folder;
    await tester.runAsync(() async {
      folder = await Directory.systemTemp.createTemp('pooks_opening');
      library = DatabaseHelper.inFolder(folder.path);
      await library.database;
      await library.insertBook(Book(
        title: 'Emma',
        author: 'Jane Austen',
        status: ReadingStatus.reading,
        notes: notes,
      ));
    });
    addTearDown(() => tester.runAsync(() async {
      await (await library.database).close();
      await folder.delete(recursive: true);
    }));
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: child!,
      ),
      home: BookListScreen(library: library),
    ));
    await settle(tester);
  }

  // How visible something on the book's page is
  double seen(WidgetTester tester, String text) => tester
      .widgetList<FadeTransition>(find.ancestor(
        of: find.descendant(of: find.byType(BookScreen), matching: find.text(text)),
        matching: find.byType(FadeTransition),
      ))
      .fold(1, (seen, fade) => seen * fade.opacity.value);

  for (final (name, size) in const [
    ('wide', Size(1100, 800)),
    ('narrow', Size(620, 800)),
  ]) {
    testWidgets('the left page appears before the right one, $name', (tester) async {
      await show(tester, size: size);
      await tester.tap(find.text('Open journal'));
      await tester.pump();
      var leftFirst = false;
      for (var i = 0; i < 40; i++) {
        await tester.pump(_tick);
        final left = seen(tester, 'Status');
        final right = seen(tester, 'Badly done!');
        expect(right, lessThanOrEqualTo(left));
        if (left > 0.8 && right == 0) leftFirst = true;
      }
      expect(leftFirst, isTrue);
      await settle(tester);
      expect(seen(tester, 'Badly done!'), 1);

      await tester.tap(find.text('Back'));
      await settle(tester);
      expect(find.byType(BookScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a click while the book opens goes straight to the review', (tester) async {
    await show(tester);
    await tester.tap(find.text('Open journal'));
    await tester.pump();
    // The second half of a double click changes nothing
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tapAt(const Offset(550, 400));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(seen(tester, 'Badly done!'), 0);

    await tester.tapAt(const Offset(550, 400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(seen(tester, 'Badly done!'), 1);
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('going back halfway returns to the shelf', (tester) async {
    for (final wait in [100, 500, 900, 1300]) {
      if (wait == 100) await show(tester);
      await tester.tap(find.text('Open journal'));
      await tester.pump();
      await tester.pump(Duration(milliseconds: wait));
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await settle(tester);
      expect(find.byType(BookScreen), findsNothing, reason: '$wait');
      expect(find.byType(BookCover), findsOneWidget, reason: '$wait');
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the cover ends where it started', (tester) async {
    await show(tester, notes: List.filled(400, 'A long review.').join(' '));
    final start = tester.getRect(find.byType(BookCover));
    await tester.tap(find.text('Open journal'));
    await settle(tester);
    await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -900));
    await settle(tester);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1090));
    final flying = find.byType(BookCover).evaluate().map(
      (e) => tester.getRect(find.byElementPredicate((other) => other == e)),
    );
    expect(flying.any((r) => (r.center - start.center).distance < 6), isTrue,
        reason: '$start, $flying');
    await settle(tester);
    expect(tester.getRect(find.byType(BookCover)), start);
  });

  testWidgets('with animations off the page simply fades in', (tester) async {
    await show(tester, still: true);
    await tester.tap(find.text('Open journal'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 210));
    expect(seen(tester, 'Badly done!'), 1);
    await settle(tester);
    await tester.tap(find.text('Back'));
    await settle(tester);
    expect(find.byType(BookScreen), findsNothing);
  });
}
