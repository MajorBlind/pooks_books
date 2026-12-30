import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../database/database_helper.dart';
import '../dates.dart';
import '../models/book.dart';
import '../models/series.dart';
import '../theme.dart';
import '../widgets/book_cover.dart';
import '../widgets/key_commands.dart';
import '../widgets/meter.dart';
import '../widgets/opening_book.dart';
import 'add_book_screen.dart';

// Completes once the book is closed again and back in its place
Future<void> openBook(BuildContext context, Book book, DatabaseHelper library) {
  final route = BookRoute(
    page: BookScreen(book: book, library: library),
    still: MediaQuery.disableAnimationsOf(context),
  );
  Navigator.push(context, route);
  return route.completed;
}

// A book's journal, for reading. Changes are made on the edit screen.
class BookScreen extends StatefulWidget {
  final Book book;
  final DatabaseHelper library;

  const BookScreen({super.key, required this.book, required this.library});

  @override
  State<BookScreen> createState() => _BookScreenState();
}

class _BookScreenState extends State<BookScreen> {
  late Book _book = widget.book;
  // Every book in the same series, this one included
  List<Book> _series = [];
  bool _isUpdating = false;
  final _stackKey = GlobalKey();
  final _pagesKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.library.revision.addListener(_reload);
    widget.library.localEdits.addListener(_reload);
    if (_book.seriesKey != null) _loadSeries();
  }

  Future<void> _loadSeries() async {
    try {
      final books = await widget.library.getAllBooks();
      if (mounted) setState(() => _series = _seriesIn(books));
    } catch (_) {
      // The rest of the page still works without it
    }
  }

  List<Book> _seriesIn(List<Book> books) => _book.seriesKey == null
      ? []
      : inSeriesOrder(
          books.where((b) => b.seriesKey == _book.seriesKey).toList(),
        );

  @override
  void dispose() {
    widget.library.revision.removeListener(_reload);
    widget.library.localEdits.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final List<Book> books;
    try {
      books = await widget.library.getAllBooks();
    } catch (_) {
      return; // Keep showing what we have
    }
    if (!mounted) return;
    final latest = books.where((b) => b.id == _book.id).firstOrNull;
    if (latest != null) {
      setState(() {
        _book = latest;
        _series = _seriesIn(books);
      });
    } else if (ModalRoute.of(context)?.isCurrent ?? false) {
      // Deleted here or on another device
      Navigator.pop(context);
    }
  }

  Future<void> _edit() async {
    await Navigator.push(
      context,
      bookFormRoute(book: _book, library: widget.library),
    );
    if (mounted) await _reload();
  }

  // Moves the book along and fills in today's date, keeping any date already set
  Future<void> _moveTo(ReadingStatus status) async {
    setState(() => _isUpdating = true);
    final now = DateTime.now();
    final date = status == ReadingStatus.reading ? 'startDate' : 'finishDate';
    final book = _book.toMap();
    try {
      await widget.library.updateBook(
        Book.fromMap({
          ...book,
          'status': status.name,
          date: book[date] ?? DateTime(now.year, now.month, now.day).toIso8601String(),
        }),
      );
      // "Finished" takes the place of "Start reading", so a double click
      // would otherwise press both
      await Future<void>.delayed(const Duration(milliseconds: 600));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update the book: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return KeyCommands(
      commands: {
        const SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false):
            () => Navigator.maybePop(context),
      },
      child: _buildPage(),
    );
  }

  Widget _buildPage() {
    final route = ModalRoute.of(context);
    final opening = MediaQuery.disableAnimationsOf(context)
        ? kAlwaysCompleteAnimation
        : route?.animation ?? kAlwaysCompleteAnimation;
    final left = opening.drive(CurveTween(curve: leftPageFade));
    final right = opening.drive(CurveTween(curve: rightPageFade));
    return Scaffold(
      body: Listener(
        onPointerDown: (_) {
          if (route is BookRoute) route.skip();
        },
        child: Stack(
          key: _stackKey,
          children: [
            Positioned.fill(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(40, 28, 40, 40),
                child: Column(
                  children: [
                    FadeTransition(opacity: left, child: _buildButtons()),
                    const SizedBox(height: 20),
                    _buildPages(opening, left, right),
                  ],
                ),
              ),
            ),
            if (opening != kAlwaysCompleteAnimation)
              Positioned.fill(
                child: OpeningBook(
                  book: _book,
                  opening: opening,
                  stackKey: _stackKey,
                  pagesKey: _pagesKey,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildButtons() => Row(
    children: [
      TextButton.icon(
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.arrow_back),
        label: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [Text('Back'), ShortcutHint.escape()],
        ),
      ),
      const Spacer(),
      OutlinedButton.icon(
        onPressed: _edit,
        icon: const Icon(Icons.edit_outlined),
        label: const Text('Edit'),
      ),
    ],
  );

  // The open book: facts on the left page, the review on the right one
  Widget _buildPages(
    Animation<double> opening,
    Animation<double> left,
    Animation<double> right,
  ) {
    return LayoutBuilder(
      key: _pagesKey,
      builder: (context, constraints) {
        final fold = foldOf(constraints.maxWidth);
        final facts = FadeTransition(opacity: left, child: _buildFacts());
        final journal = FadeTransition(opacity: right, child: _buildJournal());
        return AnimatedBuilder(
          animation: opening,
          // Until the book is open, OpeningBook draws it
          builder: (context, child) => CustomPaint(
            painter: opening.value < bookIsOpen
                ? null
                : fold == 0
                ? PagesPainter.one(context, _book)
                : PagesPainter(context, _book, fold),
            child: child,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: PagesPainter.edge),
            child: fold == 0
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [facts, journal],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: constraints.maxWidth * fold, child: facts),
                      Expanded(child: journal),
                    ],
                  ),
          ),
        );
      },
    );
  }

  static String _statusOf(Book book) => switch (book.status) {
    ReadingStatus.wantToRead => 'Want to read',
    ReadingStatus.reading => 'Reading',
    ReadingStatus.read => 'Read',
  };

  Widget _buildFacts() {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          BookCover(_book, width: 208),
          const SizedBox(height: 24),
          if (_book.status != ReadingStatus.read) ...[
            _buildNextStep(),
            const SizedBox(height: 24),
          ],
          _buildFact('Status', Text(_statusOf(_book), style: _factStyle)),
          if (_book.seriesLabel case final series?)
            _buildFact(
              'Series',
              Text(series, textAlign: TextAlign.end, style: _factStyle),
            ),
          if (_book.startDate case final date?)
            _buildFact('Started', Text(friendlyDate(date), style: _factStyle)),
          if (_book.finishDate case final date?)
            _buildFact('Finished', Text(friendlyDate(date), style: _factStyle)),
          if (_book.rating case final rating?)
            _buildFact('Rating', Meter.rating(rating.toInt(), size: 22)),
          if (_book.spiceRating case final spice?)
            _buildFact('Spice', Meter.spice(spice, size: 22)),
          if (_book.wouldRecommend case final recommend?)
            _buildFact(
              'Recommend it?',
              Text(recommend ? 'Yes' : 'Not really', style: _factStyle),
            ),
        ],
      ),
    );
  }

  Widget _buildNextStep() {
    final (label, icon, next) = _book.status == ReadingStatus.wantToRead
        ? ('Start reading', Icons.menu_book, ReadingStatus.reading)
        : ('Finished', Icons.check, ReadingStatus.read);
    return ElevatedButton.icon(
      onPressed: _isUpdating ? null : () => _moveTo(next),
      icon: Icon(icon),
      label: Text(label),
    );
  }

  static const _factStyle = TextStyle(fontWeight: FontWeight.w800, fontSize: 16);

  Widget _buildFact(String label, Widget value) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.colors.line, width: 2)),
      ),
      child: Row(
        children: [
          Text(label, style: TextStyle(color: context.colors.muted, fontSize: 16)),
          const SizedBox(width: 12),
          Expanded(
            child: Align(alignment: Alignment.centerRight, child: value),
          ),
        ],
      ),
    );
  }

  Widget _buildJournal() {
    bool has(String? text) => text != null && text.trim().isNotEmpty;
    final sections = [
      if (has(_book.quote))
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: context.colors.soft,
            borderRadius: BorderRadius.circular(20),
          ),
          child: SelectableText(
            _book.quote!,
            style: heading(22).copyWith(fontWeight: FontWeight.w500, height: 1.4),
          ),
        ),
      if (_book.feelings.isNotEmpty)
        _buildSection(
          'This book made me feel',
          _buildChips(_book.feelings, context.colors.soft),
        ),
      if (has(_book.summary)) _buildSection('The plot', _buildText(_book.summary!)),
      if (has(_book.notes))
        _buildSection('What I thought', _buildText(_book.notes!)),
      if (_book.characters.isNotEmpty)
        _buildSection(
          'Characters I loved',
          _buildChips(_book.characters, context.colors.sage),
        ),
    ];

    return Padding(
      padding: const EdgeInsets.all(36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_book.title, style: heading(40)),
          const SizedBox(height: 6),
          Text(
            _book.author,
            style: TextStyle(fontSize: 19, color: context.colors.muted),
          ),
          for (final section in sections) ...[const SizedBox(height: 28), section],
          if (sections.isEmpty) ...[
            const SizedBox(height: 28),
            const Text(
              'Nothing written about this book yet.',
              style: TextStyle(fontSize: 17),
            ),
            const SizedBox(height: 14),
            ElevatedButton(
              onPressed: _edit,
              child: const Text('Write in your journal'),
            ),
          ],
          if (_series.length > 1) ...[
            const SizedBox(height: 28),
            _buildSection('Books in this series', _buildSeries()),
          ],
        ],
      ),
    );
  }

  Widget _buildSeries() {
    final numbered = _series.any((b) => b.seriesNumber != null);
    return Column(
      children: [
        for (final book in _series)
          Material(
            color: book.id == _book.id ? context.colors.soft : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: book.id == _book.id
                  ? null
                  : () => openBook(context, book, widget.library),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    if (numbered)
                      SizedBox(
                        width: 48,
                        child: Text(
                          book.seriesNumber == null
                              ? ''
                              : '#${bookNumber(book.seriesNumber!)}',
                          style: TextStyle(
                            fontSize: 16,
                            color: context.colors.muted,
                          ),
                        ),
                      ),
                    Expanded(child: Text(book.title, style: _factStyle)),
                    const SizedBox(width: 12),
                    Text(
                      _statusOf(book),
                      style: TextStyle(fontSize: 15, color: context.colors.muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSection(String title, Widget child) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: heading(21)),
      const SizedBox(height: 10),
      child,
    ],
  );

  Widget _buildText(String text) =>
      SelectableText(text, style: const TextStyle(fontSize: 17, height: 1.6));

  Widget _buildChips(List<String> labels, Color color) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final label in labels)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
    ],
  );
}
