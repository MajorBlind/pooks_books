import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooks_rev/database/database_helper.dart';
import 'package:pooks_rev/models/book.dart';
import 'package:pooks_rev/models/duplicate_pair.dart';
import 'package:pooks_rev/models/library_view.dart';
import 'package:pooks_rev/models/series.dart';
import 'package:pooks_rev/screens/add_book_screen.dart';
import 'package:pooks_rev/screens/book_list_screen.dart';
import 'package:pooks_rev/screens/book_screen.dart';
import 'package:pooks_rev/theme.dart';
import 'package:pooks_rev/widgets/book_cover.dart';
import 'package:pooks_rev/widgets/book_shelf.dart';
import 'package:shared_preferences/shared_preferences.dart';

var _nextId = 1;

Book _book(
  String title, [
  String? series,
  double? number,
  ReadingStatus status = ReadingStatus.read,
]) => Book(
  id: _nextId++,
  title: title,
  author: 'Someone',
  series: series,
  seriesNumber: number,
  status: status,
);

List<String> _titles(Iterable<Book> books) => [for (final b in books) b.title];

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<DatabaseHelper> _library(WidgetTester tester, List<Book> books) async {
  tester.view.physicalSize = const Size(1200, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late Directory folder;
  late DatabaseHelper library;
  await tester.runAsync(() async {
    folder = await Directory.systemTemp.createTemp('pooks_series');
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
  return library;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a number is saved with the series and read back', () {
    for (final (series, number, saved) in [
      ('ACOTAR', 2.0, 'ACOTAR #2'),
      ('ACOTAR', 3.5, 'ACOTAR #3.5'),
      ('ACOTAR', 0.0, 'ACOTAR #0'),
      ('ACOTAR', null, 'ACOTAR'),
      (null, null, null),
    ]) {
      final map = _book('A', series, number).toMap();
      expect(map['series'], saved);
      final back = Book.fromMap(map);
      expect((back.series, back.seriesNumber), (series, number));
      expect(back.toMap(), map);
    }
    // Nothing to attach the number to
    expect(_book('A', '  ', 2).toMap()['series'], '  ');
  });

  test('numbers typed into the series name are understood', () {
    expect(readSeries('Dune #2'), ('Dune', 2));
    expect(readSeries('Dune, #2'), ('Dune', 2));
    expect(readSeries(' Dune  # 1.5 '), ('Dune', 1.5));
    expect(readSeries('Dune'), ('Dune', null));
    expect(readSeries('#2'), ('#2', null));
    expect(readSeries('Catch 22'), ('Catch 22', null));
    expect(readSeries('  '), (null, null));
  });

  test('a series stands together in order where its first book was', () {
    final books = [
      _book('Emma'),
      _book('Ruin', 'acotar ', 3),
      _book('Dracula'),
      _book('Extra', 'ACOTAR'),
      _book('Thorns', 'ACOTAR', 1),
      _book('Dune', 'Dune', 1),
      _book('Frost', 'ACOTAR', 3.5),
    ];
    expect(_titles(keepSeriesTogether(books)), [
      'Emma', 'Thorns', 'Ruin', 'Frost', 'Extra', 'Dracula', 'Dune',
    ]);
    // One book alone gets no label
    expect(sharedSeries(books), {'acotar'});
  });

  test('packing loses nothing and keeps a short series on one shelf', () {
    for (var before = 0; before < 25; before++) {
      final books = [
        for (var i = 0; i < before; i++) _book('Book $i'),
        for (var i = 0; i < 4; i++) _book('Part $i', 'Saga', i + 1),
        for (var i = 0; i < 30; i++) _book('Long $i', 'Long', i + 1),
        _book('Last'),
      ];
      final together = sharedSeries(books);
      final shelves = packShelves(books, 900, together: together);
      expect(shelves.expand((s) => s), books);
      expect(shelves.where((s) => s.any((b) => b.series == 'Saga')), hasLength(1));
      for (final shelf in shelves) {
        var used = 0.0;
        for (final (i, book) in shelf.indexed) {
          if (i > 0 && shelf[i - 1].seriesKey != book.seriesKey) used += 14;
          used += BookLook.of(book).thickness + 3;
        }
        final widest = shelf
            .map((b) => BookLook.of(b).coverWidth + 24)
            .reduce((a, b) => a > b ? a : b);
        expect(used + widest, lessThanOrEqualTo(860));
      }
    }
    final narrow = [for (var i = 0; i < 5; i++) _book('$i', 'Saga', i + 1)];
    expect(packShelves(narrow, 10, together: {'saga'}), hasLength(5));
  });

  test('duplicates compare and combine numbers', () {
    DuplicatePair pair(Book here, Book online) =>
        DuplicatePair(here: here, online: online, hereEdited: 1, onlineEdited: 1);
    final gap = pair(_book('A', 'Dune'), _book('A', 'Dune', 2));
    expect(gap.differences, isEmpty);
    expect(gap.combine(keepHere: true).seriesNumber, 2);

    final differ = pair(_book('A', 'Dune', 1), _book('A', 'Dune', 2));
    expect(differ.differences.single, (label: 'Book #', here: '1', online: '2'));
    expect(differ.combine(keepHere: true).seriesNumber, 1);

    // Another series' number isn't borrowed
    final other = pair(_book('A', 'Dune'), _book('A', 'Foundation', 2));
    expect(other.combine(keepHere: true).seriesNumber, isNull);
  });

  test('filtering by series ignores the number', () {
    const filter = BookFilter(series: 'Dune');
    expect(filter.matches(Book.fromMap(_book('A', 'Dune', 2).toMap())), isTrue);
  });

  testWidgets('pointing works across a labelled series', (tester) async {
    final books = [
      _book('Emma'), _book('One', 'Saga', 1), _book('Two', 'Saga', 2), _book('Last'),
    ];
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: BookShelf(books: books, together: const {'saga'}, onOpen: (_) async {}),
      ),
    ));
    double middle(Finder f) => tester.getCenter(f).dx;
    expect(find.text('Saga'), findsOneWidget);
    expect(middle(find.text('Saga')),
        closeTo((middle(find.text('One')) + middle(find.text('Two'))) / 2, 5));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    for (var x = 22.0; x < 400; x += 7) {
      List<int?> turned() => [
        for (final c in tester.widgetList<BookCover>(find.byType(BookCover))) c.book.id,
      ];
      await mouse.moveTo(Offset(x, 200));
      await tester.pumpAndSettle();
      final before = turned();
      await mouse.moveTo(Offset(x + 0.1, 200));
      await tester.pumpAndSettle();
      expect(turned(), before, reason: 'at $x');
      expect(before.length, lessThanOrEqualTo(1));
    }
    await mouse.moveTo(tester.getCenter(find.text('Last')));
    await tester.pumpAndSettle();
    expect(tester.widget<BookCover>(find.byType(BookCover)).book.title, 'Last');
  });

  testWidgets('each book stays on its own shelf, and the switch is remembered', (tester) async {
    final library = await _library(tester, [
      _book('Two', 'Saga', 2),
      _book('Emma'),
      _book('One', 'Saga', 1),
      _book('Three', 'Saga', 3, ReadingStatus.reading),
      _book('Four', 'Saga', 4, ReadingStatus.wantToRead),
    ]);
    Future<void> open(int key) async {
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: BookListScreen(key: ValueKey(key), library: library),
      ));
      await _settle(tester);
    }

    double left(String title) => tester.getCenter(find.text(title)).dx;
    await open(1);
    for (final title in ['One', 'Two', 'Four', 'Emma']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Saga'), findsOneWidget);
    expect(find.text('#4'), findsOneWidget);
    expect([left('One'), left('Two'), left('Emma')], [left('One'), left('Two'), left('Emma')]..sort());

    await tester.tap(find.byTooltip('Sort by date added'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep series together'));
    await _settle(tester);
    expect(find.text('Saga'), findsNothing);
    expect(left('Emma'), lessThan(left('One')));

    await open(2);
    expect(find.text('Saga'), findsNothing);
  });

  testWidgets('the form suggests series and saves a number', (tester) async {
    final library = await _library(tester, [_book('Thorns', 'ACOTAR', 1)]);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Builder(builder: (context) => TextButton(
        onPressed: () => Navigator.push(context, bookFormRoute(library: library)),
        child: const Text('Open'),
      )),
    ));
    await tester.tap(find.text('Open'));
    await _settle(tester);
    final number = find.widgetWithText(TextField, 'Book #');
    expect(tester.widget<TextField>(number).enabled, isFalse);

    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Mist');
    await tester.enterText(find.widgetWithText(TextField, 'Author'), 'Someone');
    await tester.tap(find.widgetWithText(TextField, 'Series'));
    await _settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Series'), 'aco');
    await tester.pumpAndSettle();
    await tester.tap(find.text('ACOTAR'));
    await tester.pumpAndSettle();
    await tester.enterText(number, '2');
    await tester.enterText(number, '2x');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('#2'), findsOneWidget); // On the preview's spine
    await tester.tap(find.text('Save Book'));
    await _settle(tester);

    final saved = (await tester.runAsync(library.getAllBooks))!.last;
    expect((saved.title, saved.series, saved.seriesNumber), ('Mist', 'ACOTAR', 2));
  });

  testWidgets('opening a numbered book to edit changes nothing', (tester) async {
    final library = await _library(tester, [_book('Frost', 'ACOTAR', 3.5)]);
    final book = (await tester.runAsync(library.getAllBooks))!.single;
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: const Text('Home')));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(bookFormRoute(book: book, library: library));
    await _settle(tester);
    expect(find.text('3.5'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    expect(find.text('Discard changes?'), findsNothing);
    expect(find.byType(AddBookScreen), findsNothing);
  });

  testWidgets("a book's page lists its series and opens the others", (tester) async {
    final library = await _library(tester, [
      _book('Two', 'Saga', 2),
      _book('One', 'Saga', 1),
      _book('Three', 'Saga', 3, ReadingStatus.wantToRead),
      _book('Emma'),
    ]);
    final books = (await tester.runAsync(library.getAllBooks))!;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: BookScreen(book: books.first, library: library),
    ));
    await _settle(tester);
    expect(find.text('Saga, book 2'), findsOneWidget);
    expect(find.text('Emma'), findsNothing);
    double top(String text) => tester.getCenter(find.text(text)).dy;
    expect(top('#1'), lessThan(top('#2')));
    expect(top('#2'), lessThan(top('#3')));

    await tester.tap(find.text('#3'));
    await _settle(tester);
    expect(find.text('Saga, book 3'), findsOneWidget);
    await tester.tap(find.text('Back'));
    await _settle(tester);
    expect(find.text('Saga, book 2'), findsOneWidget);
  });
}
