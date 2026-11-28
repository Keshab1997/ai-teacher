import 'package:flutter/material.dart';

import '../app_config.dart';

/// Brand palette derived from the design board: cream paper, indigo ink,
/// marigold highlight and mint for "correct / understood" states.
class AppColors {
  const AppColors._();

  static const Color indigo = Color(0xFF2F3AA8);
  static const Color indigoDeep = Color(0xFF222A7C);
  static const Color marigold = Color(0xFFF6C34A);
  static const Color mint = Color(0xFF2FC7A3);
  static const Color cream = Color(0xFFFDF6EC);
  static const Color paper = Color(0xFFFFFBF4);
  static const Color ink = Color(0xFF1B1B3A);
  static const Color inkSoft = Color(0xFF4A4A6A);
  static const Color coral = Color(0xFFF17C6B);
  static const Color plum = Color(0xFF7C6BD6);
}

/// Shared Material 3 Light & Dark themes for the app and local screenshots.
class AppTheme {
  const AppTheme._();

  static Color get seedColor => AppConfig.seedColor;

  static ThemeData light() {
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.light,
    ).copyWith(
      primary: AppColors.indigo,
      secondary: AppColors.marigold,
      tertiary: AppColors.mint,
      surface: AppColors.paper,
    );
    return _base(scheme).copyWith(
      scaffoldBackgroundColor: AppColors.cream,
    );
  }

  static ThemeData dark() {
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFF8E97F5),
      secondary: AppColors.marigold,
      tertiary: AppColors.mint,
    );
    return _base(scheme);
  }

  static ThemeData _base(ColorScheme scheme) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: Typography.material2021().black.apply(
            bodyColor: scheme.brightness == Brightness.light
                ? AppColors.ink
                : scheme.onSurface,
            displayColor: scheme.brightness == Brightness.light
                ? AppColors.ink
                : scheme.onSurface,
          ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        margin: EdgeInsets.zero,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      snackBarTheme:
          const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }
}
