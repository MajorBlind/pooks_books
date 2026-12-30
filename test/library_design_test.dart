import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooks_rev/database/database_helper.dart';
import 'package:pooks_rev/dates.dart';
import 'package:pooks_rev/models/book.dart';
import 'package:pooks_rev/screens/book_list_screen.dart';
import 'package:pooks_rev/screens/book_screen.dart';
import 'package:pooks_rev/screens/goals_screen.dart';
import 'package:pooks_rev/theme.dart';
import 'package:pooks_rev/widgets/book_cover.dart';
import 'package:pooks_rev/widgets/book_shelf.dart';
import 'package:pooks_rev/widgets/empty_shelf.dart';

final _shelf = [
  for (final (i, title) in ['Emma', 'Dune', 'Persuasion', 'Jane Eyre'].indexed)
    Book(id: i + 1, title: title, author: 'Someone', status: ReadingStatus.read),
];

Finder _coverOf(String title) =>
    find.byWidgetPredicate((w) => w is BookCover && w.book.title == title);

Future<TestGesture> _mouse(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  return mouse;
}

// Lets real database work finish, then draws the result
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  group('shelf', () {
    late List<String> opened;

    Future<void> show(WidgetTester tester) {
      opened = [];
      return tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BookShelf(
              books: _shelf,
              onOpen: (book) async => opened.add(book.title),
            ),
          ),
        ),
      );
    }

    testWidgets('pointing at a book turns it to its cover and back', (tester) async {
      await show(tester);
      expect(find.byType(BookCover), findsNothing);

      final mouse = await _mouse(tester);
      await mouse.moveTo(tester.getCenter(find.text('Dune')));
      await tester.pumpAndSettle();
      expect(find.byType(BookCover), findsOneWidget);
      expect(_coverOf('Dune'), findsOneWidget);

      await mouse.moveTo(const Offset(400, 500));
      await tester.pumpAndSettle();
      expect(find.byType(BookCover), findsNothing);
    });

    testWidgets('a still pointer never flickers between books', (tester) async {
      await show(tester);
      final mouse = await _mouse(tester);
      // Every spot along the shelf settles on one book and stays there
      for (var x = 22.0; x < 340; x += 7) {
        await mouse.moveTo(Offset(x, 200));
        await tester.pumpAndSettle();
        final before = tester.widgetList<BookCover>(find.byType(BookCover)).map((c) => c.book.id);
        await mouse.moveTo(Offset(x + 0.1, 200));
        await tester.pumpAndSettle();
        final after = tester.widgetList<BookCover>(find.byType(BookCover)).map((c) => c.book.id);
        expect(after, before, reason: 'at $x');
        expect(after.length, lessThanOrEqualTo(1));
      }
    });

    testWidgets('clicking the turned cover opens that book', (tester) async {
      await show(tester);
      final mouse = await _mouse(tester);
      await mouse.moveTo(tester.getCenter(find.text('Dune')));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(_coverOf('Dune')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(opened, ['Dune']);
    });

    testWidgets('a tap without a mouse turns the book, then opens it', (tester) async {
      await show(tester);
      await tester.tap(find.text('Emma'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(opened, isEmpty);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(opened, ['Emma']);
    });
  });

  test('shelves keep every book in order and leave room to turn one', () {
    final books = [
      for (var i = 0; i < 80; i++) Book(id: i, title: 'Book $i', author: 'A'),
    ];
    final shelves = packShelves(books, 900);
    expect(shelves.expand((s) => s), books);
    for (final shelf in shelves) {
      final looks = shelf.map(BookLook.of);
      final spines = looks.fold(0.0, (sum, l) => sum + l.thickness + 3);
      final widest = looks.map((l) => l.coverWidth).reduce((a, b) => a > b ? a : b);
      expect(spines + widest, lessThanOrEqualTo(860));
    }
    // Even a very narrow window shows one book per shelf
    expect(packShelves(books, 10).length, 80);
  });

  test('dates leave out the current year only', () {
    final now = DateTime(2026, 12, 28);
    expect(friendlyDate(DateTime(2026, 12, 16), now: now), 'December 16');
    expect(friendlyDate(DateTime(2025, 1, 2), now: now), 'January 2, 2025');
  });

  group('pages', () {
    late Directory folder;
    late DatabaseHelper library;

    Future<void> show(WidgetTester tester, Widget Function() page, List<Book> books) async {
      tester.view.physicalSize = const Size(1100, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        folder = await Directory.systemTemp.createTemp('pooks_design');
        library = DatabaseHelper.inFolder(folder.path);
        // Opening it later, outside real time, would never finish
        await library.database;
        for (final book in books) {
          await library.insertBook(book);
        }
      });
      addTearDown(() => tester.runAsync(() async {
        await (await library.database).close();
        await folder.delete(recursive: true);
      }));
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: page()));
      await _settle(tester);
    }

    Book book(String title, ReadingStatus status, {double? rating, String? notes}) =>
        Book(title: title, author: 'Jane Austen', status: status, rating: rating, notes: notes);

    testWidgets('an empty library shows a shelf on both pages', (tester) async {
      await show(tester, () => BookListScreen(library: library), []);
      expect(find.byType(EmptyShelf), findsOneWidget);
      expect(find.text('Add a book'), findsOneWidget);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(AppPalette.rose, Brightness.dark),
          home: GoalsScreen(library: library),
        ),
      );
      await _settle(tester);
      expect(find.byType(EmptyShelf), findsOneWidget);
      expect(find.text('Add some books to see your progress!'), findsOneWidget);
    });

    testWidgets('search narrows the shelves', (tester) async {
      await show(tester, () => BookListScreen(library: library), [
        book('Emma', ReadingStatus.wantToRead),
        book('Persuasion', ReadingStatus.wantToRead),
      ]);
      expect(find.text('Emma'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'PERS');
      await tester.pumpAndSettle();
      expect(find.text('Emma'), findsNothing);
      expect(find.text('Persuasion'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No books match your search.'), findsOneWidget);
    });

    testWidgets('a book opens its journal, and closes if it is deleted', (tester) async {
      await show(tester, () => BookListScreen(library: library), [
        book('Emma', ReadingStatus.reading, notes: 'Badly done!'),
      ]);
      await tester.tap(find.text('Open journal'));
      await _settle(tester);
      expect(find.byType(BookScreen), findsOneWidget);
      expect(find.text('Badly done!'), findsOneWidget);

      await tester.runAsync(() => library.deleteBook(1));
      await _settle(tester);
      expect(find.byType(BookScreen), findsNothing);
      expect(find.textContaining('shelves are empty'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('editing updates the journal, and deleting returns to the library', (tester) async {
      await show(tester, () => BookListScreen(library: library), [
        book('Emma', ReadingStatus.reading),
      ]);
      tester.view.physicalSize = const Size(1100, 3000);
      await tester.tap(find.text('Open journal'));
      await _settle(tester);
      await tester.tap(find.text('Edit'));
      await _settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Emma, again');
      await tester.tap(find.text('Save Book'));
      await _settle(tester);
      expect(find.byType(BookScreen), findsOneWidget);
      expect(find.text('Emma, again'), findsWidgets);

      await tester.tap(find.text('Edit'));
      await _settle(tester);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await _settle(tester);
      expect(find.byType(BookScreen), findsNothing);
      expect(find.byType(BookListScreen), findsOneWidget);
      expect(find.textContaining('shelves are empty'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a deleted book can be brought back whole', (tester) async {
      await show(tester, () => BookListScreen(library: library), [
        book('Emma', ReadingStatus.reading, rating: 4, notes: 'Badly done!'),
      ]);
      tester.view.physicalSize = const Size(1100, 3000);
      await tester.tap(find.text('Open journal'));
      await _settle(tester);
      await tester.tap(find.text('Edit'));
      await _settle(tester);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await _settle(tester);
      expect(find.textContaining('shelves are empty'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await _settle(tester);
      expect(find.text('Open journal'), findsOneWidget);
      final books = await tester.runAsync(library.getAllBooks);
      expect(books!.single.toMap(), {
        ...book('Emma', ReadingStatus.reading, rating: 4, notes: 'Badly done!').toMap(),
        'id': 1,
      });
    });

    testWidgets('the offer to undo goes away by itself', (tester) async {
      await show(tester, () => BookListScreen(library: library), [
        book('Emma', ReadingStatus.reading),
      ]);
      tester.view.physicalSize = const Size(1100, 3000);
      await tester.tap(find.text('Open journal'));
      await _settle(tester);
      await tester.tap(find.text('Edit'));
      await _settle(tester);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await _settle(tester);
      expect(find.text('Undo'), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('a book is started and finished from its journal', (tester) async {
      final started = DateTime(2025, 3, 4);
      final saved = Book(
        id: 1,
        title: 'Emma',
        author: 'Jane Austen',
        notes: 'Hm',
        finishDate: started,
      );
      await show(tester, () => BookScreen(book: saved, library: library), [saved]);
      Future<Book> stored() async =>
          (await tester.runAsync(library.getAllBooks))!.single;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      await tester.tap(find.text('Start reading'));
      // Until the button changes, without letting the clock run on
      for (var i = 0; i < 50 && find.text('Start reading').evaluate().isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      // The second half of a double click does nothing
      await tester.tap(find.text('Finished').first);
      await _settle(tester);
      var emma = await stored();
      expect(emma.status, ReadingStatus.reading);
      expect(emma.startDate, today);
      expect(emma.notes, 'Hm');

      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Finished').first);
      await _settle(tester);
      await tester.pump(const Duration(seconds: 1));
      emma = await stored();
      expect(emma.status, ReadingStatus.read);
      // A date that was already there is kept
      expect(emma.finishDate, started);
      expect(find.byType(ElevatedButton), findsNothing);
    });

    testWidgets('progress shows five-heart favorites and updates after an edit', (tester) async {
      await show(tester, () => GoalsScreen(library: library), [
        book('Emma', ReadingStatus.read, rating: 5),
        book('Persuasion', ReadingStatus.read, rating: 4),
      ]);
      expect(_coverOf('Emma'), findsOneWidget);
      expect(_coverOf('Persuasion'), findsNothing);
      expect(find.text('100%'), findsOneWidget);

      await tester.runAsync(() => library.insertBook(book('Dune', ReadingStatus.wantToRead)));
      await _settle(tester);
      expect(find.text('67%'), findsOneWidget);

      await tester.tap(_coverOf('Emma'));
      await _settle(tester);
      expect(find.byType(BookScreen), findsOneWidget);
    });
  });
}
