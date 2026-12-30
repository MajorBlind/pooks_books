import 'dart:convert';
import 'dart:typed_data';

import '../models/book.dart';
import '../models/series.dart';

const _columns = [
  'Title', 'Author', 'Series', 'Book #', 'Status', 'Started', 'Finished',
  'Rating', 'Spice', 'Would recommend', 'Feelings', 'Characters', 'Quote',
  'Plot', 'Thoughts',
];

// A CSV file, which Numbers, Excel and Google Sheets all open
Uint8List librarySpreadsheet(List<Book> books) {
  final rows = [
    _columns,
    for (final book in books)
      [
        _text(book.title),
        _text(book.author),
        _text(book.series),
        book.seriesNumber == null ? '' : bookNumber(book.seriesNumber!),
        switch (book.status) {
          ReadingStatus.wantToRead => 'Want to read',
          ReadingStatus.reading => 'Reading',
          ReadingStatus.read => 'Read',
        },
        _date(book.startDate),
        _date(book.finishDate),
        '${book.rating?.toInt() ?? ''}',
        '${book.spiceRating ?? ''}',
        switch (book.wouldRecommend) {
          true => 'Yes',
          false => 'Not really',
          null => '',
        },
        _text(book.feelings.join(', ')),
        _text(book.characters.join(', ')),
        _text(book.quote),
        _text(book.summary),
        _text(book.notes),
      ],
  ];
  final csv = rows.map((row) => row.map(_quoted).join(',')).join('\r\n');
  // Excel needs the mark at the start to show accents and curly quotes
  return utf8.encode('\uFEFF$csv\r\n');
}

String _date(DateTime? date) =>
    date == null ? '' : date.toIso8601String().substring(0, 10);

// Spreadsheets would run text that starts like this as a formula
String _text(String? text) =>
    text != null && text.startsWith(RegExp(r'[=+\-@\t\r]')) ? "'$text" : text ?? '';

String _quoted(String cell) => cell.contains(RegExp('[",\r\n]'))
    ? '"${cell.replaceAll('"', '""')}"'
    : cell;
