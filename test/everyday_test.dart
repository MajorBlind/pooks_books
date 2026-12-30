import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pooks_rev/database/database_helper.dart';
import 'package:pooks_rev/models/book.dart';
import 'package:pooks_rev/models/library_view.dart';
import 'package:pooks_rev/screens/add_book_screen.dart';
import 'package:pooks_rev/screens/book_list_screen.dart';
import 'package:pooks_rev/screens/book_screen.dart';
import 'package:pooks_rev/screens/home_screen.dart';
import 'package:pooks_rev/services/book_cover_service.dart';
import 'package:pooks_rev/theme.dart';
import 'package:pooks_rev/widgets/book_cover.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _books = [
  Book(title: 'Emma', author: 'Jane Austen', rating: 3, status: ReadingStatus.read, finishDate: DateTime(2026, 3)),
  Book(title: 'dune', author: 'Frank Herbert', series: 'Dune', status: ReadingStatus.read, feelings: ['Tense']),
  Book(title: 'Persuasion', author: 'jane austen ', rating: 5, status: ReadingStatus.read, finishDate: DateTime(2026, 5), feelings: ['tense', 'Hopeful']),
];

final _mac = TargetPlatformVariant.only(TargetPlatform.macOS);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key, {bool command = true}) async {
  if (command) await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
  await tester.sendKeyEvent(key);
  if (command) await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  await _settle(tester);
}

