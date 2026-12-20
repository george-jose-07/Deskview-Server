import 'package:flutter/material.dart';

/// Sizes shared by every page, so cards, fields and buttons line up everywhere.
abstract final class Dv {
  static const double unit = 124; // one grid row. Every card is 1, 2, 3... rows tall.
  static const double gap = 14; // between cards, and between grid rows
  static const double pad = 16; // inside a card
  static const double radius = 18; // cards
  static const double radiusInner = 12; // fields, buttons, inner boxes
  static const double field = 48; // every text field and drop-down
  static const double button = 40; // normal button
  static const double buttonSm = 34; // toolbar button
  static const double buttonLg = 48; // main button of a form
  static const double headerH = 28; // card header row
  static const double maxWidth = 1240; // pages never stretch wider than this

  /// Height of a card that is [rows] grid rows tall.
  static double rowsHeight(int rows) => rows * unit + (rows - 1) * gap;
}

Color _h(String s) => Color(int.parse('FF${s.substring(1)}', radix: 16));

/// One resolved set of colours (a colour family in either its light or its dark form).
class Pal extends ThemeExtension<Pal> {
  const Pal({
    required this.dark, required this.background, required this.panel, required this.line,
    required this.text, required this.muted, required this.accent, required this.good,
    required this.warn, required this.bad, required this.series1, required this.series2,
  });
  final bool dark;
  final Color background, panel, line, text, muted, accent, good, warn, bad, series1, series2;

  Color get onAccent => dark ? background : Colors.white;
  Color get selected => Color.lerp(panel, accent, 0.22)!;
  Color get hover => Color.lerp(panel, line, 0.55)!;
  Color get accentHover => Color.lerp(accent, Colors.white, 0.14)!;
  Color get accentSoft => Color.lerp(panel, accent, 0.16)!;
  Color get raised => Color.lerp(panel, text, dark ? 0.05 : 0.025)!;

  /// [c] as frosted glass: see-through enough to show the blurred backdrop, solid enough to keep text readable.
  Color glassOf(Color c) => c.withValues(alpha: dark ? 0.55 : 0.60);

  /// The thin bright edge of a glass card.
  Color get glassEdge => dark ? const Color(0x2EFFFFFF) : Color.lerp(line, Colors.white, 0.35)!;

  /// [c] mixed into the panel colour: a quiet tint for icon boxes, chips and badges.
  Color tint(Color c, [double t = 0.14]) => Color.lerp(panel, c, t)!;

  Color kind(String k) => switch (k) {
        'good' => good, 'warn' => warn, 'bad' => bad, 'accent' => accent, _ => muted,
      };

  @override
  Pal copyWith() => this;
  @override
  Pal lerp(ThemeExtension<Pal>? other, double t) => other is Pal ? (t < 0.5 ? this : other) : this;
}

Pal _make(bool dark, String bg, String panel, String line, String text, String muted, String accent) => Pal(
      dark: dark, background: _h(bg), panel: _h(panel), line: _h(line), text: _h(text),
      muted: _h(muted), accent: _h(accent),
      good: _h(dark ? '#63D3A0' : '#137A50'),
      warn: _h(dark ? '#F2B544' : '#9A6200'),
      bad: _h(dark ? '#F26B66' : '#C2352F'),
      series1: _h(dark ? '#F2B544' : '#B26A00'), // upload / write
      series2: _h(accent), //                       download / read
    );

/// Dark mode is the same for every colour family: a black background with neutral panels, borders and text.
/// The family only supplies [accent] (selected items, buttons, links, graphs, focus rings).
Pal _dark(String accent) => _make(true, '#000000', '#111214', '#2A2D32', '#F2F3F5', '#959BA5', accent);

/// A colour family. [light] is its soft tinted form, [dark] is black with the family colour as its accent.
class AccentTheme {
  const AccentTheme(this.title, this.light, this.dark);
  final String title;
  final Pal light, dark;
  Pal of(bool isDark) => isDark ? dark : light;
}

