import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

// A book with the user's own picture has this in its cover address, followed
// by the picture's file name. Older versions show the drawn cover instead.
const _scheme = 'pooks-picture:';
const _longestSide = 900;

// Pictures the user has added as covers, kept as files next to the library.
// A picture never changes: a new one gets a new name.
class PictureStore {
  // Null until the app has opened it, and in tests that don't need it
  static PictureStore? shared;

  final Directory folder;

  PictureStore(this.folder);

  static Future<void> open() async {
    try {
      final support = await getApplicationSupportDirectory();
      shared = PictureStore(Directory(join(support.path, 'pictures')));
    } catch (e) {
      debugPrint('Pictures could not be opened: $e');
    }
  }

  static String addressOf(String name) => '$_scheme$name';

  // Null unless the address is one of the user's own pictures. Names come from
  // the server too, so only accept ones that can't point to another folder.
  static String? nameOf(String? address) {
    if (address == null || !address.startsWith(_scheme)) return null;
    final name = address.substring(_scheme.length);
    return isName(name) ? name : null;
  }

  static bool isName(String name) =>
      RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.jpg$').hasMatch(name);

  File file(String name) => File(join(folder.path, name));

  // Saves a smaller copy and returns its address
  Future<String> add(Uint8List picture) async {
    final small = await shrinkPicture(picture);
    final name = '${const Uuid().v4()}.jpg';
    await save(name, small);
    return addressOf(name);
  }

  // Written under another name first, so a half-written picture is never used
  Future<void> save(String name, Uint8List bytes) async {
    await folder.create(recursive: true);
    final partial = File('${file(name).path}.part');
    await partial.writeAsBytes(bytes, flush: true);
    await partial.rename(file(name).path);
  }

  Future<List<String>> names() async {
    if (!await folder.exists()) return [];
    return [
      await for (final item in folder.list())
        if (item is File && isName(basename(item.path))) basename(item.path),
    ];
  }

  // Keeps recent ones, which may belong to an unsaved form or a book whose
  // deletion could still be undone
  Future<void> removeUnused(Set<String> used, {DateTime? now}) async {
    final oldest = (now ?? DateTime.now()).subtract(const Duration(days: 14));
    for (final name in await names()) {
      if (used.contains(name)) continue;
      if ((await file(name).lastModified()).isBefore(oldest)) {
        await file(name).delete();
      }
    }
  }
}

// The picture for a cover address, or null when there's nothing to show
ImageProvider? coverImage(String? address) {
  if (address == null) return null;
  if (!address.startsWith(_scheme)) return NetworkImage(address);
  final name = PictureStore.nameOf(address);
  final file = name == null ? null : PictureStore.shared?.file(name);
  // It may not have arrived from the user's other computer yet
  return file != null && file.existsSync() ? FileImage(file) : null;
}

// Turns any picture the system can read into a small JPEG
Future<Uint8List> shrinkPicture(Uint8List picture) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(picture);
  final codec = await ui.instantiateImageCodecWithSize(
    buffer,
    getTargetSize: (width, height) {
      final scale = min(1.0, _longestSide / max(width, height));
      return ui.TargetImageSize(
        width: max(1, (width * scale).round()),
        height: max(1, (height * scale).round()),
      );
    },
  );
  final source = (await codec.getNextFrame()).image;
  codec.dispose();

  // JPEG has no transparency, so put the picture on white
  final size = ui.Size(source.width.toDouble(), source.height.toDouble());
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawRect(ui.Offset.zero & size, ui.Paint()..color = const ui.Color(0xFFFFFFFF))
    ..drawImage(source, ui.Offset.zero, ui.Paint());
  final drawing = recorder.endRecording();
  final flat = await drawing.toImage(source.width, source.height);
  final pixels = (await flat.toByteData())!;
  final (width, height) = (flat.width, flat.height);
  source.dispose();
  drawing.dispose();
  flat.dispose();
  return compute(_encode, (pixels.buffer, width, height));
}

Uint8List _encode((ByteBuffer, int, int) picture) {
  final (pixels, width, height) = picture;
  return img.encodeJpg(
    img.Image.fromBytes(width: width, height: height, bytes: pixels, numChannels: 4),
    quality: 85,
  );
}
