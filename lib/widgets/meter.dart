import 'package:flutter/material.dart';

import '../theme.dart';

// A score out of five, shown as hearts or flames
class Meter extends StatelessWidget {
  final String label;
  final int value;
  final IconData icon;
  final Color? _color;
  final double size;

  const Meter.rating(this.value, {super.key, this.size = 18})
    : label = 'Rating',
      icon = Icons.favorite,
      _color = null;

  const Meter.spice(this.value, {super.key, this.size = 18})
    : label = 'Spice',
      icon = Icons.local_fire_department,
      _color = AppColors.flame;

  @override
  Widget build(BuildContext context) {
    final color = _color ?? context.colors.accent;
    return Semantics(
      label: '$label: $value out of 5',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 5; i++)
            Icon(
              icon,
              size: size,
              color: i < value ? color : color.withValues(alpha: 0.2),
            ),
        ],
      ),
    );
  }
}
