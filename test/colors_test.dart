import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pooks_rev/models/book.dart';
import 'package:pooks_rev/models/cover_color.dart';
import 'package:pooks_rev/models/duplicate_pair.dart';
import 'package:pooks_rev/screens/add_book_screen.dart';
import 'package:pooks_rev/services/palette_setting.dart';
import 'package:pooks_rev/theme.dart';
import 'package:pooks_rev/widgets/app_logo.dart';
import 'package:pooks_rev/widgets/book_cover.dart';
import 'package:pooks_rev/widgets/book_shelf.dart';
import 'package:pooks_rev/widgets/color_swatches.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _url = 'https://example.com/cover.jpg';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

// Flutter's own finder doesn't know the Tooltip in material_ui when it's hidden
// from screen readers, as the color choices' are
Finder _tooltip(String name) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == name);

void main() {
  test('text is readable in every palette and on every cover', () {
    for (final palette in AppPalette.values) {
      for (final brightness in Brightness.values) {
        final c = palette.shade(brightness);
        for (final (text, background) in [
          (c.onAccent, c.accent),
          for (final back in [c.bright, c.soft, c.sage, c.page, c.card, c.side])
            (c.ink, back),
          for (final back in [c.page, c.card, c.side]) (c.muted, back),
          for (final back in [c.page, c.card]) (c.accent, back),
          for (final back in [c.page, c.card]) (c.danger, back),
        ]) {
          expect(
            _contrast(text, background),
            greaterThan(4.5),
            reason: '${palette.name} ${brightness.name}',
          );
        }
      }
    }
    for (final color in CoverColor.values) {
      expect(_contrast(color.text, color.background), greaterThan(4.5), reason: color.name);
    }
  });

  test('a cover color is saved with or without a cover picture', () {
    for (final url in [null, _url]) {
      for (final color in [null, ...CoverColor.values]) {
        final saved = Book(title: 'Emma', author: 'A', coverPath: url, coverColor: color).toMap();
        final book = Book.fromMap(saved);
        expect(book.coverPath, url);
        expect(book.coverColor, color);
        expect(book.toMap(), saved);
        // Without a chosen color, nothing about the saved book changes
        if (color == null) expect(saved['coverPath'], url);
      }
    }
    // Older versions load the saved address as it is, so it must stay the same page
    final uri = Uri.parse(
      Book(title: 'E', author: 'A', coverPath: _url, coverColor: CoverColor.navy)
          .toMap()['coverPath'] as String,
    );
    expect(uri.removeFragment().toString(), _url);
    // A color from a newer version falls back to automatic
    final newer = {...Book(title: 'E', author: 'A').toMap(), 'coverPath': '$_url#pooks-color=neon'};
    expect(Book.fromMap(newer).coverPath, _url);
    expect(Book.fromMap(newer).coverColor, isNull);
  });

  test('books keep the look they had before colors could be chosen', () {
    expect(CoverColor.automatic, CoverColor.values.take(9));
    final look = BookLook.of(Book(title: 'Emma', author: 'Jane Austen'));
    final chosen = BookLook.of(
      Book(title: 'Emma', author: 'Jane Austen', coverColor: CoverColor.teal));
    expect(chosen.background, CoverColor.teal.background);
    expect(
      (chosen.picture, chosen.thickness, chosen.height),
      (look.picture, look.thickness, look.height),
    );
  });

  test('combining two copies keeps a chosen color', () {
    final pair = DuplicatePair(
      here: Book(id: 1, title: 'E', author: 'A'),
      online: Book(id: 2, title: 'E', author: 'A', coverColor: CoverColor.plum),
      hereEdited: 1,
      onlineEdited: 1,
    );
    expect(pair.combine(keepHere: true).coverColor, CoverColor.plum);
  });

  testWidgets('choosing a cover color changes the preview and counts as an edit', (tester) async {
    tester.view.physicalSize = const Size(1100, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final book = Book(id: 1, title: 'Emma', author: 'Jane Austen');
    await tester.pumpWidget(
      MaterialApp(theme: buildTheme(), home: AddBookScreen(bookToEdit: book)));
    BookLook look() => tester.widget<BookCover>(find.byType(BookCover)).look!;
    bool canLeave() => tester.widget<PopScope>(find.byWidgetPredicate((w) => w is PopScope)).canPop;
    final before = look().background;

    await tester.tap(_tooltip('Navy'));
    await tester.pumpAndSettle();
    expect(look().background, CoverColor.navy.background);
    // The spine beside the cover matches, and shows the rating once read
    BookSpine spine() => tester.widget(find.byType(BookSpine));
    expect(spine().look.background, CoverColor.navy.background);
    await tester.tap(find.text('Read'));
    await tester.tap(_tooltip('Rating: 4 of 5'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(BookSpine), matching: find.text('4')), findsOneWidget);
    await tester.tap(find.text('Want to read'));
    await tester.tap(_tooltip('Rating: 4 of 5'));
    await tester.pumpAndSettle();
    expect(canLeave(), isFalse);

    await tester.tap(_tooltip('Automatic'));
    await tester.pumpAndSettle();
    expect(look().background, before);
    expect(canLeave(), isTrue);
  });

  testWidgets('app colors change at once, keep what was typed and are remembered', (tester) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => PaletteSetting.app.current.value = AppPalette.rose);
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: PaletteSetting.app.current,
        builder: (context, palette, home) =>
            MaterialApp(theme: buildTheme(palette), home: home),
        child: Scaffold(
          body: Column(
            children: [
              const TextField(),
              Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showPalettePicker(context),
                  child: const Text('Open'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Half a thought');
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(_tooltip('Ocean').first);
    await tester.pumpAndSettle();
    expect(tester.element(find.text('Open')).colors.accent, AppPalette.ocean.colors.accent);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Half a thought'), findsOneWidget);

    PaletteSetting.app.current.value = AppPalette.rose;
    await PaletteSetting.app.load();
    expect(PaletteSetting.app.current.value, AppPalette.ocean);
  });

  testWidgets('light or dark follows the computer until one is chosen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => ModeSetting.current.value = ThemeMode.system);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await ModeSetting.load();
    expect(ModeSetting.current.value, ThemeMode.system);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: ModeSetting.current,
        builder: (context, mode, home) => MaterialApp(
          theme: buildTheme(),
          darkTheme: buildTheme(AppPalette.rose, Brightness.dark),
          themeMode: mode,
          home: home,
        ),
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPalettePicker(context),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    Color page() => tester.element(find.text('Open')).colors.page;
    expect(page(), AppPalette.rose.dark.page);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(page(), AppPalette.rose.colors.page);

    ModeSetting.current.value = ThemeMode.system;
    await ModeSetting.load();
    expect(ModeSetting.current.value, ThemeMode.light);
  });

  test('an unknown saved palette falls back to the usual one', () async {
    SharedPreferences.setMockInitialValues({'appPalette': 'gone'});
    await PaletteSetting.app.load();
    expect(PaletteSetting.app.current.value, AppPalette.rose);
  });

  testWidgets('the logo has its own color, and the Dock icon follows it', (tester) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => PaletteSetting.logo.current.value = AppPalette.rose);
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final icons = <Object?>[];
    const channel = MethodChannel('pooks_books/window');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      icons.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    matchDockIconToLogo();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPalettePicker(context),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    Future<void> choose(String name) async {
      await tester.tap(_tooltip(name).last);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
    }

    await choose('Teal');
    expect(PaletteSetting.app.current.value, AppPalette.rose);
    final logo = tester.widget<CustomPaint>(
      find.descendant(of: find.byType(AppLogo), matching: find.byType(CustomPaint)));
    expect((logo.painter! as LogoPainter).colors, AppPalette.teal.colors);
    await choose('Rose');
    PaletteSetting.logo.current.value = AppPalette.teal;
    await PaletteSetting.logo.load();
    expect(PaletteSetting.logo.current.value, AppPalette.rose);
    if (Platform.isMacOS) {
      expect(icons.first, isA<Uint8List>());
      expect(icons.last, isNull);
    }
  });

  testWidgets('the drawn logo is the same as the app icon', (tester) async {
    await tester.runAsync(() async {
      Future<ByteData> pixels(Uint8List png) async {
        final codec = await ui.instantiateImageCodec(png, targetWidth: 256);
        return (await (await codec.getNextFrame()).image.toByteData())!;
      }

      final drawn = await pixels(await drawLogoPng(AppPalette.rose, size: 1024));
      final icon = await pixels(await File('assets/icon/app_icon_1024.png').readAsBytes());
      var different = 0;
      for (var i = 0; i < icon.lengthInBytes; i++) {
        if ((drawn.getUint8(i) - icon.getUint8(i)).abs() > 40) different++;
      }
      // Edges are smoothed a little differently
      expect(different / icon.lengthInBytes, lessThan(0.005));
    });
  });
}
