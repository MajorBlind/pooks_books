import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';
import 'mac_window.dart';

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

// Light, dark or the same as the computer, remembered on this device
class ModeSetting {
  static const _key = 'themeMode';
  static final current = ValueNotifier(ThemeMode.system);

  static Future<void> load() async {
    try {
      final name = (await SharedPreferences.getInstance()).getString(_key);
      current.value = ThemeMode.values.asNameMap()[name] ?? ThemeMode.system;
    } catch (e) {
      debugPrint('Could not read light or dark: $e');
    }
  }

  static Future<void> choose(ThemeMode mode) async {
    current.value = mode;
    try {
      await (await SharedPreferences.getInstance()).setString(_key, mode.name);
    } catch (e) {
      debugPrint('Could not save light or dark: $e');
    }
  }
}

// Keeps the Mac's title bar and menus in the same mode as the app
void matchWindowToMode() {
  void update() => MacWindow.setAppearance(ModeSetting.current.value.name);
  ModeSetting.current.addListener(update);
  update();
}
