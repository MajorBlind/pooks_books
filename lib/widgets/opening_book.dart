import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../models/book.dart';
import '../theme.dart';
import 'book_cover.dart';

String coverHeroTag(Book book) => 'cover-${book.id}';

// The parts of opening a book, as shares of the whole time. Closing it plays
// them backwards.
const _flown = 0.24; // The closed book has reached the middle of the window
const _swing = Interval(_flown, 0.56, curve: Curves.easeInOut);
const _grow = Interval(0.46, bookIsOpen, curve: Curves.easeInOutCubic);
const bookIsOpen = 0.70; // From here on, the real page takes over
const leftPageFade = Interval(bookIsOpen, 0.85, curve: Curves.easeOut);
const rightPageFade = Interval(0.83, 1, curve: Curves.easeOut);

const _openTime = Duration(milliseconds: 1700);
const _closeTime = Duration(milliseconds: 1100);
const _plainFade = Duration(milliseconds: 200);

// How much of an open book's width the left page takes. In a narrow window
// there is only one page.
double foldOf(double width) => width < 700 ? 0 : 0.42;

class BookRoute extends PageRouteBuilder<void> {
  // The page that is closing, which the cover follows back to the shelf
  static Animation<double>? _closing;

  BookRoute({required Widget page, required bool still})
    : super(
        transitionDuration: still ? _plainFade : _openTime,
        reverseTransitionDuration: still ? _plainFade : _closeTime,
        pageBuilder: (_, _, _) => page,
        transitionsBuilder: (_, animation, _, child) => FadeTransition(
          opacity: still
              ? animation
              : animation.drive(CurveTween(curve: const Interval(0, _flown))),
          child: child,
        ),
      );

  // A click while the book is opening goes straight to the review. The start
  // is left out, so a double click on the shelf doesn't skip everything.
  void skip() {
    final controller = this.controller!;
    if (controller.status == AnimationStatus.forward && controller.value > _flown) {
      controller.animateTo(1, duration: const Duration(milliseconds: 120));
    }
  }

  @override
  bool didPop(void result) {
    _closing = animation;
    return super.didPop(result);
  }
}

// Moves the cover during the first part of opening only
class _CoverFlight extends RectTween {
  final Animation<double> opening;
  final bool returning;

  _CoverFlight(this.opening, {super.begin, super.end, this.returning = false});

  @override
  Rect? lerp(double t) {
    final out = Curves.easeInOut.transform((opening.value / _flown).clamp(0, 1));
    return Rect.lerp(begin, end, returning ? 1 - out : out);
  }
}

// A cover that a book can be opened from
class CoverHero extends StatelessWidget {
  final Book book;
  final Widget child;

  const CoverHero({super.key, required this.book, required this.child});

  @override
  Widget build(BuildContext context) => Hero(
    tag: coverHeroTag(book),
    createRectTween: (begin, end) => switch (BookRoute._closing) {
      final closing? =>
        _CoverFlight(closing, begin: begin, end: end, returning: true),
      null => RectTween(begin: begin, end: end),
    },
    child: child,
  );
}

// The book in the middle of the window, from arriving closed until it has
// grown into the page. Goes on top of the page, in a Stack with [stackKey].
class OpeningBook extends StatelessWidget {
  final Book book;
  final Animation<double> opening;
  final GlobalKey stackKey;
  // The page's own open book, which this one turns into
  final GlobalKey pagesKey;

