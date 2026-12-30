import 'package:material_ui/material_ui.dart';

// The colors that change with the user's choice
class AppColors extends ThemeExtension<AppColors> {
  final Color ink; // Text
  final Color muted; // Quieter text
  final Color accent; // Buttons, hearts and whatever is selected
  final Color bright; // Shelves and large panels
  final Color soft; // The menu and chips
  final Color page; // Behind everything
  final Color line; // Borders
  final Color card; // Panels, boxes and the search field
  final Color side; // The facts beside a book's journal
  final Color onAccent; // Text on top of the accent
  final Color sage; // Character chips
  final Color flame; // Spice
  final Color danger; // Deleting, and anything that went wrong

  static const cream = Color(0xFFFFF8EE);

  const AppColors({
    required this.ink,
    required this.muted,
    required this.accent,
    required this.bright,
    required this.soft,
    required this.page,
    required this.line,
  }) : card = Colors.white,
       side = cream,
       onAccent = Colors.white,
       sage = const Color(0xFFDCE5D5),
       flame = const Color(0xFFC4501B),
       danger = const Color(0xFFC62828);

  const AppColors.dark({
    required this.ink,
    required this.muted,
    required this.accent,
    required this.bright,
    required this.soft,
    required this.page,
    required this.line,
    required this.card,
    required this.side,
    required this.onAccent,
  }) : sage = const Color(0xFF3C4A36),
       flame = const Color(0xFFFF9259),
       danger = const Color(0xFFFF9C94);

