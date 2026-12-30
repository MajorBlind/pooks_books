import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/database_helper.dart';
import '../dates.dart';
import '../models/book.dart';
import '../models/library_view.dart';
import '../models/series.dart';
import '../services/auto_backup.dart';
import '../theme.dart';
import '../widgets/backup_note.dart';
import '../widgets/book_cover.dart';
import '../widgets/opening_book.dart';
import '../widgets/book_shelf.dart';
import '../widgets/empty_shelf.dart';
import '../widgets/filter_box.dart';
import '../widgets/key_commands.dart';
import 'add_book_screen.dart';
import 'book_screen.dart';

const _sortKey = 'librarySort';
const _togetherKey = 'keepSeriesTogether';

class BookListScreen extends StatefulWidget {
  // Tests pass their own; the app uses the shared one
  final DatabaseHelper? library;
  // Goes up when the user asks to search from the keyboard
  final Listenable? searchRequests;
  final AutoBackup? backup;
  final VoidCallback? onOpenAccount;

  const BookListScreen({
    super.key,
    this.library,
    this.searchRequests,
    this.backup,
    this.onOpenAccount,
  });

  @override
  State<BookListScreen> createState() => _BookListScreenState();
}

class _BookListScreenState extends State<BookListScreen> {
  late final DatabaseHelper _library = widget.library ?? DatabaseHelper.instance;
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();

  List<Book> _books = [];
  bool _isLoading = true;
  Object? _loadError;
  BookSort _sort = BookSort.added;
  bool _seriesTogether = true;
  BookFilter _filter = const BookFilter();

  @override
  void initState() {
    super.initState();
    _library.revision.addListener(_loadBooks);
    _library.localEdits.addListener(_loadBooks);
    widget.searchRequests?.addListener(_search);
    _loadBooks();
    _loadSort();
  }

