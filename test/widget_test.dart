import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pooks_rev/models/book.dart';
import 'package:pooks_rev/screens/add_book_screen.dart';
import 'package:pooks_rev/theme.dart';

final _book = Book(
  id: 1,
  title: 'Dune',
  author: 'Frank Herbert',
  rating: 3,
  coverPath: 'https://example.com/cover.jpg',
);

Finder get _cover => find.byWidgetPredicate(
  (w) =>
      w is Image &&
      w.image is NetworkImage &&
      (w.image as NetworkImage).url == _book.coverPath,
);

int _filledHearts(WidgetTester tester) => tester
    .widgetList<Icon>(find.byIcon(Icons.favorite))
    .where((icon) => icon.color == AppColors.rose)
    .length;

// Tall window so the whole form is visible without scrolling
void _useTallWindow(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('blank title and author are not saved', (tester) async {
    _useTallWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: AddBookScreen()));
    await tester.enterText(find.widgetWithText(TextField, 'Title'), '   ');

    await tester.tap(find.text('Save Book'));
    await tester.pump();

    expect(find.text('Please add a title and an author'), findsOneWidget);
    expect(find.byType(AddBookScreen), findsOneWidget);
  });

  testWidgets('tapping the current rating clears it', (tester) async {
    _useTallWindow(tester);
    await tester.pumpWidget(MaterialApp(home: AddBookScreen(bookToEdit: _book)));
    expect(_filledHearts(tester), 3);

    final hearts = find.byIcon(Icons.favorite);
    await tester.tap(hearts.at(2));
    await tester.pump();
    expect(_filledHearts(tester), 0);

    await tester.tap(hearts.at(3));
    await tester.pump();
    expect(_filledHearts(tester), 4);
  });

  testWidgets('a cover search with no result keeps the cover', (tester) async {
    _useTallWindow(tester);
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(home: AddBookScreen(bookToEdit: _book)),
      );
      await tester.tap(find.text('Find Cover'));
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('No cover found'), findsOneWidget);
      expect(_cover, findsOneWidget);
    }, () => MockClient((_) async => http.Response('{"docs": []}', 200)));
  });

  testWidgets('leaving during a cover search does not throw', (tester) async {
    _useTallWindow(tester);
    final response = Completer<http.Response>();
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(home: AddBookScreen(bookToEdit: _book)),
      );
      await tester.tap(find.text('Find Cover'));
      await tester.pump();
      expect(find.text('Searching...'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      response.complete(http.Response('{"docs": []}', 200));
      await tester.pump();

      expect(tester.takeException(), isNull);
    }, () => MockClient((_) => response.future));
  });
}
