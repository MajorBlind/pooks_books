import 'package:flutter/material.dart';

class AppColors {
  static const ink = Color(0xFF3A1F29);
  static const muted = Color(0xFF76505D);
  static const rose = Color(0xFFB43F5B);
  static const pink = Color(0xFFF48FB1);
  static const petal = Color(0xFFFBD9E5);
  static const blush = Color(0xFFFFF3F7);
  static const line = Color(0xFFF1CBD8);
  static const cream = Color(0xFFFFF8EE);
  static const sage = Color(0xFFDCE5D5);
  static const flame = Color(0xFFC4501B);
}

// Rounded lettering for titles, matching the app icon
TextStyle heading(double size) => TextStyle(
  fontFamily: 'Fredoka',
  fontWeight: FontWeight.w600,
  fontSize: size,
  height: 1.15,
  color: AppColors.ink,
);

ThemeData buildTheme() {
  const button = TextStyle(
    fontFamily: 'Nunito',
    fontWeight: FontWeight.w800,
    fontSize: 16,
  );
  const buttonSize = Size(64, 48);

  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Nunito',
    colorScheme: ColorScheme.fromSeed(seedColor: AppColors.rose).copyWith(
      primary: AppColors.rose,
      onPrimary: Colors.white,
      surface: AppColors.blush,
      onSurface: AppColors.ink,
      onSurfaceVariant: AppColors.muted,
      outline: AppColors.muted,
      outlineVariant: AppColors.line,
    ),
    scaffoldBackgroundColor: AppColors.blush,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.blush,
      foregroundColor: AppColors.ink,
      scrolledUnderElevation: 0,
      titleTextStyle: heading(26),
      toolbarHeight: 72,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.rose,
        foregroundColor: Colors.white,
        elevation: 0,
        minimumSize: buttonSize,
        textStyle: button,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.rose,
        side: const BorderSide(color: AppColors.rose, width: 2),
        minimumSize: buttonSize,
        textStyle: button,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      titleTextStyle: heading(22),
    ),
  );
}
