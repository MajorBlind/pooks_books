import 'book.dart';

// The names are saved, so don't rename them
enum BookSort {
  added('Date added'),
  title('Title'),
  author('Author'),
  rating('Rating'),
  finished('Date finished');

  final String label;

  const BookSort(this.label);

  // Books without a rating or date go last, and ties keep the order they had
  List<Book> apply(List<Book> books) {
    int text(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    int highestFirst<T extends Comparable<Object>>(T? a, T? b) {
      if (a == null || b == null) return (a == null ? 1 : 0) - (b == null ? 1 : 0);
      return b.compareTo(a);
    }

    int compare(Book a, Book b) => switch (this) {
      added => 0,
      title => text(a.title, b.title),
      author => text(a.author, b.author),
      rating => highestFirst<num>(a.rating, b.rating),
      finished => highestFirst<DateTime>(a.finishDate, b.finishDate),
    };
    final sorted = books.indexed.toList()
      ..sort((a, b) {
        final order = compare(a.$2, b.$2);
        return order == 0 ? a.$1 - b.$1 : order;
      });
    return [for (final (_, book) in sorted) book];
  }
}

class BookFilter {
  final String? author;
  final String? series;
  final String? feeling;
  final int? minRating;

  const BookFilter({this.author, this.series, this.feeling, this.minRating});

  bool get isEmpty =>
      author == null && series == null && feeling == null && minRating == null;

  // Capitals and stray spaces don't make a different author or feeling
  static String _key(String text) => text.trim().toLowerCase();

  bool matches(Book book) {
    bool same(String? wanted, String? value) =>
        wanted == null || (value != null && _key(wanted) == _key(value));
    return same(author, book.author) &&
        same(series, book.series) &&
        (feeling == null || book.feelings.any((f) => same(feeling, f))) &&
        (minRating == null || (book.rating ?? 0) >= minRating!);
  }

  // Each different value once, in alphabetical order
  static List<String> choices(Iterable<String?> values) {
    final found = <String, String>{};
    for (final value in values) {
      if (value == null || value.trim().isEmpty) continue;
      found.putIfAbsent(_key(value), () => value.trim());
    }
    final keys = found.keys.toList()..sort();
    return [for (final key in keys) found[key]!];
  }
}
