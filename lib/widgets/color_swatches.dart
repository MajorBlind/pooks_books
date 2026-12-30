import 'package:material_ui/material_ui.dart';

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
    required this.iconColor,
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
          _PaletteChoices(
            PaletteSetting.app,
            brightness: Theme.of(context).brightness,
            color: (colors) => colors.accent,
            iconColor: (colors) => colors.onAccent,
          ),
          const SizedBox(height: 20),
          const _ModeChoices(),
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
  final Color Function(AppColors colors) iconColor;
  // The logo looks the same in light and dark
  final Brightness brightness;

  const _PaletteChoices(
    this.setting, {
    required this.color,
    required this.iconColor,
    this.brightness = Brightness.light,
  });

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
                  color: color(palette.shade(brightness)),
                  iconColor: iconColor(palette.shade(brightness)),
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

class _ModeChoices extends StatelessWidget {
  const _ModeChoices();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: ModeSetting.current,
    builder: (context, current, _) => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (mode, label) in const [
          (ThemeMode.light, 'Light'),
          (ThemeMode.dark, 'Dark'),
          (ThemeMode.system, 'Match my computer'),
        ])
          ChoiceChip(
            label: Text(label),
            selected: mode == current,
            onSelected: (_) => ModeSetting.choose(mode),
            backgroundColor: context.colors.card,
            selectedColor: context.colors.soft,
            checkmarkColor: context.colors.accent,
            labelStyle: TextStyle(
              fontFamily: 'Nunito',
              fontWeight: FontWeight.w700,
              fontSize: 15,
              color: context.colors.ink,
            ),
            shape: const StadiumBorder(),
            side: BorderSide(
              color: mode == current ? context.colors.accent : context.colors.line,
              width: 2,
            ),
          ),
      ],
    ),
  );
}
