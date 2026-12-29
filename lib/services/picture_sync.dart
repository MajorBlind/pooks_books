import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../database/database_helper.dart';
import 'account_service.dart';
import 'picture_store.dart';

const _bucket = 'covers';
const _pageSize = 1000;

// Copies the user's own pictures to and from their private online folder.
// Runs after the books have synced. See supabase/migrations.
class PictureSync {
  final DatabaseHelper _library;
  final SupabaseClient _client;
  final PictureStore _pictures;

  // What's known to be online, read once each time the app runs
  String? _userId;
  Set<String>? _online;

  PictureSync(this._library, this._client, this._pictures);

  Future<void> sync(String userId, {DateTime? now}) async {
    if (_userId != userId) _online = null;
    _userId = userId;

    final used = {
      for (final book in await _library.getAllBooks())
        ?PictureStore.nameOf(book.coverPath),
    };
    final here = (await _pictures.names()).toSet();
    if (used.isEmpty && here.isEmpty) return;

    final online = _online ??= await _readOnline(userId, used, now ?? DateTime.now());
    for (final name in used.intersection(here).difference(online)) {
      await _upload(userId, name);
      online.add(name);
    }

    var arrived = false;
    for (final name in used.difference(here)) {
      // It may not be online yet, if the other computer is still sending it
      final bytes = await _download(userId, name);
      if (bytes == null) continue;
      await _pictures.save(name, bytes);
      online.add(name);
      arrived = true;
    }
    if (arrived) _library.revision.value++;
    await _pictures.removeUnused(used, now: now);
  }

  // Also removes pictures that no book has used for a while. The wait gives
  // other computers time to send the book that goes with a new picture.
  Future<Set<String>> _readOnline(String userId, Set<String> used, DateTime now) async {
    final files = await _list(_client, userId);
    final oldest = now.subtract(const Duration(days: 7));
    final unused = [
      for (final file in files)
        if (!used.contains(file.name) &&
            (DateTime.tryParse(file.createdAt ?? '')?.isBefore(oldest) ?? false))
          file.name,
    ];
    await _remove(_client, userId, unused);
    return {for (final file in files) file.name}..removeAll(unused);
  }

  Future<void> _upload(String userId, String name) async {
    final bytes = await _pictures.file(name).readAsBytes();
    await runRequest(() async {
      try {
        await _client.storage.from(_bucket).uploadBinary(
          '$userId/$name',
          bytes,
          fileOptions: const FileOptions(contentType: 'image/jpeg'),
        );
      } on StorageException catch (e) {
        // Already there, which is fine because pictures never change
        if (e.statusCode != '409' && e.error != 'Duplicate') rethrow;
      }
    });
  }

  Future<Uint8List?> _download(String userId, String name) => runRequest(() async {
    try {
      return await _client.storage.from(_bucket).download('$userId/$name');
    } on StorageException catch (e) {
      if (_isMissing(e)) return null;
      rethrow;
    }
  });

  // For deleting an account: its pictures don't go away with it
  static Future<void> removeAll(SupabaseClient client, String userId) async {
    final files = await _list(client, userId);
    await _remove(client, userId, [for (final file in files) file.name]);
  }

  static bool _isMissing(StorageException e) =>
      e.statusCode == '404' || e.message.toLowerCase().contains('not found');

  static Future<List<FileObject>> _list(SupabaseClient client, String userId) async {
    final files = <FileObject>[];
    while (true) {
      final page = await runRequest(() async {
        try {
          return await client.storage.from(_bucket).list(
            path: userId,
            searchOptions: SearchOptions(limit: _pageSize, offset: files.length),
          );
        } on StorageException catch (e) {
          // The bucket hasn't been set up, so nothing can be in it
          if (_isMissing(e)) return const <FileObject>[];
          rethrow;
        }
      });
      files.addAll(page);
      if (page.length < _pageSize) return files;
    }
  }

  static Future<void> _remove(
    SupabaseClient client,
    String userId,
    List<String> names,
  ) async {
    for (var i = 0; i < names.length; i += _pageSize) {
      final paths = [for (final name in names.skip(i).take(_pageSize)) '$userId/$name'];
      await runRequest(() => client.storage.from(_bucket).remove(paths));
    }
  }
}
