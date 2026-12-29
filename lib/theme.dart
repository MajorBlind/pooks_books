import 'package:flutter/material.dart';

// The colors that change with the user's choice
class AppColors extends ThemeExtension<AppColors> {
  final Color ink; // Text
  final Color muted; // Quieter text
  final Color accent; // Buttons, hearts and whatever is selected
  final Color bright; // Shelves and large panels
  final Color soft; // The menu and chips
  final Color page; // Behind everything
  final Color line; // Borders

  // The same in every palette
  static const cream = Color(0xFFFFF8EE);
  static const sage = Color(0xFFDCE5D5);
  static const flame = Color(0xFFC4501B);

  const AppColors({
    required this.ink,
    required this.muted,
    required this.accent,
    required this.bright,
    required this.soft,
    required this.page,
    required this.line,
  });

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      ink: mix(ink, other.ink),
      muted: mix(muted, other.muted),
      accent: mix(accent, other.accent),
      bright: mix(bright, other.bright),
      soft: mix(soft, other.soft),
      page: mix(page, other.page),
      line: mix(line, other.line),
    );
  }
}

// The names are saved, so don't rename them
enum AppPalette {
  rose('Rose', AppColors(
    ink: Color(0xFF3A1F29),
    muted: Color(0xFF76505D),
    accent: Color(0xFFB43F5B),
    bright: Color(0xFFF48FB1),
    soft: Color(0xFFFBD9E5),
    page: Color(0xFFFFF3F7),
    line: Color(0xFFF1CBD8),
  )),
  terracotta('Terracotta', AppColors(
    ink: Color(0xFF3B2117),
    muted: Color(0xFF775345),
    accent: Color(0xFFAD4208),
    bright: Color(0xFFF79670),
    soft: Color(0xFFFDDBCF),
    page: Color(0xFFFFF4F0),
    line: Color(0xFFF3CEC0),
  )),
  honey('Honey', AppColors(
    ink: Color(0xFF35260D),
    muted: Color(0xFF6E5939),
    accent: Color(0xFF8A5F00),
    bright: Color(0xFFDFA84A),
    soft: Color(0xFFF3E1C6),
    page: Color(0xFFFCF6ED),
    line: Color(0xFFE8D4B6),
  )),
  forest('Forest', AppColors(
    ink: Color(0xFF1B2E1E),
    muted: Color(0xFF4B644E),
    accent: Color(0xFF257C3A),
    bright: Color(0xFF82C68B),
    soft: Color(0xFFD5EAD7),
    page: Color(0xFFF2F9F2),
    line: Color(0xFFC6DEC9),
  )),
  teal('Teal', AppColors(
    ink: Color(0xFF0B2F2F),
    muted: Color(0xFF3A6665),
    accent: Color(0xFF027878),
    bright: Color(0xFF40C9C9),
    soft: Color(0xFFC9ECEB),
    page: Color(0xFFEEF9F9),
    line: Color(0xFFB8E0DF),
  )),
  ocean('Ocean', AppColors(
    ink: Color(0xFF172B3B),
    muted: Color(0xFF456077),
    accent: Color(0xFF016EAE),
    bright: Color(0xFF71BAF7),
    soft: Color(0xFFD0E7FB),
    page: Color(0xFFF0F8FF),
    line: Color(0xFFC1DAF1),
  )),
  lavender('Lavender', AppColors(
    ink: Color(0xFF2C2439),
    muted: Color(0xFF615775),
    accent: Color(0xFF7653AB),
    bright: Color(0xFFBEA2F1),
    soft: Color(0xFFE7DFF9),
    page: Color(0xFFF8F5FE),
    line: Color(0xFFDBD1EF),
  )),
  stone('Stone', AppColors(
    ink: Color(0xFF28282B),
    muted: Color(0xFF5C5C60),
    accent: Color(0xFF676872),
    bright: Color(0xFFB1B2BB),
    soft: Color(0xFFE3E3E6),
    page: Color(0xFFF6F6F7),
    line: Color(0xFFD6D6DA),
  ));

  final String label;
  final AppColors colors;

  const AppPalette(this.label, this.colors);
}

extension ThemeColors on BuildContext {
  AppColors get colors =>
      Theme.of(this).extension<AppColors>() ?? AppPalette.rose.colors;
}

// Rounded lettering for titles, matching the app icon. Takes the color of the
// text around it.
TextStyle heading(double size) => TextStyle(
  fontFamily: 'Fredoka',
  fontWeight: FontWeight.w600,
  fontSize: size,
  height: 1.15,
);

ThemeData buildTheme([AppPalette palette = AppPalette.rose]) {
  final colors = palette.colors;
  const button = TextStyle(
    fontFamily: 'Nunito',
    fontWeight: FontWeight.w800,
    fontSize: 16,
  );
  const buttonSize = Size(64, 48);

  return ThemeData(
    useMaterial3: true,
    extensions: [colors],
    fontFamily: 'Nunito',
    colorScheme: ColorScheme.fromSeed(seedColor: colors.accent).copyWith(
      primary: colors.accent,
      onPrimary: Colors.white,
      surface: colors.page,
      onSurface: colors.ink,
      onSurfaceVariant: colors.muted,
      outline: colors.muted,
      outlineVariant: colors.line,
    ),
    scaffoldBackgroundColor: colors.page,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.page,
      foregroundColor: colors.ink,
      scrolledUnderElevation: 0,
      titleTextStyle: heading(26).copyWith(color: colors.ink),
      toolbarHeight: 72,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: colors.accent,
        foregroundColor: Colors.white,
        elevation: 0,
        minimumSize: buttonSize,
        textStyle: button,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.accent,
        side: BorderSide(color: colors.accent, width: 2),
        minimumSize: buttonSize,
        textStyle: button,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      titleTextStyle: heading(22).copyWith(color: colors.ink),
    ),
  );
}