  const AppColors._({
    required this.ink,
    required this.muted,
    required this.accent,
    required this.bright,
    required this.soft,
    required this.page,
    required this.line,
    required this.card,
    required this.side,
    required this.onAccent,
    required this.sage,
    required this.flame,
    required this.danger,
  });

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors._(
      ink: mix(ink, other.ink),
      muted: mix(muted, other.muted),
      accent: mix(accent, other.accent),
      bright: mix(bright, other.bright),
      soft: mix(soft, other.soft),
      page: mix(page, other.page),
      line: mix(line, other.line),
      card: mix(card, other.card),
      side: mix(side, other.side),
      onAccent: mix(onAccent, other.onAccent),
      sage: mix(sage, other.sage),
      flame: mix(flame, other.flame),
      danger: mix(danger, other.danger),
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
  ), AppColors.dark(
    ink: Color(0xFFF4E3E5),
    muted: Color(0xFFC9ACAF),
    accent: Color(0xFFF996A7),
    bright: Color(0xFF773A46),
    soft: Color(0xFF47292E),
    page: Color(0xFF1D1314),
    line: Color(0xFF583C40),
    card: Color(0xFF2C1D1F),
    side: Color(0xFF372427),
    onAccent: Color(0xFF230F13),
  )),
  terracotta('Terracotta', AppColors(
    ink: Color(0xFF3B2117),
    muted: Color(0xFF775345),
    accent: Color(0xFFAD4208),
    bright: Color(0xFFF79670),
    soft: Color(0xFFFDDBCF),
    page: Color(0xFFFFF4F0),
    line: Color(0xFFF3CEC0),
  ), AppColors.dark(
    ink: Color(0xFFF3E4DF),
    muted: Color(0xFFC9AEA3),
    accent: Color(0xFFF89D79),
    bright: Color(0xFF763E28),
    soft: Color(0xFF462B20),
    page: Color(0xFF1D1310),
    line: Color(0xFF583E34),
    card: Color(0xFF2C1E19),
    side: Color(0xFF37251E),
    onAccent: Color(0xFF231009),
  )),
  honey('Honey', AppColors(
    ink: Color(0xFF35260D),
    muted: Color(0xFF6E5939),
    accent: Color(0xFF8A5F00),
    bright: Color(0xFFDFA84A),
    soft: Color(0xFFF3E1C6),
    page: Color(0xFFFCF6ED),
    line: Color(0xFFE8D4B6),
  ), AppColors.dark(
    ink: Color(0xFFEFE7DB),
    muted: Color(0xFFC1B29C),
    accent: Color(0xFFE2AD57),
    bright: Color(0xFF69490A),
    soft: Color(0xFF3F3017),
    page: Color(0xFF1B150D),
    line: Color(0xFF51422C),
    card: Color(0xFF282014),
    side: Color(0xFF322819),
    onAccent: Color(0xFF1F1403),
  )),
  forest('Forest', AppColors(
    ink: Color(0xFF1B2E1E),
    muted: Color(0xFF4B644E),
    accent: Color(0xFF257C3A),
    bright: Color(0xFF82C68B),
    soft: Color(0xFFD5EAD7),
    page: Color(0xFFF2F9F2),
    line: Color(0xFFC6DEC9),
  ), AppColors.dark(
    ink: Color(0xFFE0EBE1),
    muted: Color(0xFFA6BBA8),
    accent: Color(0xFF80CD8B),
    bright: Color(0xFF2B5C34),
    soft: Color(0xFF223926),
    page: Color(0xFF111811),
    line: Color(0xFF364B39),
    card: Color(0xFF1A251B),
    side: Color(0xFF202E22),
    onAccent: Color(0xFF0A1A0D),
  )),
  teal('Teal', AppColors(
    ink: Color(0xFF0B2F2F),
    muted: Color(0xFF3A6665),
    accent: Color(0xFF027878),
    bright: Color(0xFF40C9C9),
    soft: Color(0xFFC9ECEB),
    page: Color(0xFFEEF9F9),
    line: Color(0xFFB8E0DF),
  ), AppColors.dark(
    ink: Color(0xFFDCEBEB),
    muted: Color(0xFF9EBBBA),
    accent: Color(0xFF56CDCC),
    bright: Color(0xFF025C5C),
    soft: Color(0xFF173939),
    page: Color(0xFF0D1818),
    line: Color(0xFF2E4B4B),
    card: Color(0xFF152525),
    side: Color(0xFF1A2E2E),
    onAccent: Color(0xFF021A1A),
  )),
  ocean('Ocean', AppColors(
    ink: Color(0xFF172B3B),
    muted: Color(0xFF456077),
    accent: Color(0xFF016EAE),
    bright: Color(0xFF71BAF7),
    soft: Color(0xFFD0E7FB),
    page: Color(0xFFF0F8FF),
    line: Color(0xFFC1DAF1),
  ), AppColors.dark(
    ink: Color(0xFFDEE9F3),
    muted: Color(0xFFA2B7CA),
    accent: Color(0xFF71BFFF),
    bright: Color(0xFF20547B),
    soft: Color(0xFF1E3548),
    page: Color(0xFF0F171E),
    line: Color(0xFF334759),
    card: Color(0xFF18232C),
    side: Color(0xFF1D2C38),
    onAccent: Color(0xFF071725),
  )),
  lavender('Lavender', AppColors(
    ink: Color(0xFF2C2439),
    muted: Color(0xFF615775),
    accent: Color(0xFF7653AB),
    bright: Color(0xFFBEA2F1),
    soft: Color(0xFFE7DFF9),
    page: Color(0xFFF8F5FE),
    line: Color(0xFFDBD1EF),
  ), AppColors.dark(
    ink: Color(0xFFE9E5F2),
    muted: Color(0xFFB7B0C8),
    accent: Color(0xFFC3A5F9),
    bright: Color(0xFF574477),
    soft: Color(0xFF362E46),
    page: Color(0xFF17141D),
    line: Color(0xFF484058),
    card: Color(0xFF231F2C),
    side: Color(0xFF2C2737),
    onAccent: Color(0xFF181224),
  )),
  stone('Stone', AppColors(
    ink: Color(0xFF28282B),
    muted: Color(0xFF5C5C60),
    accent: Color(0xFF676872),
    bright: Color(0xFFB1B2BB),
    soft: Color(0xFFE3E3E6),
    page: Color(0xFFF6F6F7),
    line: Color(0xFFD6D6DA),
  ), AppColors.dark(
    ink: Color(0xFFE7E8EA),
    muted: Color(0xFFB3B4B8),
    accent: Color(0xFFB5B6C4),
    bright: Color(0xFF4E4F57),
    soft: Color(0xFF323236),
    page: Color(0xFF161617),
    line: Color(0xFF444548),
    card: Color(0xFF212123),
    side: Color(0xFF2A2A2C),
    onAccent: Color(0xFF151619),
  ));

  final String label;
  final AppColors colors;
  final AppColors dark;

  const AppPalette(this.label, this.colors, this.dark);

  AppColors shade(Brightness brightness) =>
      brightness == Brightness.dark ? dark : colors;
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

ThemeData buildTheme([
  AppPalette palette = AppPalette.rose,
  Brightness brightness = Brightness.light,
]) {
  final colors = palette.shade(brightness);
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
    colorScheme: ColorScheme.fromSeed(
      seedColor: palette.colors.accent,
      brightness: brightness,
    ).copyWith(
      primary: colors.accent,
      onPrimary: colors.onAccent,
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
        foregroundColor: colors.onAccent,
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
      backgroundColor: colors.card,
      barrierColor: Colors.black54,
      titleTextStyle: heading(22).copyWith(color: colors.ink),
    ),
  );
}

// The rounded boxes used in forms
InputDecoration roundedField(BuildContext context, {String? label, String? hint}) {
  OutlineInputBorder border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide(color: color, width: 2),
  );
  final colors = context.colors;
  return InputDecoration(
    labelText: label,
    hintText: hint,
    hintStyle: TextStyle(color: colors.muted),
    filled: true,
    fillColor: colors.page,
    enabledBorder: border(colors.line),
    disabledBorder: border(colors.line),
    focusedBorder: border(colors.accent),
  );
}
