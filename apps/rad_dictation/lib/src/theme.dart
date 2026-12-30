import 'package:material_ui/material_ui.dart';

/// Colours the screens need beyond the Material scheme.
class RadColors extends ThemeExtension<RadColors> {
  const RadColors({
    required this.ground,
    required this.panel,
    required this.bar,
    required this.card,
    required this.line,
    required this.muted,
    required this.critical,
    required this.criticalFill,
    required this.review,
    required this.reviewFill,
    required this.ok,
    required this.soft,
    required this.page,
    required this.stop,
  });

  final Color ground, panel, bar, card, line, muted, critical, criticalFill, review, reviewFill, ok, soft, stop;

  /// The colour of the sheet the report sits on; null means no sheet.
  final Color? page;

  static const dark = RadColors(
    ground: Color(0xFF0E1216),
    panel: Color(0xFF12171C),
    bar: Color(0xFF151A20),
    card: Color(0xFF1A2027),
    line: Color(0xFF262D36),
    muted: Color(0xFFA7B1BC),
    critical: Color(0xFFFF8A66),
    criticalFill: Color(0xFF40261F),
    review: Color(0xFFF0B84A),
    reviewFill: Color(0xFF3B3320),
    ok: Color(0xFF8FD19E),
    soft: Color(0xFF263040),
    page: Color(0xFF161C23),
    stop: Color(0xFFFF5D5D),
  );

  static const light = RadColors(
    ground: Color(0xFFE9ECEF),
    panel: Color(0xFFF6F7F9),
    bar: Color(0xFFFFFFFF),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFD5DAE0),
    muted: Color(0xFF55616E),
    critical: Color(0xFFB23A12),
    criticalFill: Color(0xFFFFE1D6),
    review: Color(0xFF8A5A00),
    reviewFill: Color(0xFFFFF1CF),
    ok: Color(0xFF1C6B34),
    soft: Color(0xFFE3E8EE),
    page: Color(0xFFFFFFFF),
    stop: Color(0xFFC62828),
  );

  @override
  RadColors copyWith() => this;
  @override
  RadColors lerp(ThemeExtension<RadColors>? other, double t) => t < 0.5 ? this : (other as RadColors? ?? this);
}

extension RadTheme on BuildContext {
  RadColors get rad => Theme.of(this).extension<RadColors>()!;
}

const appFont = 'Arial';
const appFontFallback = ['Liberation Sans', 'Arimo', 'Helvetica', 'sans-serif'];

ThemeData radTheme({required bool dark}) {
  final c = dark ? RadColors.dark : RadColors.light;
  final text = dark ? const Color(0xFFE7EAEE) : const Color(0xFF16202B);
  final accent = dark ? const Color(0xFF4C9AFF) : const Color(0xFF0B5CAD);
  final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: dark ? Brightness.dark : Brightness.light).copyWith(
    primary: accent,
    onPrimary: dark ? const Color(0xFF06121F) : Colors.white,
    surface: c.ground,
    onSurface: text,
    onSurfaceVariant: c.muted,
    outline: dark ? const Color(0xFF3A434E) : const Color(0xFFB6BEC8),
    outlineVariant: c.line,
    error: c.critical,
    surfaceContainerHighest: c.bar,
  );
  final base = ThemeData(
    // Arial throughout. Where a computer has no Arial (Linux test machines),
    // the nearest look-alike is used.
    fontFamily: appFont,
    fontFamilyFallback: appFontFallback,
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: c.ground,
    visualDensity: VisualDensity.standard,
    extensions: [c],
    appBarTheme: AppBarTheme(backgroundColor: c.bar, foregroundColor: text, elevation: 0, scrolledUnderElevation: 0),
    cardTheme: CardThemeData(
      color: c.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: c.line)),
    ),
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(44, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(44, 44),
        foregroundColor: text,
        side: BorderSide(color: scheme.outline),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: const Size(44, 44))),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
  // Material spaces letters out a little by default; Arial reads better without it.
  TextStyle? tight(TextStyle? t) => t?.copyWith(letterSpacing: 0);
  final t = base.textTheme;
  return base.copyWith(
    textTheme: t.copyWith(
      displayLarge: tight(t.displayLarge), displayMedium: tight(t.displayMedium), displaySmall: tight(t.displaySmall),
      headlineLarge: tight(t.headlineLarge), headlineMedium: tight(t.headlineMedium), headlineSmall: tight(t.headlineSmall),
      titleLarge: tight(t.titleLarge), titleMedium: tight(t.titleMedium), titleSmall: tight(t.titleSmall),
      bodyLarge: tight(t.bodyLarge), bodyMedium: tight(t.bodyMedium), bodySmall: tight(t.bodySmall),
      labelLarge: tight(t.labelLarge), labelMedium: tight(t.labelMedium), labelSmall: tight(t.labelSmall),
    ),
  );
}

/// The Contrast navy of every screen's top bar, in both colour schemes.
const headerNavy = Color(0xFF0F2A55);

/// The theme used inside the top bar: light text and controls on navy.
ThemeData headerTheme() {
  final t = radTheme(dark: true);
  return t.copyWith(
    appBarTheme: t.appBarTheme.copyWith(backgroundColor: headerNavy, foregroundColor: Colors.white),
    colorScheme: t.colorScheme.copyWith(primary: const Color(0xFFA9CBFF), surface: headerNavy),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Color(0x66FFFFFF))),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: headerNavy, disabledBackgroundColor: const Color(0x33FFFFFF)),
    ),
  );
}
