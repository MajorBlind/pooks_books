import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../database/database_helper.dart';
import '../dates.dart';
import '../models/book.dart';
import '../models/cover_color.dart';
import '../models/library_view.dart';
import '../models/series.dart';
import '../services/book_cover_service.dart';
import '../services/picture_store.dart';
import '../theme.dart';
import '../widgets/book_cover.dart';
import '../widgets/book_shelf.dart';
import '../widgets/color_swatches.dart';
import '../widgets/exit_guard.dart';
import '../widgets/key_commands.dart';
import '../widgets/panel.dart';

const _formName = 'book form';

bool isBookForm(Route<dynamic> route) => route.settings.name == _formName;

Route<void> bookFormRoute({Book? book, DatabaseHelper? library}) =>
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: _formName),
      builder: (context) => AddBookScreen(bookToEdit: book, library: library),
    );

// Null when the user cancels
Future<Uint8List?> _pickPictureFile() async {
  const pictures = XTypeGroup(
    label: 'Pictures',
    extensions: ['jpg', 'jpeg', 'png', 'heic', 'webp', 'gif', 'bmp'],
    mimeTypes: ['image/*'],
    uniformTypeIdentifiers: ['public.image'],
  );
  final file = await openFile(acceptedTypeGroups: const [pictures]);
  return file?.readAsBytes();
}

class AddBookScreen extends StatefulWidget{
  final Book? bookToEdit;
  // Tests pass their own; the app uses the shared one
  final DatabaseHelper? library;
  final Future<Uint8List?> Function() pickPicture;

  const AddBookScreen({
    super.key,
    this.bookToEdit,
    this.library,
    this.pickPicture = _pickPictureFile,
  });

  @override
  State<AddBookScreen> createState() => _AddBookScreenState();
}

class _AddBookScreenState extends State<AddBookScreen>{
  late final _library = widget.library ?? DatabaseHelper.instance;
  final _titleController = TextEditingController();
  final _authorController = TextEditingController();
  final _seriesController = TextEditingController();
  final _numberController = TextEditingController();
  final _seriesFocus = FocusNode();
  // Series already in the library, to suggest while typing
  List<String> _knownSeries = [];
  ReadingStatus _status = ReadingStatus.wantToRead;
  DateTime? _startDate;
  DateTime? _finishDate;
  int _rating = 0;
  int _spiceRating = 0;
  final List<String> _selectedFeelings = [];
  final List<String> _presetFeelings = ['Inspired', 'Nostalgic', 'Tense', 'Hopeful', 'sad'];
  final _customFeelingController = TextEditingController();
  final _summaryController = TextEditingController();
  final _quoteController = TextEditingController();
  final _notesController = TextEditingController();
  final List<String> _characters = [];
  final _characterController = TextEditingController();
  bool? _wouldRecommend;

  String? _coverPath;
  CoverColor? _coverColor;
  bool _isFetchingCover = false;
  bool _isAddingPicture = false;
  bool _isSaving = false;
  // What the form held when it opened, to tell if anything has changed
  late final String _original;

  // The preview's words change with every letter, but its colours wait for a
  // pause in typing so they don't flash
  late BookLook _look;
  Timer? _lookTimer;

  @override
  void initState() {
    super.initState();
    final book = widget.bookToEdit;
    if(book != null){
      _titleController.text = book.title;
      _authorController.text = book.author;
      _seriesController.text = book.series ?? '';
      if (book.seriesNumber case final number?) {
        _numberController.text = bookNumber(number);
      }
      _status = book.status;
      _startDate = book.startDate;
      _finishDate = book.finishDate;
      _rating = book.rating?.toInt() ?? 0;
      _spiceRating = book.spiceRating ?? 0;
      _selectedFeelings.addAll(book.feelings);
      _summaryController.text = book.summary ?? '';
      _quoteController.text = book.quote ?? '';
      _notesController.text = book.notes ?? '';
      _characters.addAll(book.characters);
      _wouldRecommend = book.wouldRecommend;
      _coverPath = book.coverPath;
      _coverColor = book.coverColor;
    }
    _original = _contents;
    _look = BookLook.of(_previewBook);
    _titleController.addListener(_updatePreview);
    _authorController.addListener(_updatePreview);
    _seriesController.addListener(_updatePreview);
    _numberController.addListener(_updatePreview);
    _seriesFocus.addListener(_loadSeries);
    ExitGuard.forms.add(_unsavedBook);
  }

