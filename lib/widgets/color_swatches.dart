import 'package:flutter/material.dart';

import '../services/palette_setting.dart';
import '../theme.dart';
import 'app_logo.dart';

// A round color to choose, with a ring around the chosen one
class ColorChoice extends StatelessWidget {
  final String name;
  final Color color;
  final Color iconColor;
  // Shown when it isn't the chosen one
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  const ColorChoice({
    super.key,
    required this.name,
    required this.color,
    required this.selected,
    required this.onTap,
    this.iconColor = Colors.white,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final shown = selected ? Icons.check : icon;
    return Tooltip(
      message: name,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        selected: selected,
        label: name,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            width: 36,
            height: 36,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? context.colors.accent : Colors.transparent,
                width: 2,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: context.colors.line),
              ),
              child: shown == null ? null : Icon(shown, size: 16, color: iconColor),
            ),
          ),
        ),
      ),
    );
  }
}

// Colors change right away, so the choice can be seen behind the box
Future<void> showPalettePicker(BuildContext context) => showDialog<void>(
  context: context,
  barrierColor: Colors.black26,
  builder: (context) => AlertDialog(
    title: const Text('Colors'),
    scrollable: true,
    content: SizedBox(
      width: 300,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('App', style: heading(19)),
          const SizedBox(height: 12),
          _PaletteChoices(PaletteSetting.app, color: (colors) => colors.accent),
          const SizedBox(height: 24),
          Row(
            children: [
              Text('Logo', style: heading(19)),
              const SizedBox(width: 8),
              const AppLogo(size: 44),
            ],
          ),
          const SizedBox(height: 12),
          _PaletteChoices(
            PaletteSetting.logo,
            color: (colors) => colors.bright,
            iconColor: (colors) => colors.ink,
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
    ],
  ),
);

class _PaletteChoices extends StatelessWidget {
  final PaletteSetting setting;
  final Color Function(AppColors colors) color;
  final Color Function(AppColors colors)? iconColor;

  const _PaletteChoices(this.setting, {required this.color, this.iconColor});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: setting.current,
    builder: (context, current, _) => Wrap(
      spacing: 12,
      runSpacing: 16,
      children: [
        for (final palette in AppPalette.values)
          SizedBox(
            width: 66,
            child: Column(
              children: [
                ColorChoice(
                  name: palette.label,
                  color: color(palette.colors),
                  iconColor: iconColor?.call(palette.colors) ?? Colors.white,
                  selected: palette == current,
                  onTap: () => setting.choose(palette),
                ),
                const SizedBox(height: 4),
                ExcludeSemantics(
                  child: Text(palette.label, style: const TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
