import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';

import '../database/database_helper.dart';
import '../models/book.dart';
import 'picture_store.dart';

const _format = 'pooks-books-backup';
// Goes up if a later app writes something this one couldn't read properly
const _version = 1;
const _listName = 'library.json';
const _pictureFolder = 'pictures/';
// The online library refuses bigger pictures. The app's own are far smaller.
const _biggestPicture = 2 * 1024 * 1024;

// A problem with a file, described for the user
class BackupError implements Exception {
  final String message;

  const BackupError(this.message);

  @override
  String toString() => message;
}

// A backup that's ready to be saved
typedef NewBackup = ({
  Uint8List bytes,
  int books,
  // How many of the user's own pictures aren't on this computer yet
  int missingPictures,
  // The same for two backups that hold the same things
  String contents,
});

// Everything read from a backup file
class LibraryBackup {
  final DateTime created;
  final LibraryCopy library;
  final Map<String, Uint8List> pictures;

  const LibraryBackup(this.created, this.library, this.pictures);

  static Future<NewBackup> create(
    DatabaseHelper library,
    PictureStore? store, {
    DateTime? now,
  }) async {
    final copy = await library.copyForBackup();
    final names = {
      for (final book in copy.books) ?PictureStore.nameOf(_coverOf(book)),
    };
    final pictures = <String, Uint8List>{};
    for (final name in names) {
      final file = store?.file(name);
      if (file != null && await file.exists()) {
        pictures[name] = await file.readAsBytes();
      }
    }
    final saved = {
      'books': copy.books,
      'goals': [
        for (final (:year, :goal, :updatedAt) in copy.goals)
          {'year': year, 'goal': goal, 'updatedAt': updatedAt},
      ],
    };
    final list = jsonEncode({
      'format': _format,
      'version': _version,
      'created': (now ?? DateTime.now()).toUtc().toIso8601String(),
      ...saved,
    });
    // A picture never changes, so its name is enough
    final everything = utf8.encode(jsonEncode([saved, ...pictures.keys]));
    return (
      bytes: await compute(_pack, (list, pictures)),
      books: copy.books.length,
      missingPictures: names.length - pictures.length,
      contents: '${everything.length}-${getCrc32(everything)}',
    );
  }

  // Throws a BackupError unless the whole file can be read
  static Future<LibraryBackup> read(Uint8List bytes) async {
    final Map<String, Uint8List> files;
    try {
      files = await compute(_unpack, bytes);
    } catch (_) {
      throw const BackupError(
        "This file couldn't be read. It may be damaged, or not a backup.",
      );
    }
    final list = files[_listName];
    if (list == null) throw _notABackup;
    try {
      final data = jsonDecode(utf8.decode(list));
      if (data is! Map || data['format'] != _format) throw _notABackup;
      if ((data['version'] as int) > _version) {
        throw const BackupError(
          "This backup was made by a newer version of Pooks' Books. "
          'Update the app, then try again.',
        );
      }
      // By ID, in case the list was changed by hand and repeats a book
      final books = <String, Map<String, Object?>>{};
      for (final row in data['books'] as List) {
        final book = _checkedBook(Map<String, Object?>.from(row as Map));
        books[book['uuid'] as String] = book;
      }
      return LibraryBackup(
        DateTime.parse(data['created'] as String).toLocal(),
        (
          books: books.values.toList(),
          goals: [
            for (final row in data['goals'] as List)
              if ((row['goal'] as int) > 0)
                (
                  year: row['year'] as int,
                  goal: row['goal'] as int,
                  updatedAt: row['updatedAt'] as int,
                ),
          ],
        ),
        {
          for (final MapEntry(key: path, value: picture) in files.entries)
            if (path.startsWith(_pictureFolder) &&
                PictureStore.isName(path.substring(_pictureFolder.length)) &&
                _isPicture(picture))
              path.substring(_pictureFolder.length): picture,
        },
      );
    } on BackupError {
      rethrow;
    } catch (_) {
      throw const BackupError(
        'This backup is damaged, so nothing was changed.',
      );
    }
  }

  // Adds what's missing here and leaves everything else as it is
  Future<RestoreCount> restoreTo(
    DatabaseHelper library,
    PictureStore? store, {
    required bool onlineIsKnown,
  }) async {
    final preview = await library.restore(this.library, preview: true);
    if (store != null) {
      // Pictures come first, so a restored book is never without its own
      final wanted = {
        ...preview.covers.map(PictureStore.nameOf),
        for (final book in await library.getAllBooks())
          PictureStore.nameOf(book.coverPath),
      };
      final here = await store.names();
      for (final MapEntry(key: name, value: picture) in pictures.entries) {
        if (wanted.contains(name) && !here.contains(name)) {
          await store.save(name, picture);
        }
      }
    }
    return library.restore(this.library, onlineIsKnown: onlineIsKnown);
  }

  static const _notABackup = BackupError("This isn't a Pooks' Books backup.");

  static String? _coverOf(Map<String, Object?> book) =>
      Book.fromMap(book).coverPath;

  static final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

  // Keeps only what a book is known to hold, and fails if any of it is wrong
  static Map<String, Object?> _checkedBook(Map<String, Object?> row) {
    final uuid = row['uuid'] as String;
    if (!_uuid.hasMatch(uuid)) throw const FormatException('Not an ID');
    final book = Book.fromMap({
      ...row,
      'rating': (row['rating'] as num?)?.toDouble(),
    });
    return {
      ...book.toMap()..remove('id'),
      'uuid': uuid,
      'updatedAt': row['updatedAt'] as int,
    };
  }

  static bool _isPicture(Uint8List bytes) =>
      bytes.length > 3 &&
      bytes.length <= _biggestPicture &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF;
}

Uint8List _pack((String, Map<String, Uint8List>) contents) {
  final (list, pictures) = contents;
  final archive = Archive()..add(ArchiveFile.bytes(_listName, utf8.encode(list)));
  for (final MapEntry(key: name, value: picture) in pictures.entries) {
    // Pictures are already compressed
    archive.add(
      ArchiveFile.noCompress('$_pictureFolder$name', picture.length, picture),
    );
  }
  return ZipEncoder().encodeBytes(archive);
}

// Checks every file against the checksum saved with it
Map<String, Uint8List> _unpack(Uint8List bytes) => {
  for (final file in ZipDecoder().decodeBytes(bytes, verify: true))
    if (file.isFile) file.name: Uint8List.fromList(file.content),
};

// Written under another name first, so a failure can't ruin an older backup
// that's being replaced
Future<void> writeWhole(String path, Uint8List bytes) async {
  final partial = File('$path.part');
  try {
    await partial.writeAsBytes(bytes, flush: true);
    await partial.rename(path);
  } catch (_) {
    if (await partial.exists()) await partial.delete();
    rethrow;
  }
}
