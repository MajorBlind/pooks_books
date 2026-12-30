import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pooks_rev/models/book.dart';
import 'package:pooks_rev/screens/add_book_screen.dart';
import 'package:pooks_rev/theme.dart';
import 'package:pooks_rev/widgets/book_cover.dart';
import 'package:pooks_rev/widgets/exit_guard.dart';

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
    .where((icon) => icon.color == AppPalette.rose.colors.accent)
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

  for (final width in [420.0, 800.0]) {
    testWidgets('Save and the cover preview work at $width wide', (tester) async {
      tester.view.physicalSize = Size(width, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: buildTheme(), home: const AddBookScreen()),
      );

      BookCover preview() => tester.widget(find.byType(BookCover));
      final before = preview().look;
      await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Emma');
      await tester.pump();
      expect(preview().book.title, 'Emma');
      expect(preview().look, same(before));
      await tester.pump(const Duration(milliseconds: 600));
      expect(preview().look, isNot(same(before)));

      await tester.scrollUntilVisible(
        find.text('Characters I loved'),
        300,
        scrollable: find.byType(Scrollable).at(width < 720 ? 0 : 1),
      );
      expect(find.text('Save Book').hitTestable(), findsOneWidget);
      if (width >= 720) {
        expect(find.byType(BookCover).hitTestable(), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Enter adds a feeling once', (tester) async {
    _useTallWindow(tester);
    await tester.pumpWidget(const MaterialApp(home: AddBookScreen()));
    final field = find.widgetWithText(TextField, 'Add your own feeling...');
    for (var i = 0; i < 2; i++) {
      await tester.enterText(field, 'Cozy');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
    }
    expect(find.widgetWithText(FilterChip, 'Cozy'), findsOneWidget);
  });

  group('leaving the form', () {
    Future<void> open(WidgetTester tester) async {
      _useTallWindow(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => AddBookScreen(bookToEdit: _book),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    testWidgets('does not ask when nothing changed', (tester) async {
      await open(tester);
      // Changed and changed back
      final title = find.widgetWithText(TextField, 'Title');
      await tester.enterText(title, 'Emma');
      await tester.enterText(title, 'Dune');
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.byType(AddBookScreen), findsNothing);
    });

    testWidgets('asks first when something was typed', (tester) async {
      await open(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'I think the book...'), 'Sandy');
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Sandy'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.byType(AddBookScreen), findsNothing);
    });

    testWidgets('asks first when a rating was tapped', (tester) async {
      await open(tester);
      await tester.tap(find.byIcon(Icons.favorite).at(4));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
    });
  });

  testWidgets('a date can be cleared', (tester) async {
    _useTallWindow(tester);
    final book = Book(
      id: 1,
      title: 'Dune',
      author: 'Frank Herbert',
      startDate: DateTime(2025, 1, 2),
      finishDate: DateTime(2025, 2, 3),
    );
    await tester.pumpWidget(MaterialApp(home: AddBookScreen(bookToEdit: book)));
    await tester.tap(find.byTooltip('Clear finished date'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
    expect(find.text('Not set'), findsOneWidget);
    expect(find.text('January 2, 2025'), findsOneWidget);
    expect(find.byTooltip('Clear finished date'), findsNothing);
  });

  testWidgets('quitting asks only when something is unsaved', (tester) async {
    _useTallWindow(tester);
    Future<AppExitResponse> quit() => tester.binding.handleRequestAppExit();
    await tester.pumpWidget(
      MaterialApp(home: ExitGuard(child: AddBookScreen(bookToEdit: _book))),
    );
    expect(await quit(), AppExitResponse.exit);

    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Emma');
    var answer = quit();
    await tester.pumpAndSettle();
    expect(find.textContaining('"Emma"'), findsOneWidget);
    // Asking to quit again doesn't stack a second question
    expect(await quit(), AppExitResponse.cancel);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(await answer, AppExitResponse.cancel);
    expect(find.text('Emma'), findsWidgets);

    answer = quit();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quit'));
    await tester.pumpAndSettle();
    expect(await answer, AppExitResponse.exit);

    // A closed form is forgotten
    await tester.pumpWidget(const MaterialApp(home: ExitGuard(child: SizedBox())));
    expect(await quit(), AppExitResponse.exit);
  });
}
