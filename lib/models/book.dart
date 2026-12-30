import 'dart:convert';

import 'cover_color.dart';
import 'series.dart';

enum ReadingStatus {wantToRead, reading, read}

class Book{
  final int? id;
  final String title;
  final String author;
  final String? series;
  // Where the book comes in its series, such as 2, or 2.5 for one in between
  final double? seriesNumber;
  final ReadingStatus status;
  final DateTime? startDate;
  final DateTime? finishDate;
  final double? rating;
  final int? spiceRating;
  final String? notes;
  final String? summary;
  final String? coverPath;
  // Null means a color is picked from the title and author
  final CoverColor? coverColor;
  final List<String> characters;
  final List<String> feelings;
  final bool? wouldRecommend;
  final String? quote;
  
  Book({
    this.id,
    required this.title,
    required this.author,
    this.series,
    this.seriesNumber,
    this.status = ReadingStatus.wantToRead,
    this.startDate,
    this.finishDate,
    this.rating,
    this.spiceRating,
    this.notes,
    this.summary,
    this.coverPath,
    this.coverColor,
    this.characters = const[],
    this.feelings = const[],
    this.wouldRecommend,
    this.quote,
  });

  // Capitals and stray spaces don't make a different series
  String? get seriesKey {
    final key = series?.trim().toLowerCase() ?? '';
    return key.isEmpty ? null : key;
  }

  // Such as "Dune, book 2"
  String? get seriesLabel => seriesKey == null
    ? null
    : seriesNumber == null
    ? series
    : '$series, book ${bookNumber(seriesNumber!)}';

  Map<String, dynamic> toMap(){
    return{
      'id': id,
      'title': title,
      'author': author,
      'series': seriesKey == null || seriesNumber == null
        ? series
        : '${series!.trim()} #${bookNumber(seriesNumber!)}',
      'status': status.name,
      'startDate': startDate?.toIso8601String(),
      'finishDate': finishDate?.toIso8601String(),
      'rating': rating,
      'spiceRating': spiceRating,
      'notes': notes,
      'summary': summary,
      'coverPath': coverColor == null
        ? coverPath
        : '${coverPath ?? ''}$_colorMark${coverColor!.name}',
      'characters': jsonEncode(characters),
      'feelings': jsonEncode(feelings),
      'wouldRecommend': wouldRecommend == null ? null: (wouldRecommend! ? 1 : 0),
      'quote': quote,
    };
  }

  // The chosen color is saved at the end of the cover's address, in the part
  // after # that is never sent to websites. This way it syncs without changing
  // the online database, and older versions of the app still show the cover.
  static const _colorMark = '#pooks-color=';

  factory Book.fromMap(Map<String, dynamic> map){
    final saved = (map['coverPath'] as String?)?.split(_colorMark);
    final path = saved?.first;
    final color = saved != null && saved.length > 1 ? saved.last : null;
    final (series, seriesNumber) = readSeries(map['series'] as String?);
    return Book(
      id: map['id'] as int?,
      title: map['title'] as String,
      author: map['author'] as String,
      series: series,
      seriesNumber: seriesNumber,
      status: ReadingStatus.values.byName(map['status'] as String),
      startDate: map['startDate'] != null
        ? DateTime.parse(map['startDate'] as String)
        : null,
      finishDate: map['finishDate'] != null
        ? DateTime.parse(map['finishDate'] as String)
        : null,
      rating: map['rating'] as double?,
      spiceRating: map['spiceRating'] as int?,
      notes: map['notes'] as String?,
      summary: map['summary'] as String?,
      coverPath: path == null || path.isEmpty ? null : path,
      coverColor: CoverColor.values.asNameMap()[color],
      characters: map['characters'] != null
        ? List<String>.from(jsonDecode(map['characters'] as String))
        : [],
      feelings: map['feelings'] != null
        ? List<String>.from(jsonDecode(map['feelings'] as String))
        : [],
      wouldRecommend: map['wouldRecommend'] == null
        ? null: map['wouldRecommend'] == 1,
      quote: map['quote'] as String?,
    );
  }
}