/// "default" is plain white in light mode and plain black in dark mode.
/// Every other family is tinted in light mode (light blue, light green, ...) and black in dark mode,
/// where only its accent colour (blue, green, ...) shows.
final Map<String, AccentTheme> accentThemes = {
  'default': AccentTheme('Default',
      _make(false, '#FFFFFF', '#F5F6F8', '#E2E5EA', '#14171C', '#5B6470', '#2F62C9'),
      _dark('#7AA7F7')),
  'blue': AccentTheme('Blue',
      _make(false, '#E3F0FF', '#F4F9FF', '#BFD8F5', '#0E2038', '#4C6584', '#1F6FEB'),
      _dark('#5B9BFF')),
  'green': AccentTheme('Green',
      _make(false, '#E2F5E8', '#F3FBF5', '#BCE0C6', '#0F2A18', '#4A6B56', '#178A4A'),
      _dark('#4CD085')),
  'red': AccentTheme('Red',
      _make(false, '#FDE7E7', '#FFF5F5', '#F2BDBD', '#331010', '#7A4A4A', '#D32F2F'),
      _dark('#FF6B66')),
  'purple': AccentTheme('Purple',
      _make(false, '#F0E8FC', '#FAF6FF', '#D9C8F2', '#25103F', '#66527F', '#7B3FE4'),
      _dark('#B38CFF')),
  'orange': AccentTheme('Orange',
      _make(false, '#FFEFDA', '#FFF8EE', '#F5D3A3', '#33200A', '#7A5C34', '#E56F00'),
      _dark('#FFA14A')),
  'teal': AccentTheme('Teal',
      _make(false, '#DDF5F3', '#F0FBFA', '#B2E0DC', '#0B2B29', '#44706C', '#0E9488'),
      _dark('#2FD6C6')),
  'pink': AccentTheme('Pink',
      _make(false, '#FDE8F2', '#FFF5FA', '#F3BFD8', '#3A1230', '#85506E', '#D6336C'),
      _dark('#FF73A8')),
};

Pal palFor(String accent, bool dark) => (accentThemes[accent] ?? accentThemes['default']!).of(dark);

TextStyle displayStyle(double size, {Color? color}) =>
    TextStyle(fontFamily: 'BebasNeue', fontSize: size, color: color, height: 1.0);

extension PalContext on BuildContext {
  Pal get pal => Theme.of(this).extension<Pal>()!;
}

ThemeData buildTheme(Pal p) {
  OutlineInputBorder border(Color c, [double w = 1]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(Dv.radiusInner), borderSide: BorderSide(color: c, width: w));
  final scheme = ColorScheme(
    brightness: p.dark ? Brightness.dark : Brightness.light,
    primary: p.accent, onPrimary: p.onAccent, secondary: p.accent, onSecondary: p.onAccent,
    error: p.bad, onError: Colors.white, surface: p.panel, onSurface: p.text,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.background,
    canvasColor: p.panel,
    fontFamily: 'Segoe UI',
    extensions: [p],
    textTheme: ThemeData(brightness: scheme.brightness).textTheme.apply(bodyColor: p.text, displayColor: p.text),
    dividerColor: p.line,
    dialogTheme: DialogThemeData(
      backgroundColor: p.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Dv.radius), side: BorderSide(color: p.line)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: p.background, isDense: false,
      constraints: const BoxConstraints(minHeight: Dv.field),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: border(p.line), enabledBorder: border(p.line), focusedBorder: border(p.accent, 1.6),
      labelStyle: TextStyle(color: p.muted),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.onAccent : p.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : p.line),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    scrollbarTheme: ScrollbarThemeData(thumbColor: WidgetStatePropertyAll(Color.lerp(p.line, p.muted, 0.5)), thickness: const WidgetStatePropertyAll(6), radius: const Radius.circular(3)),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: p.raised, borderRadius: BorderRadius.circular(8), border: Border.all(color: p.line)),
      textStyle: TextStyle(color: p.text, fontSize: 12),
      waitDuration: const Duration(milliseconds: 500),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.panel, contentTextStyle: TextStyle(color: p.text),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Dv.radiusInner), side: BorderSide(color: p.line)),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(menuStyle: MenuStyle(backgroundColor: WidgetStatePropertyAll(p.panel))),
  );
}
