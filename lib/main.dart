import 'dart:io';
import 'package:flutter/material.dart';
import 'package:auto_updater/auto_updater.dart';
import 'screens/home_screen.dart';
import 'services/auto_sync.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PooksBooksApp());
  _startAutoUpdater();
  AutoSync.instance.start();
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
    return MaterialApp(
      title: 'pooks_books',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.pink.shade200),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}
