import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../services/mac_window.dart';
import '../theme.dart';

// Asks before the app quits while a form holds unsaved changes. The macOS
// window turns closing into quitting, so this covers both.
class ExitGuard extends StatefulWidget {
  final Widget child;

  const ExitGuard({super.key, required this.child});

  // Each open form adds a function that names its book while it has unsaved
  // changes, and returns null otherwise
  static final forms = <String? Function()>{};

  @override
  State<ExitGuard> createState() => _ExitGuardState();
}

class _ExitGuardState extends State<ExitGuard> {
  late final AppLifecycleListener _lifecycle;
  bool _isAsking = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onExitRequested: _onExitRequested);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<AppExitResponse> _onExitRequested() async {
    // The first question is still open and decides what happens
    if (_isAsking) return AppExitResponse.cancel;
    final unsaved = [for (final form in ExitGuard.forms) ?form()];
    if (unsaved.isEmpty) return AppExitResponse.exit;

    _isAsking = true;
    try {
      MacWindow.setAskingToQuit(true);
      final quit = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Quit without saving?'),
          content: Text("Your changes to ${unsaved.join(' and ')} haven't been saved."),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep editing'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              style: TextButton.styleFrom(foregroundColor: context.colors.danger),
              child: const Text('Quit'),
            ),
          ],
        ),
      );
      return quit == true ? AppExitResponse.exit : AppExitResponse.cancel;
    } finally {
      _isAsking = false;
      // Arrives before the answer does, so choosing to quit still works
      MacWindow.setAskingToQuit(false);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
