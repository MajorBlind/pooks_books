import 'book.dart';

// A series and a book's place in it are saved together, like "Dune #2". This
// way the number syncs without changing the online database, and older versions
// of the app still show something sensible.
final _numbered = RegExp(r'^(.*[^\s,])\s*,?\s*#\s*(\d{1,3}(?:\.\d{1,2})?)$');

(String?, double?) readSeries(String? saved) {
  final text = saved?.trim() ?? '';
  if (text.isEmpty) return (null, null);
  final match = _numbered.firstMatch(text);
  if (match == null) return (text, null);
  return (match[1]!, double.parse(match[2]!));
}

// 2.0 is shown as 2, and 2.5 stays as it is
String bookNumber(double number) =>
    number == number.roundToDouble() ? '${number.toInt()}' : '$number';

// Puts books of the same series side by side in their order, where the first of
// them would have been. Unnumbered ones follow the numbered ones.
List<Book> keepSeriesTogether(List<Book> books) {
  final series = <String, List<Book>>{};
  for (final book in books) {
    if (book.seriesKey case final key?) (series[key] ??= []).add(book);
  }
  return [
    for (final book in books)
      if (book.seriesKey case final key?)
        // Empty once the series has been placed
        ...inSeriesOrder(series.remove(key) ?? const [])
      else
        book,
  ];
}

List<Book> inSeriesOrder(List<Book> books) {
  final sorted = books.indexed.toList()
    ..sort((a, b) {
      final first = a.$2.seriesNumber ?? double.infinity;
      final order = first.compareTo(b.$2.seriesNumber ?? double.infinity);
      return order == 0 ? a.$1 - b.$1 : order;
    });
  return [for (final (_, book) in sorted) book];
}

// The series with at least two of these books, which get a label on the shelf
Set<String> sharedSeries(List<Book> books) {
  final seen = <String>{};
  return {
    for (final book in books)
      if (book.seriesKey case final key? when !seen.add(key)) key,
  };
}
