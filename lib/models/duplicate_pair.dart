import 'book.dart';
import 'series.dart';

enum DuplicateChoice { combineKeepingHere, combineKeepingOnline, keepBoth }

// The same title and author, added separately on this device and another one
class DuplicatePair {
  final Book here;
  final Book online;
  // When each was last edited, to notice changes made before the user decides
  final int hereEdited;
  final int onlineEdited;

  const DuplicatePair({
    required this.here,
    required this.online,
    required this.hereEdited,
    required this.onlineEdited,
  });

  // Ignores capitals, extra spaces and the style of apostrophe
  static String matchKey(Book book) =>
      '${_simplify(book.title)}\n${_simplify(book.author)}';

  static String _simplify(String text) => text
      .trim()
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'\s+'), ' ');

  // Details that can hold only one value and are filled in differently
  List<({String label, String here, String online})> get differences => [
    for (final (label, a, b) in [
      ('Series', _filled(here.series), _filled(online.series)),
      ('Book #', _number(here), _number(online)),
      ('Status', _status(here.status), _status(online.status)),
      ('Started', _date(here.startDate), _date(online.startDate)),
      ('Finished', _date(here.finishDate), _date(online.finishDate)),
      ('Rating', _score(here.rating), _score(online.rating)),
      ('Spice', _score(here.spiceRating), _score(online.spiceRating)),
      (
        'Recommend',
        _recommend(here.wouldRecommend),
        _recommend(online.wouldRecommend),
      ),
    ])
      if (a != null && b != null && a != b) (label: label, here: a, online: b),
    if (_filled(here.coverPath) != null &&
        _filled(online.coverPath) != null &&
        here.coverPath != online.coverPath)
      (label: 'Cover', here: 'its picture', online: 'its picture'),
  ];

  // One book with everything from both. Gaps are filled from the other copy,
  // and differing written text is kept in full, one after the other.
  Book combine({required bool keepHere}) {
    final (first, second) = keepHere ? (here, online) : (online, here);
    // A number only means something in its own series
    final sameSeries =
        first.seriesKey == null || first.seriesKey == second.seriesKey;
    return Book(
      id: online.id,
      title: first.title,
      author: first.author,
      series: _filled(first.series) ?? second.series,
      seriesNumber: first.seriesNumber ?? (sameSeries ? second.seriesNumber : null),
      status: first.status,
      startDate: first.startDate ?? second.startDate,
      finishDate: first.finishDate ?? second.finishDate,
      rating: first.rating ?? second.rating,
      spiceRating: first.spiceRating ?? second.spiceRating,
      notes: _join(first.notes, second.notes),
      summary: _join(first.summary, second.summary),
      quote: _join(first.quote, second.quote),
      coverPath: _filled(first.coverPath) ?? second.coverPath,
      coverColor: first.coverColor ?? second.coverColor,
      characters: {...first.characters, ...second.characters}.toList(),
      feelings: {...first.feelings, ...second.feelings}.toList(),
      wouldRecommend: first.wouldRecommend ?? second.wouldRecommend,
    );
  }

  static String? _filled(String? text) =>
      text == null || text.trim().isEmpty ? null : text.trim();

  static String? _join(String? first, String? second) {
    final a = _filled(first), b = _filled(second);
    if (a == null) return b;
    if (b == null || a.contains(b)) return a;
    return b.contains(a) ? b : '$a\n\n$b';
  }

  static String _status(ReadingStatus status) => switch (status) {
    ReadingStatus.wantToRead => 'Want To Read',
    ReadingStatus.reading => 'Reading',
    ReadingStatus.read => 'Read',
  };

  static String? _date(DateTime? date) =>
      date == null ? null : '${date.month}/${date.day}/${date.year}';

  static String? _number(Book book) =>
      book.seriesNumber == null ? null : bookNumber(book.seriesNumber!);

  static String? _score(num? score) => score == null ? null : '${score.toInt()}/5';

  // "Maybe" is also what an unanswered question is saved as
  static String? _recommend(bool? answer) => switch (answer) {
    true => 'Yes',
    false => 'Not Really',
    null => null,
  };
}
