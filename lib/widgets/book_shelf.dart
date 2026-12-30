import 'dart:math';

import 'package:flutter/material.dart';

import '../models/book.dart';
import '../services/picture_store.dart';
import '../theme.dart';
import 'book_cover.dart';

String coverHeroTag(Book book) => 'cover-${book.id}';

const _gap = 3.0;
// Extra room on each side of a turned book, so it doesn't touch its neighbours
const _turnedSpace = 12.0;
const _sidePadding = 20.0;
const _turnTime = Duration(milliseconds: 450);

// Splits books into shelves that fit the width, leaving room on each one for a
// book to turn its cover around
List<List<Book>> packShelves(List<Book> books, double width) {
  final shelves = <List<Book>>[];
  var used = 0.0;
  var widestTurn = 0.0;
  for (final book in books) {
    final look = BookLook.of(book);
    final spine = look.thickness + _gap;
    final turnedWidth = look.coverWidth + _turnedSpace * 2;
    final turn = max(widestTurn, turnedWidth);
    if (shelves.isEmpty || used + spine + turn > width - _sidePadding * 2) {
      shelves.add([book]);
      used = spine;
      widestTurn = turnedWidth;
    } else {
      shelves.last.add(book);
      used += spine;
      widestTurn = turn;
    }
  }
  return shelves;
}

// One shelf of books with their spines facing out. Pointing at a book slides
// it out and turns it to its cover.
class BookShelf extends StatefulWidget {
  final List<Book> books;
  // Completes when the user comes back to the shelf
  final Future<void> Function(Book book) onOpen;

  const BookShelf({super.key, required this.books, required this.onOpen});

  @override
  State<BookShelf> createState() => _BookShelfState();
}

class _BookShelfState extends State<BookShelf> {
  int? _pointedAt;
  int? _focused;
  // Stays turned while its page is open, so the cover can fly there and back
  int? _opened;

  int? get _turned => _opened ?? _pointedAt ?? _focused;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadCovers();
  }

  @override
  void didUpdateWidget(BookShelf old) {
    super.didUpdateWidget(old);
    _loadCovers();
  }

  // Loads covers early so they're ready by the time a book is turned
  void _loadCovers() {
    for (final book in widget.books) {
      if (coverImage(book.coverPath) case final picture?) {
        precacheImage(picture, context, onError: (_, _) {});
      }
    }
  }

  // Uses where the books will be once they stop moving. Following them while
  // they move would make the turned book flicker.
  Book? _bookAt(double x) {
    var left = _sidePadding;
    for (final book in widget.books) {
      final look = BookLook.of(book);
      left += _gap +
          (book.id == _turned
              ? look.coverWidth + _turnedSpace * 2
              : look.thickness);
      if (x < left) return book;
    }
    return null;
  }

  void _point(double x) {
    final id = _bookAt(x)?.id;
    if (id != _pointedAt) setState(() => _pointedAt = id);
  }

  Future<void> _open(Book book) async {
    if (_opened != null) return;
    final alreadyTurned = _turned == book.id;
    setState(() => _opened = book.id);
    // With a touch screen or keyboard, let the book turn first
    if (!alreadyTurned && !MediaQuery.disableAnimationsOf(context)) {
      await Future<void>.delayed(_turnTime);
    }
    if (!mounted) return;
    await widget.onOpen(book);
    await Future<void>.delayed(_turnTime);
    if (mounted) setState(() => _opened = null);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        MouseRegion(
          cursor: _pointedAt == null
              ? MouseCursor.defer
              : SystemMouseCursors.click,
          onHover: (event) => _point(event.localPosition.dx),
          onExit: (_) => setState(() => _pointedAt = null),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              final book = _bookAt(details.localPosition.dx);
              if (book != null) _open(book);
            },
            child: SizedBox(
              height: 240,
              width: double.infinity,
              child: OverflowBox(
                alignment: Alignment.bottomLeft,
                minWidth: 0,
                maxWidth: double.infinity,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _sidePadding),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [for (final book in widget.books) _buildBook(book)],
                  ),
                ),
              ),
            ),
          ),
        ),
        Container(
          height: 14,
          decoration: BoxDecoration(
            color: context.colors.bright,
            borderRadius: BorderRadius.circular(7),
          ),
        ),
      ],
    );
  }

  Widget _buildBook(Book book) {
    return Padding(
      key: ValueKey(book.id),
      padding: const EdgeInsets.only(right: _gap),
      child: Semantics(
        button: true,
        label: '${book.title} by ${book.author}',
        excludeSemantics: true,
        onTap: () => _open(book),
        child: FocusableActionDetector(
          onFocusChange: (focused) => setState(() {
            if (focused) {
              _focused = book.id;
            } else if (_focused == book.id) {
              _focused = null;
            }
          }),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => _open(book),
            ),
          },
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: _turned == book.id ? 1 : 0),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : _turnTime,
            builder: (context, progress, _) =>
                _TurningBook(book: book, progress: progress),
          ),
        ),
      ),
    );
  }
}