void _window(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<DatabaseHelper> _library(WidgetTester tester, List<Book> books) async {
  late Directory folder;
  late DatabaseHelper library;
  await tester.runAsync(() async {
    folder = await Directory.systemTemp.createTemp('pooks_everyday');
    library = DatabaseHelper.inFolder(folder.path);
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

  test('sorting puts gaps last and keeps ties in order', () {
    List<String> by(BookSort sort) => [for (final b in sort.apply(_books)) b.title];
    expect(by(BookSort.added), ['Emma', 'dune', 'Persuasion']);
    expect(by(BookSort.title), ['dune', 'Emma', 'Persuasion']);
    expect(by(BookSort.rating), ['Persuasion', 'Emma', 'dune']);
    expect(by(BookSort.finished), ['Persuasion', 'Emma', 'dune']);
    expect(BookSort.author.apply(_books).first.title, 'dune');
  });

  test('filters combine, and ignore capitals and stray spaces', () {
    List<String> by(BookFilter filter) =>
        [for (final b in _books.where(filter.matches)) b.title];
    expect(by(const BookFilter()), hasLength(3));
    expect(by(const BookFilter(author: 'Jane Austen')), ['Emma', 'Persuasion']);
    expect(by(const BookFilter(author: 'Jane Austen', feeling: 'Tense')), ['Persuasion']);
    expect(by(const BookFilter(series: 'Dune')), ['dune']);
    expect(by(const BookFilter(minRating: 4)), ['Persuasion']);
    expect(BookFilter.choices(_books.map((b) => b.author)), ['Frank Herbert', 'Jane Austen']);
  });

  testWidgets('sorting is remembered, and filters show as chips', (tester) async {
    _window(tester, const Size(1100, 1000));
    final library = await _library(tester, _books);
    Future<void> open(Key key) async {
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(), home: BookListScreen(key: key, library: library)));
      await _settle(tester);
    }

    double left(String title) => tester.getCenter(find.text(title)).dx;
    await open(const ValueKey(1));
    expect(left('Emma'), lessThan(left('Persuasion')));
    await tester.tap(find.byTooltip('Sort by date added'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rating'));
    await _settle(tester);
    expect(left('Persuasion'), lessThan(left('Emma')));

    await tester.tap(find.byTooltip('Filter books'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Any author'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jane Austen').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('dune'), findsNothing);
    await tester.tap(find.byTooltip('Remove filter'));
    await tester.pumpAndSettle();
    expect(find.text('dune'), findsOneWidget);

    await open(const ValueKey(2));
    expect(find.byTooltip('Sort by rating'), findsOneWidget);
    expect(left('Persuasion'), lessThan(left('Emma')));
  });

  testWidgets('Cmd+S saves, and Esc goes back but asks first', (tester) async {
    _window(tester, const Size(1100, 1000));
    final library = await _library(tester, [_books.first]);
    final book = (await tester.runAsync(library.getAllBooks))!.single;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(), home: BookListScreen(library: library)));
    await _settle(tester);
    final context = tester.element(find.byType(BookListScreen));
    openBook(context, book, library);
    await _settle(tester);
    await tester.tap(find.text('Edit'));
    await _settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Emma II');
    await tester.pump();
    await _press(tester, LogicalKeyboardKey.escape, command: false);
    expect(find.text('Discard changes?'), findsOneWidget);
    // Saving waits until the question is answered
    await _press(tester, LogicalKeyboardKey.keyS);
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();

    await _press(tester, LogicalKeyboardKey.keyS);
    expect(find.byType(AddBookScreen), findsNothing);
    expect((await tester.runAsync(library.getAllBooks))!.single.title, 'Emma II');

    // One page at a time
    expect(find.byType(BookScreen), findsOneWidget);
    await _press(tester, LogicalKeyboardKey.escape, command: false);
    expect(find.byType(BookScreen), findsNothing);
  }, variant: _mac);

  testWidgets('Cmd+N opens one form, and leaves an open box alone', (tester) async {
    _window(tester, const Size(1200, 900));
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: const HomeScreen()));
    await tester.pump();
    await tester.tap(find.text('Colors'));
    await tester.pump(const Duration(seconds: 1));
    Future<void> commandN() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await commandN();
    expect(find.byType(AddBookScreen), findsNothing);
    await tester.tap(find.text('Done'));
    await tester.pump(const Duration(seconds: 1));
    await commandN();
    await commandN();
    expect(find.byType(AddBookScreen, skipOffstage: false), findsOneWidget);
  }, variant: _mac);

  testWidgets('asking to search scrolls up to the search box', (tester) async {
    _window(tester, const Size(700, 600));
    final search = ValueNotifier(0);
    final library = await _library(tester, [
      for (var i = 0; i < 60; i++) Book(title: 'Book $i', author: 'A'),
    ]);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(), home: BookListScreen(library: library, searchRequests: search)));
    await _settle(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -2500));
    await _settle(tester);
    expect(find.byType(TextField), findsNothing);
    search.value++;
    await _settle(tester);
    expect(tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus, isTrue);
  });

  testWidgets('a cover is chosen from several, and can be removed', (tester) async {
    _window(tester, const Size(1100, 1000));
    await http.runWithClient(() async {
      final book = Book(id: 1, title: 'Emma', author: 'Jane Austen');
      await tester.pumpWidget(
        MaterialApp(theme: buildTheme(), home: AddBookScreen(bookToEdit: book)));
      String? cover() => tester.widget<BookCover>(find.byType(BookCover)).book.coverPath;
      expect(find.text('Remove cover'), findsNothing);
      await tester.tap(find.text('Find Cover'));
      await tester.pumpAndSettle();
      expect(cover(), isNull);
      await tester.tap(find.bySemanticsLabel('Cover 2 of 2'));
      await tester.pumpAndSettle();
      expect(cover(), endsWith('/22-M.jpg'));

      await tester.tap(find.text('Find Cover'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(cover(), endsWith('/22-M.jpg'));

      await tester.tap(find.text('Remove cover'));
      await tester.pumpAndSettle();
      expect(cover(), isNull);
    }, _covers);
  });

  test('repeated and removed covers are left out', () async {
    final found = await http.runWithClient(
      () => BookCoverService.findCovers('Emma', 'Jane Austen'), _covers);
    expect(found.map((url) => url.split('/').last), ['11-M.jpg', '22-M.jpg']);
  });
}

http.Client _covers() => MockClient((_) async => http.Response(
  jsonEncode({
    'docs': [{'cover_i': 11}, <String, Object>{}, {'cover_i': 22}, {'cover_i': 11}, {'cover_i': -1}],
  }),
  200,
));
