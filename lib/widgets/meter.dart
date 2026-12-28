import 'package:flutter/material.dart';

import '../theme.dart';

// A score out of five, shown as hearts or flames
class Meter extends StatelessWidget {
  final String label;
  final int value;
  final IconData icon;
  final Color color;
  final double size;

  const Meter.rating(this.value, {super.key, this.size = 18})
    : label = 'Rating',
      icon = Icons.favorite,
      color = AppColors.rose;

  const Meter.spice(this.value, {super.key, this.size = 18})
    : label = 'Spice',
      icon = Icons.local_fire_department,
      color = AppColors.flame;

  @override
  Widget build(BuildContext context) {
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