// A book at one moment of its turn: 0 is spine out, 1 is facing the reader
class _TurningBook extends StatelessWidget {
  final Book book;
  final double progress;

  const _TurningBook({required this.book, required this.progress});

  static const _slide = Interval(0, 0.45, curve: Curves.easeOut);
  static const _turn = Interval(0.2, 1, curve: Curves.easeInOut);

  // Turns one side of the book away from the reader around the shared edge
  static Matrix4 _rotated(double angle) => Matrix4.identity()
    ..setEntry(3, 2, 0.0014)
    ..rotateY(angle);

  @override
  Widget build(BuildContext context) {
    final look = BookLook.of(book);
    final out = _slide.transform(progress);
    final angle = _turn.transform(progress) * pi / 2;
    final spineWidth = look.thickness * cos(angle);
    final coverWidth = look.coverWidth * sin(angle);

    return Container(
      margin: EdgeInsets.symmetric(horizontal: _turnedSpace * out),
      width: spineWidth + coverWidth,
      height: look.height,
      child: Transform.translate(
        offset: Offset(0, -12 * out),
        child: Transform.scale(
          scale: 1 + 0.05 * out,
          alignment: Alignment.bottomCenter,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (spineWidth > 0.5)
                Positioned(
                  left: spineWidth - look.thickness,
                  width: look.thickness,
                  height: look.height,
                  child: Transform(
                    alignment: Alignment.centerRight,
                    transform: _rotated(angle),
                    child: BookSpine(book: book, look: look, shade: sin(angle) * 0.3),
                  ),
                ),
              if (coverWidth > 0.5)
                Positioned(
                  left: spineWidth,
                  width: look.coverWidth,
                  height: look.height,
                  child: Transform(
                    alignment: Alignment.centerLeft,
                    transform: _rotated(angle - pi / 2),
                    child: Hero(tag: coverHeroTag(book), child: BookCover(book)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// The side of a book that faces out on the shelf
class BookSpine extends StatelessWidget {
  final Book book;
  final BookLook look;
  // Darkens the spine as it turns away
  final double shade;

  const BookSpine({
    super.key,
    required this.book,
    required this.look,
    this.shade = 0,
  });

  @override
  Widget build(BuildContext context) {
    final rating = book.rating?.toInt() ?? 0;
    final band = Container(height: 4, color: look.accent);
    return Container(
      clipBehavior: Clip.antiAlias,
      foregroundDecoration: BoxDecoration(
        color: Colors.black.withValues(alpha: shade),
        borderRadius: BorderRadius.circular(5),
        border: darkModeEdge(context),
      ),
      decoration: BoxDecoration(
        color: look.background,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Column(
        children: [
          const SizedBox(height: 12),
          band,
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: RotatedBox(
                quarterTurns: 1,
                child: Center(
                  child: Text(
                    book.title,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontFamily: 'Fredoka',
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      height: 1.05,
                      color: look.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (book.status == ReadingStatus.read && rating > 0) ...[
            Icon(Icons.favorite, size: 14, color: look.text),
            Text(
              '$rating',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: look.text,
              ),
            ),
            const SizedBox(height: 4),
          ],
          band,
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
