import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

class PharmaLeadColors {
  const PharmaLeadColors._();

  static const Color scaffold = Color(0xFF0A0D10);
  static const Color surface = Color(0xFF12171D);
  static const Color surfaceModal = Color(0xFF161C24);
  static const Color inputFill = Color(0xFF0F141A);
  static const Color clinicalTeal = Color(0xFF16A085);
  static const Color clinicalTealBright = Color(0xFF2DD4BF);
  static const Color signalOrange = Color(0xFFFF6B00);
  static const Color hotCritical = Color(0xFFEF4444);
  static const Color warmWarning = Color(0xFFF59E0B);
  static const Color coldMuted = Color(0xFF64748B);
  static const Color compliantGreen = Color(0xFF10B981);
  static const Color infoSky = Color(0xFF38BDF8);
  static const Color textPrimary = Color(0xFFF1F5F9);
  static const Color textSecondary = Color(0xFF94A3B8);

  static Color get hairlineBorder => Colors.white.withValues(alpha: 0.08);
}

class PharmaLeadTheme {
  const PharmaLeadTheme._();

  static const TextStyle tabularNumeric = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
    fontWeight: FontWeight.w800,
    color: PharmaLeadColors.textPrimary,
  );

  static TextStyle numericStyle({
    double fontSize = 20,
    FontWeight fontWeight = FontWeight.w800,
    Color? color,
  }) {
    return TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color ?? PharmaLeadColors.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static ThemeData get darkTheme {
    final borderSide = BorderSide(color: PharmaLeadColors.hairlineBorder, width: 1);
    const radius16 = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(16)),
    );
    const radius12 = BorderRadius.all(Radius.circular(12));

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: PharmaLeadColors.scaffold,
      colorScheme: const ColorScheme.dark(
        primary: PharmaLeadColors.clinicalTeal,
        secondary: PharmaLeadColors.signalOrange,
        surface: PharmaLeadColors.surface,
        error: PharmaLeadColors.hotCritical,
        onPrimary: Colors.white,
        onSecondary: Colors.white,
        onSurface: PharmaLeadColors.textPrimary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: PharmaLeadColors.surface,
        foregroundColor: PharmaLeadColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: Border(bottom: BorderSide(color: PharmaLeadColors.hairlineBorder)),
      ),
      drawerTheme: const DrawerThemeData(
        backgroundColor: PharmaLeadColors.surfaceModal,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: PharmaLeadColors.surfaceModal,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: borderSide,
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: PharmaLeadColors.surface,
        indicatorColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.18),
        selectedIconTheme: const IconThemeData(color: PharmaLeadColors.clinicalTeal),
        unselectedIconTheme: const IconThemeData(color: PharmaLeadColors.textSecondary),
        selectedLabelTextStyle: const TextStyle(
          color: PharmaLeadColors.clinicalTealBright,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
        unselectedLabelTextStyle: const TextStyle(
          color: PharmaLeadColors.textSecondary,
          fontWeight: FontWeight.w500,
          fontSize: 12,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: PharmaLeadColors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.2),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: PharmaLeadColors.clinicalTealBright);
          }
          return const IconThemeData(color: PharmaLeadColors.textSecondary);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              color: PharmaLeadColors.clinicalTealBright,
              fontWeight: FontWeight.w700,
              fontSize: 11,
            );
          }
          return const TextStyle(
            color: PharmaLeadColors.textSecondary,
            fontWeight: FontWeight.w500,
            fontSize: 11,
          );
        }),
      ),
      cardTheme: CardThemeData(
        color: PharmaLeadColors.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: borderSide,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: PharmaLeadColors.inputFill,
        labelStyle: const TextStyle(color: PharmaLeadColors.textSecondary, fontSize: 13),
        hintStyle: const TextStyle(color: PharmaLeadColors.coldMuted, fontSize: 12),
        border: OutlineInputBorder(
          borderRadius: radius12,
          borderSide: borderSide,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius12,
          borderSide: borderSide,
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: radius12,
          borderSide: BorderSide(color: PharmaLeadColors.clinicalTeal, width: 1.5),
        ),
        errorBorder: const OutlineInputBorder(
          borderRadius: radius12,
          borderSide: BorderSide(color: PharmaLeadColors.hotCritical, width: 1.2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: PharmaLeadColors.clinicalTeal,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: PharmaLeadColors.textPrimary,
          side: borderSide,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: PharmaLeadColors.surfaceModal,
        selectedColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.22),
        side: borderSide,
        shape: radius16,
        labelStyle: const TextStyle(fontSize: 11, color: PharmaLeadColors.textPrimary),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: PharmaLeadColors.surfaceModal,
        contentTextStyle: const TextStyle(color: PharmaLeadColors.textPrimary, fontSize: 13),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: borderSide,
        ),
        behavior: SnackBarBehavior.floating,
      ),
      dividerTheme: DividerThemeData(
        color: PharmaLeadColors.hairlineBorder,
        thickness: 1,
      ),
      textTheme: const TextTheme(
        headlineSmall: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: PharmaLeadColors.textPrimary,
          letterSpacing: -0.2,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: PharmaLeadColors.textPrimary,
        ),
        bodyMedium: TextStyle(
          fontSize: 13,
          color: PharmaLeadColors.textPrimary,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          color: PharmaLeadColors.textSecondary,
        ),
        labelLarge: tabularNumeric,
      ),
    );
  }
}