  const OpeningBook({
    super.key,
    required this.book,
    required this.opening,
    required this.stackKey,
    required this.pagesKey,
  });

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final window = constraints.biggest;
          final width = min(min(window.height * 0.7, 480) * 2 / 3, window.width * 0.42);
          final closed = Rect.fromCenter(
            center: window.center(Offset.zero),
            width: width,
            height: width * 1.5,
          );
          // Hidden by itself while the cover is flying from the shelf, and
          // seen when the book was opened from somewhere without a cover
          final cover = AnimatedBuilder(
            animation: opening,
            builder: (context, _) => opening.value < _flown
                ? BookCover(book)
                : const SizedBox.expand(),
          );
          return Stack(
            children: [
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: opening,
                  builder: (context, _) =>
                      opening.value < _flown || opening.value >= bookIsOpen
                      ? const SizedBox.shrink()
                      : _buildOpening(context, window, closed),
                ),
              ),
              Positioned.fromRect(
                rect: closed,
                child: Hero(
                  tag: coverHeroTag(book),
                  createRectTween: (begin, end) =>
                      _CoverFlight(opening, begin: begin, end: end),
                  flightShuttleBuilder: (_, _, _, _, _) => cover,
                  child: cover,
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  // Where the page's book is, without the parts far outside the window
  Rect? _pages(Size window) {
    final pages = pagesKey.currentContext?.findRenderObject() as RenderBox?;
    final stack = stackKey.currentContext?.findRenderObject();
    if (pages == null || stack == null || !pages.hasSize) return null;
    final place = pages.localToGlobal(Offset.zero, ancestor: stack) & pages.size;
    return Rect.fromLTRB(
      place.left,
      max(place.top, -40),
      place.right,
      max(min(place.bottom, window.height + 40), 0),
    );
  }

  Widget _buildOpening(BuildContext context, Size window, Rect closed) {
    final swing = _swing.transform(opening.value);
    final grow = _grow.transform(opening.value);

    // Both pages side by side, moving to the middle as the cover opens
    final small = Rect.fromLTRB(
      closed.left - closed.width,
      closed.top,
      closed.right,
      closed.bottom,
    ).translate(closed.width / 2 * swing, 0);
    final pages = _pages(window) ?? small;
    final both = Rect.lerp(small, pages, grow)!;
    final fold =
        both.left + both.width * lerpDouble(0.5, foldOf(pages.width), grow)!;

    final showsFront = swing < 0.5;
    final leaf = showsFront ? closed.width : fold - both.left;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fromRect(
          rect: Rect.fromLTRB(fold, both.top, both.right, both.bottom),
          child: CustomPaint(painter: PagesPainter.one(context, book)),
        ),
        if (leaf > 0.5)
          Positioned(
            left: fold,
            top: both.top,
            width: leaf,
            height: both.height,
            child: Transform(
              alignment: Alignment.centerLeft,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0008)
                ..rotateY(pi * swing),
              child: showsFront
                  ? BookCover(book)
                  : CustomPaint(painter: PagesPainter.one(context, book)),
            ),
          ),
      ],
    );
  }
}

// Blank paper on top of the book's boards, which have the color of its spine
class PagesPainter extends CustomPainter {
  static const edge = 8.0;

  final Color board;
  final Color paper;
  final Color line;
  final double shade;
  // Null for a single page to the right of the fold
  final double? fold;

  PagesPainter(BuildContext context, Book book, double this.fold)
    : board = BookLook.of(book).background,
      paper = context.colors.side,
      line = context.colors.line,
      shade = _shadeOf(context);

  PagesPainter.one(BuildContext context, Book book)
    : board = BookLook.of(book).background,
      paper = context.colors.side,
      line = context.colors.line,
      shade = _shadeOf(context),
      fold = null;

  static double _shadeOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? 0.35 : 0.13;

  @override
  void paint(Canvas canvas, Size size) {
    var both = Offset.zero & size;
    if (fold == null) {
      canvas.clipRect(both);
      both = Rect.fromLTRB(-size.width, 0, size.width, size.height);
    }
    final foldAt = size.width * (fold ?? 0);

    final boards = RRect.fromRectAndRadius(both, const Radius.circular(12));
    canvas.drawRRect(boards, Paint()..color = board);
    // Keeps dark boards visible in dark mode
    canvas.drawRRect(
      boards.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = line,
    );

    final sheet = both.deflate(edge);
    if (sheet.width <= 0 || sheet.height <= 0) return;
    canvas.clipRRect(RRect.fromRectAndRadius(sheet, const Radius.circular(6)));
    canvas.drawRect(sheet, Paint()..color = paper);

    // The paper curves down into the fold
    for (final side in const [-1, 1]) {
      final shadow = Rect.fromPoints(
        Offset(foldAt, sheet.top),
        Offset(foldAt + side * 44, sheet.bottom),
      );
      canvas.drawRect(
        shadow,
        Paint()
          ..shader = LinearGradient(
            begin: side < 0 ? Alignment.centerRight : Alignment.centerLeft,
            end: side < 0 ? Alignment.centerLeft : Alignment.centerRight,
            colors: [
              Colors.black.withValues(alpha: shade),
              Colors.black.withValues(alpha: 0),
            ],
          ).createShader(shadow),
      );
    }
  }

  @override
  bool shouldRepaint(PagesPainter old) =>
      old.board != board ||
      old.paper != paper ||
      old.line != line ||
      old.shade != shade ||
      old.fold != fold;
}