  Future<void> _loadSeries() async {
    if (!_seriesFocus.hasFocus) return;
    try {
      final books = await _library.getAllBooks();
      _knownSeries = BookFilter.choices(books.map((b) => b.series));
    } catch (_) {
      // The series can still be typed in full
    }
  }

  // Null when the box is empty or holds only a dot
  double? get _seriesNumber =>
      double.tryParse(_numberController.text.replaceFirst(RegExp(r'\.$'), ''));

  String? _unsavedBook() {
    if (_contents == _original) return null;
    final title = _titleController.text.trim();
    return title.isEmpty ? 'an untitled book' : '"$title"';
  }

  Book get _formBook {
    String? text(TextEditingController c) => c.text.isEmpty ? null : c.text;
    return Book(
      id: widget.bookToEdit?.id,
      title: _titleController.text.trim(),
      author: _authorController.text.trim(),
      series: text(_seriesController),
      seriesNumber: _seriesNumber,
      status: _status,
      startDate: _startDate,
      finishDate: _finishDate,
      rating: _rating == 0 ? null : _rating.toDouble(),
      spiceRating: _spiceRating == 0 ? null : _spiceRating,
      feelings: _selectedFeelings,
      summary: text(_summaryController),
      quote: text(_quoteController),
      notes: text(_notesController),
      characters: _characters,
      wouldRecommend: _wouldRecommend,
      coverPath: _coverPath,
      coverColor: _coverColor,
    );
  }

  // Includes a feeling or character that's typed but not added yet
  String get _contents => jsonEncode([
    _formBook.toMap(),
    _customFeelingController.text.trim(),
    _characterController.text.trim(),
  ]);

  Book get _previewBook {
    final title = _titleController.text.trim();
    return Book(
      title: title.isEmpty ? 'Your next book' : title,
      author: _authorController.text.trim(),
      series: _seriesController.text,
      seriesNumber: _seriesNumber,
      // The spine shows the rating of a book that's been read
      status: _status,
      rating: _rating == 0 ? null : _rating.toDouble(),
      coverPath: _coverPath,
      coverColor: _coverColor,
    );
  }

  void _updatePreview() {
    _lookTimer?.cancel();
    _lookTimer = Timer(const Duration(milliseconds: 500), () {
      setState(() => _look = BookLook.of(_previewBook));
    });
    setState(() {});
  }

