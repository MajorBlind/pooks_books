import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../theme.dart';

bool get _isApple =>
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.iOS;

// Cmd and a letter on a Mac, Ctrl and a letter elsewhere
SingleActivator commandKey(LogicalKeyboardKey key) => SingleActivator(
  key,
  meta: _isApple,
  control: !_isApple,
  includeRepeats: false,
);

// Shows a shortcut beside whatever it does. Left out on phones and tablets.
class ShortcutHint extends StatelessWidget {
  final String keys;

  // For Cmd or Ctrl and a letter
  ShortcutHint.command(String letter, {super.key})
    : keys = _isApple ? '⌘$letter' : 'Ctrl+$letter';

  const ShortcutHint.escape({super.key}) : keys = 'Esc';

  static bool get isShown => switch (defaultTargetPlatform) {
    TargetPlatform.macOS || TargetPlatform.windows || TargetPlatform.linux => true,
    _ => false,
  };

  @override
  Widget build(BuildContext context) {
    if (!isShown) return const SizedBox.shrink();
    // Takes the color of the button it's in
    final color = DefaultTextStyle.of(context).style.color ?? context.colors.ink;
    return ExcludeSemantics(
      child: Container(
        margin: const EdgeInsets.only(left: 8),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Text(
          keys,
          style: const TextStyle(
            // The system's own font has the ⌘ sign
            fontFamily: '.AppleSystemUIFont',
            fontFamilyFallback: ['Nunito'],
            fontSize: 12,
            fontWeight: FontWeight.w600,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}

// Keyboard shortcuts for a page. They work wherever the cursor is, but only
// while the page is showing and nothing is open on top of it.
class KeyCommands extends StatefulWidget {
  final Map<SingleActivator, VoidCallback> commands;
  final Widget child;

  const KeyCommands({super.key, required this.commands, required this.child});

  @override
  State<KeyCommands> createState() => _KeyCommandsState();
}

class _KeyCommandsState extends State<KeyCommands> {
  @override
  void initState() {
    super.initState();
    // Early, so a key that's used here isn't also passed to what's focused.
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    super.dispose();
  }

  bool get _isShowing {
    // The second check notices boxes, which cover every page
    final root = Navigator.of(context, rootNavigator: true);
    var rootIsClear = true;
    root.popUntil((route) {
      rootIsClear = route.isFirst || route == ModalRoute.of(context);
      return true;
    });
    return rootIsClear &&
        Visibility.of(context) &&
        (ModalRoute.of(context)?.isCurrent ?? true);
  }

  KeyEventResult _onKey(KeyEvent event) {
    for (final MapEntry(key: keys, value: run) in widget.commands.entries) {
      if (!keys.accepts(event, HardwareKeyboard.instance)) continue;
      if (!_isShowing) return KeyEventResult.ignored;
      run();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
