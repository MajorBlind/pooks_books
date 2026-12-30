import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../models/book.dart';
import '../models/series.dart';
import '../services/picture_store.dart';
import '../theme.dart';
import 'book_cover.dart';

String coverHeroTag(Book book) => 'cover-${book.id}';

const _gap = 3.0;
// Extra room on each side of a turned book, so it doesn't touch its neighbours
const _turnedSpace = 12.0;
const _sidePadding = 20.0;
// Sets a labelled series apart from the books around it
const _seriesSpace = 14.0;
const _turnTime = Duration(milliseconds: 450);

// Splits books into shelves that fit the width, leaving room on each one for a
// book to turn its cover around. The books of each series in [together] must be
// side by side, and stay on one shelf when they fit.
List<List<Book>> packShelves(
  List<Book> books,
  double width, {
  Set<String> together = const {},
}) {
  final room = width - _sidePadding * 2;
  double turnedWidth(Book book) => BookLook.of(book).coverWidth + _turnedSpace * 2;
  double spine(Book book) => BookLook.of(book).thickness + _gap;

  // What each series needs, to keep it on one shelf
  final spines = <String, double>{};
  final turns = <String, double>{};
  for (final book in books) {
    if (_labelled(book, together) case final key?) {
      spines[key] = (spines[key] ?? 0) + spine(book);
      turns[key] = max(turns[key] ?? 0, turnedWidth(book));
    }
  }

  final shelves = <List<Book>>[];
  var used = 0.0;
  var widestTurn = 0.0;
  for (final book in books) {
    final key = _labelled(book, together);
    final space = shelves.isEmpty
        ? 0.0
        : _spaceBetween(shelves.last.last, book, together);
    bool fits(double spines, double turn) =>
        used + space + spines + max(widestTurn, turn) <= room;

    final startsSeries = key != null &&
        (shelves.isEmpty || _labelled(shelves.last.last, together) != key);
    final movesWhole = startsSeries &&
        !fits(spines[key]!, turns[key]!) &&
        spines[key]! + turns[key]! <= room;

    if (shelves.isEmpty || movesWhole || !fits(spine(book), turnedWidth(book))) {
      shelves.add([book]);
      used = spine(book);
      widestTurn = turnedWidth(book);
    } else {
      shelves.last.add(book);
      used += space + spine(book);
      widestTurn = max(widestTurn, turnedWidth(book));
    }
  }
  return shelves;
}

// The series whose label this book stands above, if any
String? _labelled(Book book, Set<String> together) =>
    together.contains(book.seriesKey) ? book.seriesKey : null;

double _spaceBetween(Book left, Book right, Set<String> together) =>
    _labelled(left, together) == _labelled(right, together) ? 0 : _seriesSpace;

// One shelf of books with their spines facing out. Pointing at a book slides
// it out and turns it to its cover.
class BookShelf extends StatefulWidget {
  final List<Book> books;
  // Completes when the user comes back to the shelf
  final Future<void> Function(Book book) onOpen;

  // The series that are kept side by side and named on the shelf's edge
  final Set<String> together;

  const BookShelf({
    super.key,
    required this.books,
    required this.onOpen,
    this.together = const {},
  });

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
    for (final (i, book) in widget.books.indexed) {
      left += _spaceBefore(i) + _widthOf(book);
      if (x < left) return book;
    }
    return null;
  }

  double _spaceBefore(int i) => i == 0
      ? 0
      : _spaceBetween(widget.books[i - 1], widget.books[i], widget.together);

  double _widthOf(Book book) {
    final look = BookLook.of(book);
    return _gap +
        (book.id == _turned
            ? look.coverWidth + _turnedSpace * 2
            : look.thickness);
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
                    children: [
                      for (final (i, book) in widget.books.indexed)
                        _buildBook(book, _spaceBefore(i)),
                    ],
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
        if (widget.books.any((b) => _labelled(b, widget.together) != null))
          _buildLabels(),
      ],
    );
  }

  // The name of each series, hanging from the shelf under its books. They move
  // along with the books when one is turned.
  Widget _buildLabels() {
    final labels = <({double space, double width, String? name})>[];
    for (final (i, book) in widget.books.indexed) {
      final name = _labelled(book, widget.together) == null ? null : book.series;
      if (i > 0 && _spaceBefore(i) == 0) {
        final last = labels.removeLast();
        labels.add((
          space: last.space,
          width: last.width + _widthOf(book),
          name: last.name,
        ));
      } else {
        labels.add((space: _spaceBefore(i), width: _widthOf(book), name: name));
      }
    }
    final time = MediaQuery.disableAnimationsOf(context) ? Duration.zero : _turnTime;
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: _sidePadding),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (:space, :width, :name) in labels)
              AnimatedContainer(
                duration: time,
                width: space + width,
                padding: EdgeInsets.only(left: space, right: _gap),
                child: name == null ? null : _SeriesLabel(name),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBook(Book book, double space) {
    return Padding(
      key: ValueKey(book.id),
      padding: EdgeInsets.only(left: space, right: _gap),
      child: Semantics(
        button: true,
        label: [
          '${book.title} by ${book.author}',
          ?book.seriesLabel,
        ].join(', '),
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

class _SeriesLabel extends StatelessWidget {
  final String name;

  const _SeriesLabel(this.name);

  @override
  Widget build(BuildContext context) => Tooltip(
    message: name,
    child: Container(
      padding: const EdgeInsets.fromLTRB(4, 3, 4, 5),
      decoration: BoxDecoration(
        color: context.colors.soft,
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
      ),
      child: Text(
        name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12.5,
          height: 1.2,
          fontWeight: FontWeight.w800,
          color: context.colors.ink,
        ),
      ),
    ),
  );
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
          // The number goes in the top edge, to leave the title its room
          if (book.seriesNumber case final number? when book.seriesKey != null)
            Container(
              height: 23,
              padding: const EdgeInsets.fromLTRB(3, 4, 3, 1),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '#${bookNumber(number)}',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: look.text,
                  ),
                ),
              ),
            )
          else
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
