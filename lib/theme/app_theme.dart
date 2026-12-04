import 'package:flutter/material.dart';

import '../app_config.dart';

/// Brand palette derived from the Warm Study Studio board:
/// cream vellum paper, deep indigo ink, marigold highlight, plum accents,
/// and mint for "correct / understood" states.
class AppColors {
  const AppColors._();

  static const Color indigo = Color(0xFF2F3AA8);
  static const Color indigoDeep = Color(0xFF1F2775);
  static const Color marigold = Color(0xFFF6C34A);
  static const Color marigoldDeep = Color(0xFFD99B16);
  static const Color mint = Color(0xFF2FC7A3);
  static const Color cream = Color(0xFFFBF4E8);
  static const Color paper = Color(0xFFFFFCF6);
  static const Color paperTint = Color(0xFFF5ECDC);
  static const Color borderWarm = Color(0xFFE6D9C3);
  static const Color ink = Color(0xFF1B1B3A);
  static const Color inkSoft = Color(0xFF4A4A6A);
  static const Color coral = Color(0xFFF17C6B);
  static const Color plum = Color(0xFF6B58D6);
  static const Color sky = Color(0xFF2A8AD8);

  // Dark Study Studio twilight surfaces
  static const Color darkCanvas = Color(0xFF111325);
  static const Color darkSurface = Color(0xFF1A1D35);
  static const Color darkElevated = Color(0xFF232746);
  static const Color darkBorder = Color(0xFF32375E);
}

/// Shared Material 3 Light & Dark themes for the app and local screenshots.
class AppTheme {
  const AppTheme._();

  static Color get seedColor => AppConfig.seedColor;

  /// Bundled static OpenType GSUB/GPOS Bengali font (Regular 400 + Bold 700)
  /// so Bangla conjuncts, matras, and vowel signs render crisply offline on
  /// Android OEM ROMs, iOS, and Flutter Web CanvasKit with zero tofu boxes.
  static const List<String> fontFallback = <String>['NotoSansBengali'];

  static TextStyle? _indicSafeStyle(TextStyle? style, Color color) {
    if (style == null) return null;
    // CRITICAL: Non-zero letterSpacing in Flutter/SkParagraph breaks HarfBuzz
    // matra connections and pre-base vowel signs (ি, ে, ৈ, ো, ৌ) in Bangla!
    return style.copyWith(
      color: color,
      letterSpacing: 0,
      fontFamilyFallback: fontFallback,
    );
  }

  static TextTheme _indicSafeTextTheme(TextTheme raw, Color color) {
    return TextTheme(
      displayLarge: _indicSafeStyle(raw.displayLarge, color),
      displayMedium: _indicSafeStyle(raw.displayMedium, color),
      displaySmall: _indicSafeStyle(raw.displaySmall, color),
      headlineLarge: _indicSafeStyle(raw.headlineLarge, color),
      headlineMedium: _indicSafeStyle(raw.headlineMedium, color),
      headlineSmall: _indicSafeStyle(raw.headlineSmall, color),
      titleLarge: _indicSafeStyle(raw.titleLarge, color),
      titleMedium: _indicSafeStyle(raw.titleMedium, color),
      titleSmall: _indicSafeStyle(raw.titleSmall, color),
      bodyLarge: _indicSafeStyle(raw.bodyLarge, color),
      bodyMedium: _indicSafeStyle(raw.bodyMedium, color),
      bodySmall: _indicSafeStyle(raw.bodySmall, color),
      labelLarge: _indicSafeStyle(raw.labelLarge, color),
      labelMedium: _indicSafeStyle(raw.labelMedium, color),
      labelSmall: _indicSafeStyle(raw.labelSmall, color),
    );
  }

  static ThemeData light() {
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.light,
    ).copyWith(
      primary: AppColors.indigo,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFE4E7FF),
      onPrimaryContainer: AppColors.indigoDeep,
      secondary: AppColors.marigold,
      onSecondary: AppColors.ink,
      secondaryContainer: const Color(0xFFFFF0C7),
      onSecondaryContainer: const Color(0xFF533900),
      tertiary: AppColors.mint,
      tertiaryContainer: const Color(0xFFD7F7EE),
      onTertiaryContainer: const Color(0xFF0A4738),
      surface: AppColors.paper,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: const Color(0xFFFAF2E4),
      surfaceContainer: AppColors.paperTint,
      surfaceContainerHigh: const Color(0xFFEEE3CF),
      surfaceContainerHighest: const Color(0xFFE5D7BF),
      onSurface: AppColors.ink,
      onSurfaceVariant: AppColors.inkSoft,
      outline: const Color(0xFFC8B89E),
      outlineVariant: AppColors.borderWarm,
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
      primary: const Color(0xFF9BA4FF),
      onPrimary: const Color(0xFF151B54),
      primaryContainer: const Color(0xFF2B3480),
      onPrimaryContainer: const Color(0xFFE5E8FF),
      secondary: AppColors.marigold,
      onSecondary: AppColors.ink,
      secondaryContainer: const Color(0xFF4E3B0F),
      onSecondaryContainer: const Color(0xFFFFE6A3),
      tertiary: AppColors.mint,
      surface: AppColors.darkSurface,
      surfaceContainerLowest: const Color(0xFF0D0F1E),
      surfaceContainerLow: const Color(0xFF16192F),
      surfaceContainer: AppColors.darkElevated,
      surfaceContainerHigh: const Color(0xFF2A2F52),
      surfaceContainerHighest: const Color(0xFF343A63),
      outlineVariant: AppColors.darkBorder,
    );
    return _base(scheme).copyWith(
      scaffoldBackgroundColor: AppColors.darkCanvas,
    );
  }

  static ThemeData _base(ColorScheme scheme) {
    final bool isDark = scheme.brightness == Brightness.dark;
    final Color borderColor = isDark
        ? AppColors.darkBorder.withValues(alpha: 0.85)
        : AppColors.borderWarm;
    final Color bodyTextColor = isDark ? scheme.onSurface : AppColors.ink;

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: _indicSafeTextTheme(
        Typography.material2021().black,
        bodyTextColor,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        foregroundColor: scheme.onSurface,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: 0,
          fontFamilyFallback: fontFallback,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: borderColor, width: 1.15),
        ),
        margin: EdgeInsets.zero,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
            fontFamilyFallback: fontFallback,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          side: BorderSide(
            color: scheme.primary.withValues(alpha: isDark ? 0.55 : 0.35),
            width: 1.3,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
            fontFamilyFallback: fontFallback,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark
            ? AppColors.darkElevated.withValues(alpha: 0.9)
            : Colors.white.withValues(alpha: 0.92),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: borderColor, width: 1.15),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: borderColor, width: 1.15),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.primary, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.error, width: 1.4),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: isDark ? AppColors.darkElevated : AppColors.paper,
        selectedColor: isDark
            ? scheme.primary.withValues(alpha: 0.26)
            : AppColors.indigo.withValues(alpha: 0.13),
        checkmarkColor: scheme.primary,
        side: BorderSide(color: borderColor, width: 1.1),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        labelStyle: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          fontFamilyFallback: fontFallback,
          color: scheme.onSurface,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        elevation: 0,
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.paper,
        surfaceTintColor: Colors.transparent,
        indicatorColor: isDark
            ? AppColors.marigold.withValues(alpha: 0.22)
            : AppColors.marigold.withValues(alpha: 0.36),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
          );
        }),
      ),
      dividerTheme: DividerThemeData(
        color: borderColor.withValues(alpha: 0.7),
        thickness: 1,
        space: 1,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: borderColor),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }
}
