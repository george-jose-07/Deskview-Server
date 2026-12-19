import 'package:flutter/material.dart';

Color _h(String s) => Color(int.parse('FF${s.substring(1)}', radix: 16));

/// The phone app's colour themes (same values as ui_kit.PALETTES in the Python app).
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

  Color kind(String k) => switch (k) {
        'good' => good, 'warn' => warn, 'bad' => bad, 'accent' => accent, _ => muted,
      };

  @override
  Pal copyWith() => this;
  @override
  Pal lerp(ThemeExtension<Pal>? other, double t) => other is Pal ? (t < 0.5 ? this : other) : this;
}

Pal _p(bool dark, String bg, String panel, String line, String text, String muted, String accent,
        String good, String warn, String bad, String s1, String s2) =>
    Pal(dark: dark, background: _h(bg), panel: _h(panel), line: _h(line), text: _h(text),
        muted: _h(muted), accent: _h(accent), good: _h(good), warn: _h(warn), bad: _h(bad),
        series1: _h(s1), series2: _h(s2));

final Map<String, Pal> palettes = {
  'midnight': _p(true, '#181D27', '#1F2633', '#303949', '#E9EDF4', '#8C97AA', '#7AA7F7', '#63D3A0', '#F2B544', '#F26B66', '#F2B544', '#6FA8FF'),
  'ocean': _p(true, '#0B2230', '#102D3F', '#1D4358', '#E4F4F8', '#88AEBD', '#3CC8E0', '#4FDBB5', '#FFC65C', '#FF7B72', '#3CC8E0', '#A7B8FF'),
  'forest': _p(true, '#131F19', '#1A2A21', '#2B3F32', '#E8F1E9', '#93AB9A', '#86CF8E', '#86CF8E', '#E3BC5B', '#EE7B66', '#D9C76A', '#6CC5B0'),
  'plum': _p(true, '#221A2C', '#2C2139', '#42334F', '#F2EAF6', '#AC99BA', '#C795F2', '#75D6B0', '#F4B862', '#FF7A8E', '#F29BC4', '#A9A0FF'),
  'graphite': _p(true, '#191A1C', '#222427', '#35383C', '#ECEDEE', '#999DA3', '#C9CED6', '#8CC7A1', '#DDB46A', '#E5807A', '#D5D8DD', '#82A6C9'),
  'light': _p(false, '#F3F5F8', '#FFFFFF', '#DDE2EA', '#17202E', '#5A6678', '#2F62C9', '#137A50', '#9A6200', '#C2352F', '#B26A00', '#2F62C9'),
};

Pal palFor(String name) => palettes[name] ?? palettes['midnight']!;

TextStyle displayStyle(double size, {Color? color}) =>
    TextStyle(fontFamily: 'BebasNeue', fontSize: size, color: color, height: 1.0);

extension PalContext on BuildContext {
  Pal get pal => Theme.of(this).extension<Pal>()!;
}

ThemeData buildTheme(Pal p) {
  OutlineInputBorder border(Color c) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c));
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: p.line)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: p.background, isDense: false,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: border(p.line), enabledBorder: border(p.line), focusedBorder: border(p.accent),
      labelStyle: TextStyle(color: p.muted),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.onAccent : p.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : p.line),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    scrollbarTheme: ScrollbarThemeData(thumbColor: WidgetStatePropertyAll(p.line)),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.panel, contentTextStyle: TextStyle(color: p.text),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: p.line)),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(menuStyle: MenuStyle(backgroundColor: WidgetStatePropertyAll(p.panel))),
  );
}
