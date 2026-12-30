import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../database/database_helper.dart';
import '../dates.dart';
import '../models/book.dart';
import '../theme.dart';
import '../widgets/book_cover.dart';
import '../widgets/book_shelf.dart';
import '../widgets/empty_shelf.dart';
import '../widgets/goal_panel.dart';
import '../widgets/meter.dart';
import '../widgets/panel.dart';
import 'book_screen.dart';

class GoalsScreen extends StatefulWidget {
  // Tests pass their own; the app uses the shared one
  final DatabaseHelper? library;

  final DateTime Function() now;

  const GoalsScreen({super.key, this.library, this.now = DateTime.now});

  @override
  State<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends State<GoalsScreen> {
  late final DatabaseHelper _library = widget.library ?? DatabaseHelper.instance;
  List<Book> _books = [];
  Map<int, int> _goals = {};
  late final AppLifecycleListener _lifecycle;
  bool _isLoading = true;
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    // The year may have changed while the app was left open
    _lifecycle = AppLifecycleListener(onResume: () => setState(() {}));
    _library.revision.addListener(_loadData);
    _library.localEdits.addListener(_loadData);
    _loadData();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _library.revision.removeListener(_loadData);
    _library.localEdits.removeListener(_loadData);
    super.dispose();
  }

  Future<void> _loadData() async {
    List<Book>? books;
    Map<int, int>? goals;
    Object? error;
    try {
      books = await _library.getAllBooks();
      goals = await _library.getGoals();
    } catch (e) {
      error = e;
    }
    if (!mounted) return;
    setState(() {
      _books = books ?? _books;
      _goals = goals ?? _goals;
      _loadError = error;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_loadError != null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Your library could not be opened.\n$_loadError',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18),
              ),
              TextButton(onPressed: _loadData, child: const Text('Try again')),
            ],
          ),
        ),
      );
    }
    if (_books.isEmpty) {
      return Scaffold(
        body: ListView(
          padding: const EdgeInsets.fromLTRB(40, 32, 40, 40),
          children: [
            Text('My progress', style: heading(38)),
            const SizedBox(height: 28),
            _buildGoal(),
            const SizedBox(height: 48),
            const Center(child: EmptyShelf(width: 280)),
            const SizedBox(height: 20),
            const Text(
              'Add some books to see your progress!',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final favorites = _buildFavorites();
          final feelings = _buildFeelings();
          return ListView(
            padding: const EdgeInsets.fromLTRB(40, 32, 40, 40),
            children: [
              Text('My progress', style: heading(38)),
              const SizedBox(height: 28),
              _buildSummary(),
              const SizedBox(height: 24),
              _buildGoal(),
              const SizedBox(height: 24),
              _buildMonths(),
              const SizedBox(height: 24),
              if (constraints.maxWidth < 800) ...[
                favorites,
                const SizedBox(height: 24),
                feelings,
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: favorites),
                    const SizedBox(width: 24),
                    Expanded(child: feelings),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _setGoal(int year, int? goal) async {
    try {
      await _library.setGoal(year, goal);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save your goal: $e')),
      );
    }
  }

  Widget _buildGoal() {
    final now = widget.now();
    return GoalPanel(
      books: _books,
      goals: _goals,
      now: now,
      onChanged: (goal) => _setGoal(now.year, goal),
    );
  }

  Widget _buildSummary() {
    int count(ReadingStatus status) =>
        _books.where((b) => b.status == status).length;
    final total = _books.length;
    final read = count(ReadingStatus.read);

    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: context.colors.bright,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 190,
            height: 190,
            child: Stack(
              alignment: Alignment.center,
              children: [
                PieChart(
                  PieChartData(
                    sectionsSpace: 0,
                    centerSpaceRadius: 64,
                    startDegreeOffset: -90,
                    sections: [
                      _slice(read, context.colors.accent),
                      _slice(total - read, context.colors.page),
                    ],
                  ),
                ),
                Text('${(read / total * 100).round()}%', style: heading(36)),
              ],
            ),
          ),
          const SizedBox(width: 32),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  total == 1
                      ? "You've read $read of the 1 book in your library"
                      : "You've read $read of the $total books in your library",
                  style: heading(30),
                ),
                const SizedBox(height: 12),
                Text(
                  '${count(ReadingStatus.reading)} on the go, '
                  '${count(ReadingStatus.wantToRead)} still waiting on the shelf.',
                  style: const TextStyle(fontSize: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  PieChartSectionData _slice(int value, Color color) => PieChartSectionData(
    value: value.toDouble(),
    color: color,
    radius: 28,
    showTitle: false,
  );

  Widget _buildCard(String title, Widget child) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: heading(24)),
        const SizedBox(height: 18),
        child,
      ],
    ),
  );

  Widget _buildMonths() {
    const mostShown = 3;
    final now = widget.now();
    final months = [for (var i = 5; i >= 0; i--) DateTime(now.year, now.month - i)];
    List<Book> finishedIn(DateTime month) => _books.where((b) {
      final date = b.finishDate;
      return b.status == ReadingStatus.read &&
          date?.year == month.year &&
          date?.month == month.month;
    }).toList();

    return _buildCard(
      'Finished in the last six months',
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final month in months)
            Expanded(
              child: Builder(
                builder: (context) {
                  final books = finishedIn(month);
                  final shown = min(books.length, mostShown);
                  return Column(
                    children: [
                      if (books.length > shown)
                        Text(
                          '+${books.length - shown} more',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      for (final book in books.take(shown))
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: _buildCoverButton(book, 60),
                        ),
                      Container(height: 10, color: context.colors.bright),
                      const SizedBox(height: 6),
                      Text(
                        shortMonth(month.month),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: context.colors.muted,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCoverButton(Book book, double width, {bool flies = false}) {
    final cover = BookCover(book, width: width);
    return Tooltip(
      message: book.title,
      child: InkWell(
        onTap: () => openBook(context, book, _library),
        child: flies ? Hero(tag: coverHeroTag(book), child: cover) : cover,
      ),
    );
  }

  Widget _buildFavorites() {
    final favorites = _books.where((b) => (b.rating ?? 0) >= 5).toList();
    return _buildCard(
      'Your favorites',
      favorites.isEmpty
          ? const Text('Books you give five hearts will show up here.')
          : Wrap(
              spacing: 22,
              runSpacing: 20,
              children: [
                for (final book in favorites)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildCoverButton(book, 104, flies: true),
                      const SizedBox(height: 10),
                      const Meter.rating(5),
                    ],
                  ),
              ],
            ),
    );
  }

  Widget _buildFeelings() {
    final counts = <String, int>{};
    for (final feeling in _books.expand((b) => b.feelings.toSet())) {
      // "sad" and "Sad" are the same feeling
      final name = feeling.isEmpty
          ? feeling
          : feeling[0].toUpperCase() + feeling.substring(1);
      counts[name] = (counts[name] ?? 0) + 1;
    }
    final top = counts.entries.toList()..sort((a, b) => b.value - a.value);

    return _buildCard(
      'How your books made you feel',
      top.isEmpty
          ? const Text('Add feelings to your books to see them here.')
          : Column(
              children: [
                for (final entry in top.take(6))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 96,
                          child: Text(
                            entry.key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: entry.value / top.first.value,
                            child: Container(
                              height: 18,
                              decoration: BoxDecoration(
                                color: context.colors.bright,
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '${entry.value}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
