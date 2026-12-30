import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

// Talks to macos/Runner/MainFlutterWindow.swift. Does nothing elsewhere.
class MacWindow {
  static const _channel = MethodChannel('pooks_books/window');

  // Makes the window show itself and hold off quitting while the app asks
  static Future<void> setAskingToQuit(bool isAsking) =>
      _send('setAskingToQuit', isAsking);

  // Lasts until the app closes. Null brings back the usual icon.
  static Future<void> setDockIcon(Uint8List? png) => _send('setDockIcon', png);

  // The title bar: light, dark or system
  static Future<void> setAppearance(String mode) => _send('setAppearance', mode);

  static Future<void> _send(String method, Object? value) async {
    if (!Platform.isMacOS) return;
    try {
      await _channel.invokeMethod<void>(method, value);
    } catch (e) {
      debugPrint('Could not reach the window: $e');
    }
  }
}
