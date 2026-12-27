import 'package:flutter/material.dart';

/// NetBig colors: navy and sky blue, plus one color per device kind
/// (see [kindColor] in widgets/ui.dart). Amber and red mean warning and danger.
class Palette extends ThemeExtension<Palette> {
  final Color bg, card, line, ink, ink2, ink3, accent, onAccent, pop, onPop, hero, ok, warn, danger;

  const Palette._({
    required this.bg,
    required this.card,
    required this.line,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.accent,
    required this.onAccent,
    required this.pop,
    required this.onPop,
    required this.hero,
    required this.ok,
    required this.warn,
    required this.danger,
  });

  static const light = Palette._(
    bg: Color(0xFFF2F6FB),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFDBE5F0),
    ink: Color(0xFF0B1B2E),
    ink2: Color(0xFF43556A),
    ink3: Color(0xFF5D6E83),
    accent: Color(0xFF0A66C2),
    onAccent: Color(0xFFFFFFFF),
    pop: Color(0xFF8FD3FF),
    onPop: Color(0xFF06233D),
    hero: Color(0xFF0A2A52),
    ok: Color(0xFF1C7A34),
    warn: Color(0xFF8A5D00),
    danger: Color(0xFFCC1F36),
  );

  static const dark = Palette._(
    bg: Color(0xFF07101B),
    card: Color(0xFF101C2B),
    line: Color(0xFF24364B),
    ink: Color(0xFFEFF6FD),
    ink2: Color(0xFFB5C4D4),
    ink3: Color(0xFF8C9DB0),
    accent: Color(0xFF8FD3FF),
    onAccent: Color(0xFF06233D),
    pop: Color(0xFF8FD3FF),
    onPop: Color(0xFF06233D),
    hero: Color(0xFF10305A),
    ok: Color(0xFF5FD37A),
    warn: Color(0xFFF0C04A),
    danger: Color(0xFFFF7383),
  );

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(Palette? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return Palette._(
      bg: l(bg, other.bg),
      card: l(card, other.card),
      line: l(line, other.line),
      ink: l(ink, other.ink),
      ink2: l(ink2, other.ink2),
      ink3: l(ink3, other.ink3),
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      pop: l(pop, other.pop),
      onPop: l(onPop, other.onPop),
      hero: l(hero, other.hero),
      ok: l(ok, other.ok),
      warn: l(warn, other.warn),
      danger: l(danger, other.danger),
    );
  }
}

extension PaletteContext on BuildContext {
  Palette get c => Theme.of(this).extension<Palette>()!;
  TextTheme get text => Theme.of(this).textTheme;
}

class AppTheme {
  static const font = 'IBMPlexSansArabic';

  // Built once: a new theme object makes the whole app animate to it.
  static final _light = _build(Palette.light, Brightness.light);
  static final _dark = _build(Palette.dark, Brightness.dark);
  static ThemeData light() => _light;
  static ThemeData dark() => _dark;

  static ThemeData _build(Palette c, Brightness brightness) {
    TextStyle style(double size, FontWeight weight, Color color, [double height = 1.4]) =>
        TextStyle(fontFamily: font, fontSize: size, fontWeight: weight, color: color, height: height, letterSpacing: 0);
    final button = RoundedRectangleBorder(borderRadius: BorderRadius.circular(18));
    OutlineInputBorder border(Color color, [double w = 1]) =>
        OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: color, width: w));

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: font,
      scaffoldBackgroundColor: c.bg,
      extensions: [c],
      splashFactory: InkRipple.splashFactory,
      colorScheme: ColorScheme.fromSeed(seedColor: c.accent, brightness: brightness).copyWith(
        primary: c.ink,
        onPrimary: c.bg,
        secondary: c.accent,
        onSecondary: c.onAccent,
        surface: c.card,
        onSurface: c.ink,
        onSurfaceVariant: c.ink2,
        surfaceTint: Colors.transparent,
        outline: c.ink3,
        outlineVariant: c.line,
        error: c.danger,
      ),
      textTheme: TextTheme(
        displaySmall: style(34, FontWeight.w700, c.ink, 1.15),
        headlineSmall: style(24, FontWeight.w700, c.ink, 1.25),
        titleLarge: style(20, FontWeight.w700, c.ink, 1.3),
        titleMedium: style(16, FontWeight.w600, c.ink, 1.35),
        titleSmall: style(14, FontWeight.w600, c.ink2),
        bodyLarge: style(16, FontWeight.w400, c.ink, 1.5),
        bodyMedium: style(14.5, FontWeight.w400, c.ink2, 1.5),
        bodySmall: style(13, FontWeight.w400, c.ink3, 1.45),
        labelLarge: style(15, FontWeight.w600, c.ink),
      ),
      dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: c.bg,
        foregroundColor: c.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 64,
        titleTextStyle: style(26, FontWeight.w700, c.ink, 1.2),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        indicatorColor: c.pop,
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected)
            ? style(12, FontWeight.w700, c.ink)
            : style(12, FontWeight.w500, c.ink3)),
        iconTheme: WidgetStateProperty.resolveWith(
            (s) => IconThemeData(size: 22, color: s.contains(WidgetState.selected) ? c.onPop : c.ink3)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.pop,
          foregroundColor: c.onPop,
          disabledBackgroundColor: c.line,
          disabledForegroundColor: c.ink3,
          textStyle: style(15.5, FontWeight.w700, c.onPop),
          minimumSize: const Size(64, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: button,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.ink,
          side: BorderSide(color: c.line, width: 1.2),
          textStyle: style(15, FontWeight.w600, c.ink),
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          shape: button,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: c.accent, textStyle: style(14.5, FontWeight.w600, c.accent)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : c.ink3),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? const Color(0xFF1C7FE0) : c.bg),
        trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? const Color(0xFF1C7FE0) : c.line),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: c.accent,
        inactiveTrackColor: c.line,
        thumbColor: c.accent,
        overlayColor: c.accent.withValues(alpha: 0.12),
        activeTickMarkColor: Colors.transparent,
        inactiveTickMarkColor: Colors.transparent,
        trackHeight: 6,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.card,
        selectedColor: c.accent,
        disabledColor: c.bg,
        side: BorderSide(color: c.line),
        labelStyle: style(13.5, FontWeight.w600, c.ink2),
        secondaryLabelStyle: style(13.5, FontWeight.w600, c.bg),
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        shape: const StadiumBorder(),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.ink,
        contentTextStyle: style(14.5, FontWeight.w500, c.bg),
        actionTextColor: c.bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.card,
        titleTextStyle: style(19, FontWeight.w700, c.ink),
        contentTextStyle: style(14.5, FontWeight.w400, c.ink2, 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent, linearTrackColor: c.line),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.bg,
        labelStyle: style(14.5, FontWeight.w400, c.ink3),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: border(c.line),
        enabledBorder: border(c.line),
        focusedBorder: border(c.ink, 1.6),
      ),
    );
  }
}
