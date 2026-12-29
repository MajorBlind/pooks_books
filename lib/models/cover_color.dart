import 'dart:ui';

// Colors for drawn covers and for spines. The names are saved with books and
// synced, so don't rename them.
enum CoverColor {
  sage('Sage', Color(0xFFA9B79E), Color(0xFF2F3B29), Color(0xFFFFF8EE), Color(0xFF5E7152)),
  burgundy('Burgundy', Color(0xFF7E2640), Color(0xFFFFF8EE), Color(0xFFF48FB1), Color(0xFFD9A86C)),
  gold('Gold', Color(0xFFD9A86C), Color(0xFF3A1F29), Color(0xFFFFF8EE), Color(0xFF8E2F48)),
  navy('Navy', Color(0xFF33405C), Color(0xFFFFF8EE), Color(0xFFF4E6D3), Color(0xFFD9A86C)),
  lilac('Lilac', Color(0xFFD7CBE0), Color(0xFF3A2A4A), Color(0xFF7F6A97), Color(0xFF4C3A63)),
  peach('Peach', Color(0xFFF4B6A2), Color(0xFF4A1F1A), Color(0xFFFFF8EE), Color(0xFF5E7152)),
  pine('Pine', Color(0xFF4F6B66), Color(0xFFFFF8EE), Color(0xFFC6D8C4), Color(0xFF27403C)),
  cream('Cream', Color(0xFFF4E6D3), Color(0xFF3A1F29), Color(0xFF5E7152), Color(0xFFB43F5B)),
  sky('Sky', Color(0xFF9DBFCB), Color(0xFF1E3640), Color(0xFFFFF8EE), Color(0xFF33667A)),
  pink('Pink', Color(0xFFF48FB1), Color(0xFF4A1526), Color(0xFFFFF3F7), Color(0xFFB43F5B)),
  teal('Teal', Color(0xFF2F7F86), Color(0xFFFFFFFF), Color(0xFFBFE0DE), Color(0xFF15474D)),
  rust('Rust', Color(0xFFA8482B), Color(0xFFFFFFFF), Color(0xFFF6C9A8), Color(0xFF5C2415)),
  butter('Butter', Color(0xFFF3D98B), Color(0xFF453410), Color(0xFFFFF8EE), Color(0xFFB5763A)),
  charcoal('Charcoal', Color(0xFF3B3A40), Color(0xFFFFF8EE), Color(0xFFA9A6B2), Color(0xFFD9A86C)),
  plum('Plum', Color(0xFF5B3A6E), Color(0xFFFFF8EE), Color(0xFFCDB3DB), Color(0xFFF4B6A2));

  final String label;
  final Color background;
  final Color text;
  final Color shapes;
  final Color accent;

  const CoverColor(this.label, this.background, this.text, this.shapes, this.accent);

  // Books without a chosen color get one of these. Changing this list would
  // change the look of books people already have.
  static const automatic = [
    sage, burgundy, gold, navy, lilac,
    peach, pine, cream, sky,
  ];
}