  void _search() {
    // The search box only exists while the top of the page is showing
    if (_scroll.hasClients) _scroll.jumpTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<void> _loadSort() async {
    try {
      final saved = await SharedPreferences.getInstance();
      final sort = BookSort.values.asNameMap()[saved.getString(_sortKey)];
      final together = saved.getBool(_togetherKey);
      if (!mounted) return;
      setState(() {
        _sort = sort ?? _sort;
        _seriesTogether = together ?? _seriesTogether;
      });
    } catch (e) {
      debugPrint('Could not read how to sort: $e');
    }
  }

  Future<void> _chooseSort(BookSort sort) async {
    setState(() => _sort = sort);
    try {
      await (await SharedPreferences.getInstance()).setString(_sortKey, sort.name);
    } catch (e) {
      debugPrint('Could not save how to sort: $e');
    }
  }

  Future<void> _toggleSeries() async {
    setState(() => _seriesTogether = !_seriesTogether);
    try {
      await (await SharedPreferences.getInstance())
          .setBool(_togetherKey, _seriesTogether);
    } catch (e) {
      debugPrint('Could not save how to sort: $e');
    }
  }

  @override
  void dispose() {
    _library.revision.removeListener(_loadBooks);
    _library.localEdits.removeListener(_loadBooks);
    widget.searchRequests?.removeListener(_search);
    _searchController.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadBooks() async {
    try {
      final loadedBooks = await _library.getAllBooks();
      if (!mounted) return;
      setState(() {
        _books = loadedBooks;
        _isLoading = false;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = e;
      });
    }
  }

  void _addBook() => Navigator.push(
    context,
    bookFormRoute(library: _library),
  );

  Future<void> _open(Book book) => openBook(context, book, _library);

  bool _matches(Book book) {
    if (!_filter.matches(book)) return false;
    final search = _searchController.text.trim().toLowerCase();
    return '${book.title}\n${book.author}\n${book.seriesLabel ?? ''}'
        .toLowerCase()
        .contains(search);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _loadError != null
          ? _buildMessage(
              'Your library could not be opened.\n$_loadError',
              TextButton(onPressed: _loadBooks, child: const Text('Try again')),
            )
          : _books.isEmpty
          ? _buildEmpty()
          : LayoutBuilder(
              builder: (context, constraints) =>
                  _buildLibrary(constraints.maxWidth - 80),
            ),
    );
  }

  Widget _buildMessage(String text, Widget button) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18)),
          const SizedBox(height: 16),
          button,
        ],
      ),
    ),
  );

  Widget _buildEmpty() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          const EmptyShelf(),
          const SizedBox(height: 28),
          Text(
            'Your shelves are empty',
            textAlign: TextAlign.center,
            style: heading(30),
          ),
          const SizedBox(height: 8),
          Text(
            'Add your first book and give the plant some company.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, color: context.colors.muted),
          ),
          const SizedBox(height: 24),
          _buildAddButton(),
        ],
      ),
    ),
  );

  Widget _buildAddButton() => ElevatedButton.icon(
    onPressed: _addBook,
    icon: const Icon(Icons.add),
    label: Row(
      mainAxisSize: MainAxisSize.min,
      children: [const Text('Add a book'), ShortcutHint.command('N')],
    ),
  );

  Widget _buildLibrary(double width) {
    final found = _books.where(_matches).toList();
    List<Book> withStatus(ReadingStatus status) =>
        _sort.apply(found.where((b) => b.status == status).toList());
    // Sorting only moves books on the shelves, not the one being read now
    final current =
        found.where((b) => b.status == ReadingStatus.reading).firstOrNull;
    final alsoReading = withStatus(ReadingStatus.reading)..remove(current);

    // One entry per shelf, so a big library only builds what's on screen
    final rows = <Widget>[
      _buildHeader(),
      BackupNote(
        widget.backup ?? AutoBackup.instance,
        onOpenAccount: widget.onOpenAccount,
      ),
      if (!_filter.isEmpty) _buildFilterChips(),
      if (found.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 40),
          child: Text(
            _filter.isEmpty
                ? 'No books match your search.'
                : 'No books match your search and filters.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18),
          ),
        ),
      if (current != null) _buildReadingNow(current),
      ..._buildShelves('Also reading', alsoReading, width),
      ..._buildShelves('Want to read', withStatus(ReadingStatus.wantToRead), width),
      ..._buildShelves('Read', withStatus(ReadingStatus.read), width),
    ];
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(40, 32, 40, 40),
      itemCount: rows.length,
      itemBuilder: (context, index) => rows[index],
    );
  }

  Widget _buildHeader() => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 16,
    runSpacing: 16,
    children: [
      Text('My library', style: heading(38)),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 12,
        children: [
          SizedBox(
            width: 270,
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocus,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search your books',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.only(right: 14),
                        child: ShortcutHint.command('F'),
                      )
                    : IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: 'Clear search',
                        onPressed: () => setState(_searchController.clear),
                      ),
                suffixIconConstraints: const BoxConstraints(minHeight: 0),
                filled: true,
                fillColor: context.colors.card,
                contentPadding: EdgeInsets.zero,
                enabledBorder: _searchBorder(context.colors.line),
                focusedBorder: _searchBorder(context.colors.accent),
              ),
            ),
          ),
          _buildSortButton(),
          IconButton(
            tooltip: 'Filter books',
            iconSize: 26,
            padding: const EdgeInsets.all(11),
            isSelected: !_filter.isEmpty,
            icon: const Icon(Icons.filter_alt_outlined),
            selectedIcon: const Icon(Icons.filter_alt),
            onPressed: () => showFilterBox(
              context,
              books: _books,
              filter: _filter,
              onChanged: (filter) => setState(() => _filter = filter),
            ),
          ),
          _buildAddButton(),
        ],
      ),
    ],
  );

  Widget _buildSortButton() => PopupMenuButton<BookSort>(
    tooltip: 'Sort by ${_sort.label.toLowerCase()}',
    icon: const Icon(Icons.sort),
    iconColor: context.colors.muted,
    iconSize: 26,
    padding: const EdgeInsets.all(11),
    initialValue: _sort,
    onSelected: _chooseSort,
    itemBuilder: (context) => [
      for (final sort in BookSort.values)
        CheckedPopupMenuItem(
          value: sort,
          checked: sort == _sort,
          child: Text(sort.label),
        ),
      const PopupMenuDivider(),
      CheckedPopupMenuItem(
        checked: _seriesTogether,
        onTap: _toggleSeries,
        child: const Text('Keep series together'),
      ),
    ],
  );

  Widget _buildFilterChips() {
    final BookFilter(:author, :series, :feeling, :minRating) = _filter;
    Widget chip(String label, BookFilter without) => InputChip(
      label: Text(label),
      backgroundColor: context.colors.soft,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      deleteButtonTooltipMessage: 'Remove filter',
      onDeleted: () => setState(() => _filter = without),
    );

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (author != null)
            chip(author, BookFilter(series: series, feeling: feeling, minRating: minRating)),
          if (series != null)
            chip(series, BookFilter(author: author, feeling: feeling, minRating: minRating)),
          if (feeling != null)
            chip(feeling, BookFilter(author: author, series: series, minRating: minRating)),
          if (minRating != null)
            chip(
              minRating == 5 ? '5 hearts' : '$minRating or more hearts',
              BookFilter(author: author, series: series, feeling: feeling),
            ),
          TextButton(
            onPressed: () => setState(() => _filter = const BookFilter()),
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
  }

  OutlineInputBorder _searchBorder(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(24),
    borderSide: BorderSide(color: color, width: 2),
  );

  Widget _buildReadingNow(Book book) => Container(
    margin: const EdgeInsets.only(top: 28),
    padding: const EdgeInsets.all(28),
    decoration: BoxDecoration(
      color: context.colors.bright,
      borderRadius: BorderRadius.circular(28),
    ),
    child: Row(
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => _open(book),
            child: CoverHero(
              book: book,
              child: BookCover(book, width: 140),
            ),
          ),
        ),
        const SizedBox(width: 30),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Reading now',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 6),
              Text(
                book.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: heading(34),
              ),
              const SizedBox(height: 6),
              Text(
                book.startDate == null
                    ? book.author
                    : '${book.author}, started ${friendlyDate(book.startDate!)}',
                style: const TextStyle(fontSize: 18),
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: () => _open(book),
                icon: const Icon(Icons.menu_book),
                label: const Text('Open journal'),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  List<Widget> _buildShelves(String label, List<Book> sorted, double width) {
    final books = _seriesTogether ? keepSeriesTogether(sorted) : sorted;
    final together = _seriesTogether ? sharedSeries(books) : const <String>{};
    return [
    if (books.isNotEmpty)
      Padding(
        padding: const EdgeInsets.only(top: 32),
        child: Text.rich(
          TextSpan(
            text: label,
            style: heading(24),
            children: [
              TextSpan(
                text: '  ${books.length}',
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: context.colors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    for (final shelf in packShelves(books, width, together: together))
      BookShelf(
        key: ValueKey('$label ${shelf.first.id}'),
        books: shelf,
        together: together,
        onOpen: _open,
      ),
    ];
  }
}
