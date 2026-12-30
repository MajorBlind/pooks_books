import 'package:material_ui/material_ui.dart';

import '../theme.dart';

// The rounded box that holds each part of a page
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets? margin;

  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(28),
    this.margin,
  });

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: margin,
    padding: padding,
    decoration: BoxDecoration(
      color: context.colors.card,
      borderRadius: BorderRadius.circular(28),
      border: Border.all(color: context.colors.line, width: 2),
    ),
    // Without its own Material, the panel would hide click highlights
    child: Material(type: MaterialType.transparency, child: child),
  );
}
