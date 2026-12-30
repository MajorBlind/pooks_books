import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:auto_updater/auto_updater.dart';
import 'screens/home_screen.dart';
import 'services/auto_backup.dart';
import 'services/auto_sync.dart';
import 'services/palette_setting.dart';
import 'services/picture_store.dart';
import 'theme.dart';
import 'widgets/app_logo.dart';
import 'widgets/exit_guard.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // First, so the app doesn't open in one color and change to another
  await PaletteSetting.app.load();
  await PaletteSetting.logo.load();
  await ModeSetting.load();
  await PictureStore.open();
  runApp(const PooksBooksApp());
  matchDockIconToLogo();
  matchWindowToMode();
  _startAutoUpdater();
  AutoSync.instance.start();
  AutoBackup.instance.start();
}

// Runs after the app has launched so an updater failure can't block startup
Future<void> _startAutoUpdater() async {
  if (!Platform.isMacOS && !Platform.isWindows) return;

  try {
    await autoUpdater.setFeedURL(
      'https://raw.githubusercontent.com/MajorBlind/pooks_books/main/appcast.xml',
    );
    await autoUpdater.checkForUpdates();
    await autoUpdater.setScheduledCheckInterval(86400);
  } catch (e) {
    debugPrint('Auto-updater failed to start: $e');
  }
}

class PooksBooksApp extends StatelessWidget {
  const PooksBooksApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([PaletteSetting.app.current, ModeSetting.current]),
      builder: (context, home) => MaterialApp(
        title: "Pooks' Books",
        theme: buildTheme(PaletteSetting.app.current.value),
        darkTheme: buildTheme(PaletteSetting.app.current.value, Brightness.dark),
        themeMode: ModeSetting.current.value,
        home: home,
      ),
      child: const ExitGuard(child: HomeScreen()),
    );
  }
}
