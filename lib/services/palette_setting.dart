import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';

// A choice of colors, remembered on this device
class PaletteSetting {
  static final app = PaletteSetting._('appPalette');
  static final logo = PaletteSetting._('logoPalette');

  final String _key;
  final ValueNotifier<AppPalette> current = ValueNotifier(AppPalette.rose);

  PaletteSetting._(this._key);

  Future<void> load() async {
    try {
      final name = (await SharedPreferences.getInstance()).getString(_key);
      current.value = AppPalette.values.asNameMap()[name] ?? AppPalette.rose;
    } catch (e) {
      debugPrint('Could not read the chosen colors: $e');
    }
  }

  Future<void> choose(AppPalette palette) async {
    current.value = palette;
    try {
      await (await SharedPreferences.getInstance()).setString(_key, palette.name);
    } catch (e) {
      debugPrint('Could not save the chosen colors: $e');
    }
  }
}
