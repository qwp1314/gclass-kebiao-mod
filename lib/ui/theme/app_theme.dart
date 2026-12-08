import 'package:flutter/material.dart';

class CoursePalette {
  final Color bgLight;
  final Color fgLight;
  final Color accent;
  final Color bgDark;
  final Color fgDark;

  const CoursePalette({
    required this.bgLight,
    required this.fgLight,
    required this.accent,
    required this.bgDark,
    required this.fgDark,
  });

  /// 10 clearly distinct, visually harmonious colors so no two different courses collide.
  static const List<CoursePalette> presets = [
    // 0: Ocean Blue
    CoursePalette(
      bgLight: Color(0xFFE5F0FF),
      fgLight: Color(0xFF163D7A),
      accent: Color(0xFF3B82F6),
      bgDark: Color(0xFF1A2D4A),
      fgDark: Color(0xFFC5DCFF),
    ),
    // 1: Emerald Green
    CoursePalette(
      bgLight: Color(0xFFE3F7EE),
      fgLight: Color(0xFF124E3A),
      accent: Color(0xFF10B981),
      bgDark: Color(0xFF15382C),
      fgDark: Color(0xFFB5F0D7),
    ),
    // 2: Warm Amber
    CoursePalette(
      bgLight: Color(0xFFFFF1DC),
      fgLight: Color(0xFF6B3C09),
      accent: Color(0xFFF59E0B),
      bgDark: Color(0xFF3D2A12),
      fgDark: Color(0xFFFFDFB0),
    ),
    // 3: Soft Violet
    CoursePalette(
      bgLight: Color(0xFFF1E9FF),
      fgLight: Color(0xFF47217A),
      accent: Color(0xFF8B5CF6),
      bgDark: Color(0xFF2D2047),
      fgDark: Color(0xFFDCCBFF),
    ),
    // 4: Coral Rose
    CoursePalette(
      bgLight: Color(0xFFFDE8EA),
      fgLight: Color(0xFF7A2228),
      accent: Color(0xFFF43F5E),
      bgDark: Color(0xFF3F1D22),
      fgDark: Color(0xFFFFC8CE),
    ),
    // 5: Cyan Teal
    CoursePalette(
      bgLight: Color(0xFFE1F6F9),
      fgLight: Color(0xFF124A54),
      accent: Color(0xFF06B6D4),
      bgDark: Color(0xFF14353C),
      fgDark: Color(0xFFB3ECF3),
    ),
    // 6: Lime Olive
    CoursePalette(
      bgLight: Color(0xFFEEF6DF),
      fgLight: Color(0xFF384F12),
      accent: Color(0xFF84CC16),
      bgDark: Color(0xFF273516),
      fgDark: Color(0xFFD9EBBA),
    ),
    // 7: Magenta Pink
    CoursePalette(
      bgLight: Color(0xFFFCE8F3),
      fgLight: Color(0xFF701D46),
      accent: Color(0xFFEC4899),
      bgDark: Color(0xFF3D1A2E),
      fgDark: Color(0xFFFFC7E2),
    ),
    // 8: Warm Terracotta
    CoursePalette(
      bgLight: Color(0xFFFCECE2),
      fgLight: Color(0xFF693112),
      accent: Color(0xFFF97316),
      bgDark: Color(0xFF3B2214),
      fgDark: Color(0xFFFFD6BC),
    ),
    // 9: Indigo Slate
    CoursePalette(
      bgLight: Color(0xFFE9ECFC),
      fgLight: Color(0xFF253275),
      accent: Color(0xFF6366F1),
      bgDark: Color(0xFF1F2447),
      fgDark: Color(0xFFCFD6FF),
    ),
  ];

  static CoursePalette of(int index) => presets[index.abs() % presets.length];
}

class AppColors {
  static Color accent(BuildContext context) =>
      Theme.of(context).colorScheme.primary;

  static Color accentSoft(BuildContext context) =>
      Theme.of(context).colorScheme.primaryContainer;

  static Color surfaceAlt(BuildContext context) =>
      Theme.of(context).colorScheme.surfaceContainerHighest;

  static Color hairline(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.black.withValues(alpha: 0.06);
}

class AppTheme {
  static const Color _seed = Color(0xFF1E5AA8);

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.light,
      surface: const Color(0xFFF7F8FA),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFFF5F7FA),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardTheme(
        elevation: 0,
        color: Colors.white.withValues(alpha: 0.88),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Colors.black.withValues(alpha: 0.05)),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primaryContainer,
        height: 64,
      ),
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
      surface: const Color(0xFF12151C),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFF0E1117),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardTheme(
        elevation: 0,
        color: const Color(0xFF171C26).withValues(alpha: 0.86),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Color(0xFF171C26),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xFF151922),
        surfaceTintColor: Colors.transparent,
        indicatorColor: scheme.primaryContainer,
        height: 64,
      ),
    );
  }
}