  @override
  void dispose(){
    ExitGuard.forms.remove(_unsavedBook);
    _lookTimer?.cancel();
    _titleController.dispose();
    _authorController.dispose();
    _seriesController.dispose();
    _numberController.dispose();
    _seriesFocus.dispose();
    _customFeelingController.dispose();
    _summaryController.dispose();
    _quoteController.dispose();
    _notesController.dispose();
    _characterController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        _titleController,
        _authorController,
        _seriesController,
        _numberController,
        _customFeelingController,
        _summaryController,
        _quoteController,
        _notesController,
        _characterController,
      ]),
      builder: (context, child) => PopScope(
        canPop: _contents == _original,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_isSaving) _confirmDiscard();
        },
        child: child!,
      ),
      child: KeyCommands(
        commands: {
          commandKey(LogicalKeyboardKey.keyS): () {
            if (!_isSaving && !_isAddingPicture) _saveBook();
          },
          // Asks first if anything has changed, like the back arrow
          const SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false):
              () => Navigator.maybePop(context),
        },
        child: _buildPage(),
      ),
    );
  }

  Widget _buildPage() {
    return Scaffold(
      appBar: AppBar(
        leadingWidth: ShortcutHint.isShown ? 104 : null,
        leading: ModalRoute.of(context)?.canPop ?? false
            ? const Row(children: [BackButton(), ShortcutHint.escape()])
            : null,
        title: Text(widget.bookToEdit != null ? 'Edit book' : 'Add a book'),
        actions: [
          ElevatedButton(
            onPressed: _isSaving || _isAddingPicture ? null : _saveBook,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [const Text('Save Book'), ShortcutHint.command('S')],
            ),
          ),
          const SizedBox(width: 24),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 720) {
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              child: Column(
                children: [
                  _buildPreview(width: 130),
                  const SizedBox(height: 24),
                  _buildForm(),
                ],
              ),
            );
          }
          // Only the form scrolls, so the cover stays in view
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(40, 24, 32, 32),
                    child: _buildPreview(width: 176),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(0, 8, 40, 40),
                      child: _buildForm(),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // The spine and the cover, as they'll be on the shelf
  Widget _buildPreview({required double width}) {
    final height = width * 1.5;
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // As wide as the thickest book, so the form stays put when a new
            // title changes the thickness
            SizedBox(
              width: height * 0.29,
              height: height,
              child: FittedBox(
                child: SizedBox(
                  width: _look.thickness,
                  height: _look.height,
                  child: ExcludeSemantics(
                    child: BookSpine(book: _previewBook, look: _look),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            BookCover(_previewBook, width: width, look: _look),
          ],
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: _isFetchingCover ? null : _fetchCover,
          icon: _isFetchingCover
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.image_search),
          label: Text(_isFetchingCover ? 'Searching...' : 'Find Cover'),
        ),
        if (PictureStore.shared != null) ...[
          const SizedBox(height: 4),
          TextButton.icon(
            onPressed: _isFetchingCover || _isAddingPicture ? null : _useOwnPicture,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: Text(_isAddingPicture ? 'Adding...' : 'Use my own picture'),
          ),
        ],
        if (_coverPath != null) ...[
          const SizedBox(height: 4),
          TextButton.icon(
            onPressed: _isFetchingCover
                ? null
                : () => setState(() => _coverPath = null),
            icon: const Icon(Icons.hide_image_outlined),
            label: const Text('Remove cover'),
          ),
        ],
        const SizedBox(height: 24),
        _buildCoverColors(),
      ],
    );
  }

  Widget _buildCoverColors() {
    void choose(CoverColor? color) => setState(() {
      _coverColor = color;
      _look = BookLook.of(_previewBook);
    });

    return SizedBox(
      width: 208,
      child: Column(
        children: [
          Text(_coverPath == null ? 'Cover color' : 'Spine color', style: heading(19)),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              ColorChoice(
                name: 'Automatic',
                color: context.colors.card,
                iconColor: context.colors.ink,
                icon: Icons.auto_awesome,
                selected: _coverColor == null,
                onTap: () => choose(null),
              ),
              for (final color in CoverColor.values)
                ColorChoice(
                  name: color.label,
                  color: color.background,
                  iconColor: color.text,
                  selected: _coverColor == color,
                  onTap: () => choose(color),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSeries() => Row(
    children: [
      Expanded(
        child: Autocomplete<String>(
          textEditingController: _seriesController,
          focusNode: _seriesFocus,
          optionsBuilder: (value) {
            final typed = value.text.trim().toLowerCase();
            if (typed.isEmpty) return const [];
            return _knownSeries.where((name) {
              final known = name.toLowerCase();
              return known != typed && known.contains(typed);
            });
          },
          fieldViewBuilder: (context, controller, focus, onSubmitted) =>
              TextField(
                controller: controller,
                focusNode: focus,
                textInputAction: TextInputAction.next,
                decoration: _field(label: 'Series'),
              ),
        ),
      ),
      const SizedBox(width: 12),
      SizedBox(
        width: 110,
        child: TextField(
          controller: _numberController,
          // A number means nothing without a series, and wouldn't be saved
          enabled: _seriesController.text.trim().isNotEmpty,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            TextInputFormatter.withFunction(
              (old, typed) =>
                  RegExp(r'^\d{0,3}(\.\d{0,2})?$').hasMatch(typed.text)
                  ? typed
                  : old,
            ),
          ],
          decoration: _field(label: 'Book #'),
        ),
      ),
    ],
  );

  Widget _buildForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPanel([
          TextField(
            controller: _titleController,
            textInputAction: TextInputAction.next,
            decoration: _field(label: 'Title'),
          ),
          TextField(
            controller: _authorController,
            textInputAction: TextInputAction.next,
            decoration: _field(label: 'Author'),
          ),
          _buildSeries(),
          _buildChips([
            for (final status in ReadingStatus.values)
              _buildChoice(
                _statusLabel(status),
                selected: _status == status,
                onTap: () => setState(() => _status = status),
              ),
          ]),
        ]),
        _buildPanel([
          Row(
            children: [
              Expanded(
                child: _buildDateField(
                  'Started',
                  _startDate,
                  onTap: () => _pickDate(isStart: true),
                  onClear: () => setState(() => _startDate = null),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildDateField(
                  'Finished',
                  _finishDate,
                  onTap: () => _pickDate(isStart: false),
                  onClear: () => setState(() => _finishDate = null),
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 32,
            runSpacing: 16,
            children: [
              _buildSection(
                'Rating',
                _buildIconRow(
                  label: 'Rating',
                  icon: Icons.favorite,
                  color: context.colors.accent,
                  value: _rating,
                  onChanged: (v) => setState(() => _rating = v),
                ),
              ),
              _buildSection(
                'Spice',
                _buildIconRow(
                  label: 'Spice',
                  icon: Icons.local_fire_department,
                  color: context.colors.flame,
                  value: _spiceRating,
                  onChanged: (v) => setState(() => _spiceRating = v),
                ),
              ),
            ],
          ),
          _buildSection(
            'Would I recommend it?',
            _buildChips([
              for (final (label, answer) in const [
                ('Yes', true),
                ('Maybe', null),
                ('Not really', false),
              ])
                _buildChoice(
                  label,
                  selected: _wouldRecommend == answer,
                  onTap: () => setState(() => _wouldRecommend = answer),
                ),
            ]),
          ),
        ]),
        _buildPanel([
          _buildSection(
            'This book made me feel',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildChips([
                  for (final feeling in {..._presetFeelings, ..._selectedFeelings})
                    _buildChoice(
                      feeling,
                      selected: _selectedFeelings.contains(feeling),
                      onTap: () => setState(() {
                        if (!_selectedFeelings.remove(feeling)) {
                          _selectedFeelings.add(feeling);
                        }
                      }),
                    ),
                ]),
                const SizedBox(height: 12),
                _buildAdder(
                  _customFeelingController, 'Add your own feeling...', _selectedFeelings),
              ],
            ),
          ),
          _buildSection(
            'The plot',
            _buildWriting(_summaryController, "What's this book about?", lines: 4),
          ),
          _buildSection(
            'What I thought',
            _buildWriting(_notesController, 'I think the book...', lines: 4),
          ),
          _buildSection(
            'Favorite quote',
            _buildWriting(
              _quoteController, '"Keep moving forward" - Walt Disney', lines: 2),
          ),
          _buildSection(
            'Characters I loved',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_characters.isNotEmpty) ...[
                  _buildChips([
                    for (final name in _characters)
                      InputChip(
                        label: Text(name),
                        labelStyle: _chipText,
                        backgroundColor: context.colors.sage,
                        side: BorderSide.none,
                        shape: const StadiumBorder(),
                        onDeleted: () => setState(() => _characters.remove(name)),
                      ),
                  ]),
                  const SizedBox(height: 12),
                ],
                _buildAdder(_characterController, 'Add a character...', _characters),
              ],
            ),
          ),
        ]),
        if (widget.bookToEdit != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: context.colors.danger),
              onPressed: _confirmDelete,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete'),
            ),
          ),
      ],
    );
  }

  TextStyle get _chipText => TextStyle(
    fontFamily: 'Nunito',
    fontWeight: FontWeight.w700,
    fontSize: 15,
    color: context.colors.ink,
  );

  InputDecoration _field({String? label, String? hint}) =>
      roundedField(context, label: label, hint: hint);

  Widget _buildPanel(List<Widget> children) {
    return Panel(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) const SizedBox(height: 20),
            child,
          ],
        ],
      ),
    );
  }

  Widget _buildSection(String title, Widget child) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: heading(19)),
      const SizedBox(height: 10),
      child,
    ],
  );

  Widget _buildChips(List<Widget> chips) =>
      Wrap(spacing: 8, runSpacing: 8, children: chips);

  Widget _buildChoice(
    String label, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    return FilterChip(
      label: Text(label),
      labelStyle: _chipText,
      selected: selected,
      backgroundColor: context.colors.card,
      selectedColor: context.colors.soft,
      checkmarkColor: context.colors.accent,
      shape: const StadiumBorder(),
      side: BorderSide(
        color: selected ? context.colors.accent : context.colors.line,
        width: 2,
      ),
      onSelected: (_) => onTap(),
    );
  }

  // Grows with the text instead of scrolling inside the page
  Widget _buildWriting(
    TextEditingController controller,
    String hint, {
    required int lines,
  }) => TextField(
    controller: controller,
    minLines: lines,
    maxLines: null,
    decoration: _field(hint: hint),
  );

  // A field that adds what's typed to a list, with Enter or the plus button
  Widget _buildAdder(
    TextEditingController controller,
    String hint,
    List<String> items,
  ) {
    void add() {
      final text = controller.text.trim();
      if (text.isEmpty) return;
      setState(() {
        if (!items.contains(text)) items.add(text);
        controller.clear();
      });
    }

    return TextField(
      controller: controller,
      // Keeps the cursor here, ready for the next one
      onEditingComplete: add,
      decoration: _field(hint: hint).copyWith(
        suffixIcon: IconButton(
          tooltip: 'Add',
          icon: const Icon(Icons.add),
          onPressed: add,
        ),
      ),
    );
  }

  String _statusLabel(ReadingStatus status){
    switch(status){
      case ReadingStatus.wantToRead:
        return 'Want to read';
      case ReadingStatus.reading:
        return 'Reading';
      case ReadingStatus.read:
        return 'Read';
    }
  }

  Future<void> _pickDate({required bool isStart}) async{
    final picked = await showDatePicker(
      context: context,
      initialDate: (isStart ? _startDate : _finishDate) ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );

    if (picked != null){
      setState(() {
        if(isStart) {
          _startDate = picked;
        }else {
          _finishDate = picked;
        }
      });
    }
  }

  Widget _buildDateField(
    String label,
    DateTime? date, {
    required VoidCallback onTap,
    required VoidCallback onClear,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: InputDecorator(
        decoration: _field(label: label).copyWith(
          suffixIcon: date == null
              ? null
              : IconButton(
                  tooltip: 'Clear ${label.toLowerCase()} date',
                  icon: const Icon(Icons.close),
                  onPressed: onClear,
                ),
        ),
        child: Text(date == null ? 'Not set' : friendlyDate(date)),
      ),
    );
  }

  Widget _buildIconRow({
    required String label,
    required IconData icon,
    required Color color,
    required int value,
    required ValueChanged<int> onChanged,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (index) {
        final filled = index < value;
        return IconButton(
          padding: EdgeInsets.zero,
          iconSize: 28,
          tooltip: '$label: ${index + 1} of 5',
          icon: Icon(
            icon,
            color: filled ? color: color.withValues(alpha: 0.25),
          ),
          // Tapping the current rating again clears it
          onPressed: () => onChanged(index + 1 == value ? 0 : index + 1),
        );
      }),
    );
  }

  Future<void> _fetchCover() async{
    if(_titleController.text.trim().isEmpty || _authorController.text.trim().isEmpty){
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add a title and an author to find covers')),
      );
      return;
    }

    setState(() => _isFetchingCover = true);

    try{
      final covers = await BookCoverService.findCovers(_titleController.text, _authorController.text);
      if(!mounted) return;
      setState(() => _isFetchingCover = false);
      if(covers.isEmpty){
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No cover found for this title and author')),
        );
        return;
      }
      final chosen = await _chooseCover(covers);
      // Closing the box without choosing keeps the cover there was
      if(chosen != null && mounted) setState(() => _coverPath = chosen);
    }catch (e){
      if(!mounted) return;
      setState(() => _isFetchingCover = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cover search failed: $e')),
      );
    }
  }

  Future<void> _useOwnPicture() async {
    setState(() => _isAddingPicture = true);
    try {
      final picture = await widget.pickPicture();
      if (picture == null) return;
      final address = await PictureStore.shared!.add(picture);
      if (mounted) setState(() => _coverPath = address);
    } catch (e) {
      debugPrint('Could not add the picture: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("That picture couldn't be opened. Try another one.")),
        );
      }
    } finally {
      if (mounted) setState(() => _isAddingPicture = false);
    }
  }

  Future<String?> _chooseCover(List<String> covers) => showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Choose a cover'),
      scrollable: true,
      content: SizedBox(
        width: 460,
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 16,
          runSpacing: 16,
          children: [
            for (final (i, url) in covers.indexed)
              Semantics(
                button: true,
                label: 'Cover ${i + 1} of ${covers.length}',
                child: InkWell(
                  key: ValueKey(url),
                  onTap: () => Navigator.pop(context, url),
                  child: Container(
                    width: 100,
                    height: 150,
                    color: context.colors.soft,
                    child: Image.network(
                      url,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      errorBuilder: (context, error, stackTrace) =>
                          const Icon(Icons.broken_image_outlined),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );

  Future<void> _saveBook() async{
    final title = _titleController.text.trim();
    final author = _authorController.text.trim();
    if(title.isEmpty || author.isEmpty){
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add a title and an author')),
      );
      return;
    }

    final book = _formBook;
    // Stops a second click from adding the book twice
    setState(() => _isSaving = true);
    try {
      if(widget.bookToEdit != null){
        await _library.updateBook(book);
      }else {
        await _library.insertBook(book);
      }
    } catch (_) {
      if(mounted) setState(() => _isSaving = false);
      rethrow;
    }

    if(mounted){
      Navigator.pop(context);
    }
  }

  Future<void> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text("What you've changed on this page hasn't been saved."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: context.colors.danger),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.pop(context);
  }

  Future<void> _confirmDelete() async{
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this book?'),
        content: Text('This removes ${widget.bookToEdit!.title} and everything you wrote about it.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: context.colors.danger),
           child: const Text('Delete'),
         ),
       ],
      ),
    );

    if(confirmed != true || !mounted) return;
    // Undo has to work after this page is gone
    final messenger = ScaffoldMessenger.of(context);
    final library = _library;
    final deleted = await library.deleteBook(widget.bookToEdit!.id!);
    if(mounted){
      Navigator.pop(context);
    }
    if(deleted == null) return;

    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text('Deleted ${deleted.title}'),
        duration: const Duration(seconds: 10),
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              await library.updateBook(deleted);
            } catch (e) {
              messenger.showSnackBar(
                SnackBar(content: Text('Could not bring the book back: $e')),
              );
            }
          },
        ),
      ),
    );
  }
}
