import 'package:flutter/material.dart';

import '../database/database_helper.dart';
import '../dates.dart';
import '../models/book.dart';
import '../theme.dart';
import '../widgets/book_cover.dart';
import '../widgets/book_shelf.dart';
import 'add_book_screen.dart';
import 'book_screen.dart';

class BookListScreen extends StatefulWidget {
  // Tests pass their own; the app uses the shared one
  final DatabaseHelper? library;

  const BookListScreen({super.key, this.library});

  @override
  State<BookListScreen> createState() => _BookListScreenState();
}

class _BookListScreenState extends State<BookListScreen> {
  late final DatabaseHelper _library = widget.library ?? DatabaseHelper.instance;
  final _searchController = TextEditingController();

  List<Book> _books = [];
  bool _isLoading = true;
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    _library.revision.addListener(_loadBooks);
    _library.localEdits.addListener(_loadBooks);
    _loadBooks();
  }

  @override
  void dispose() {
    _library.revision.removeListener(_loadBooks);
    _library.localEdits.removeListener(_loadBooks);
    _searchController.dispose();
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
    MaterialPageRoute<void>(builder: (context) => AddBookScreen(library: _library)),
  );

  Future<void> _open(Book book) => openBook(context, book, _library);

  bool _matches(Book book) {
    final search = _searchController.text.trim().toLowerCase();
    return '${book.title}\n${book.author}\n${book.series ?? ''}'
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
          ? _buildMessage(
              'Your shelves are empty. Add your first book!',
              _buildAddButton(),
            )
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

  Widget _buildAddButton() => ElevatedButton.icon(
    onPressed: _addBook,
    icon: const Icon(Icons.add),
    label: const Text('Add a book'),
  );

  Widget _buildLibrary(double width) {
    final found = _books.where(_matches).toList();
    List<Book> withStatus(ReadingStatus status) =>
        found.where((b) => b.status == status).toList();
    final reading = withStatus(ReadingStatus.reading);

    // One entry per shelf, so a big library only builds what's on screen
    final rows = <Widget>[
      _buildHeader(),
      if (found.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 40),
          child: Text(
            'No books match your search.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18),
          ),
        ),
      if (reading.isNotEmpty) _buildReadingNow(reading.first),
      ..._buildShelves('Also reading', reading.skip(1).toList(), width),
      ..._buildShelves('Want to read', withStatus(ReadingStatus.wantToRead), width),
      ..._buildShelves('Read', withStatus(ReadingStatus.read), width),
    ];
    return ListView.builder(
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
        spacing: 16,
        runSpacing: 12,
        children: [
          SizedBox(
            width: 250,
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search your books',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: 'Clear search',
                        onPressed: () => setState(_searchController.clear),
                      ),
                filled: true,
                fillColor: Colors.white,
                contentPadding: EdgeInsets.zero,
                enabledBorder: _searchBorder(context.colors.line),
                focusedBorder: _searchBorder(context.colors.accent),
              ),
            ),
          ),
          _buildAddButton(),
        ],
      ),
    ],
  );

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
            child: Hero(
              tag: coverHeroTag(book),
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

  List<Widget> _buildShelves(String label, List<Book> books, double width) => [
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
    for (final shelf in packShelves(books, width))
      BookShelf(
        key: ValueKey('$label ${shelf.first.id}'),
        books: shelf,
        onOpen: _open,
      ),
  ];
}
