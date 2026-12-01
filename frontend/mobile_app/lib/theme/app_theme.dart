import 'package:flutter/material.dart';

/// SafeCircle Design System tokens and Material 3 theme.
class SafeCircleTheme {
  SafeCircleTheme._();

  // Brand & Semantic Palette
  static const Color deepPlum = Color(0xFF6D214F);
  static const Color rosePink = Color(0xFFE85D91);
  static const Color softBlush = Color(0xFFFCE7F0);
  static const Color offWhite = Color(0xFFFFF9FC);
  static const Color darkText = Color(0xFF29212A);
  static const Color mutedGrey = Color(0xFF827782);
  static const Color cardBorder = Color(0xFFEDE0E7);
  static const Color sosCrimson = Color(0xFFD32F2F);
  static const Color safeTeal = Color(0xFF00796B);

  static ThemeData light() {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: deepPlum,
      brightness: Brightness.light,
    );

    final colorScheme = baseScheme.copyWith(
      primary: deepPlum,
      onPrimary: Colors.white,
      primaryContainer: softBlush,
      onPrimaryContainer: deepPlum,
      secondary: rosePink,
      onSecondary: Colors.white,
      secondaryContainer: const Color(0xFFFFEAF2),
      onSecondaryContainer: deepPlum,
      surface: offWhite,
      onSurface: darkText,
      onSurfaceVariant: mutedGrey,
      surfaceContainerHighest: const Color(0xFFF6ECF1),
      outlineVariant: cardBorder,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: offWhite,
      appBarTheme: const AppBarTheme(
        backgroundColor: offWhite,
        foregroundColor: darkText,
        elevation: 0,
        scrolledUnderElevation: 1,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: darkText,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: cardBorder),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shadowColor: deepPlum.withAlpha(20),
        indicatorColor: softBlush,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? deepPlum : mutedGrey,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: isSelected ? deepPlum : mutedGrey,
            size: 24,
          );
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: deepPlum,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: deepPlum,
          side: const BorderSide(color: cardBorder, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 15,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: deepPlum, width: 1.5),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
