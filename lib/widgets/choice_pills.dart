import 'package:material_ui/material_ui.dart';

import '../theme.dart';

// A few choices side by side, with one of them chosen
class ChoicePills<T> extends StatelessWidget {
  final List<(T, String)> choices;
  final T chosen;
  final ValueChanged<T> onChosen;

  const ChoicePills({
    super.key,
    required this.choices,
    required this.chosen,
    required this.onChosen,
  });

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (choice, label) in choices)
        ChoiceChip(
          label: Text(label),
          selected: choice == chosen,
          onSelected: (_) => onChosen(choice),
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
            color: choice == chosen ? context.colors.accent : context.colors.line,
            width: 2,
          ),
        ),
    ],
  );
}
