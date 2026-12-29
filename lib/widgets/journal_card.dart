import 'package:flutter/material.dart';

import '../theme.dart';

class JournalCard extends StatelessWidget {
  final String title;
  final Color tagColor;
  final Widget child;

  const JournalCard({
    super.key,
    required this.title,
    required this.tagColor,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: context.colors.line, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              // Lightened so the dark title is easy to read on every colour
              color: Color.lerp(tagColor, Colors.white, 0.45),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(title, style: heading(16)),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}
