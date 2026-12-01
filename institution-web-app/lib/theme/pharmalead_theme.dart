import 'package:flutter/material.dart';

class PharmaLeadSpacing {
  const PharmaLeadSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

class PharmaLeadRadii {
  const PharmaLeadRadii._();

  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double pill = 999;
}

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

@immutable
class PharmaLeadPalette extends ThemeExtension<PharmaLeadPalette> {
  final Color scaffold;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceModal;
  final Color inputFill;
  final Color hairlineBorder;
  final Color shadowColor;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color clinicalTeal;
  final Color clinicalTealBright;
  final Color signalOrange;
  final Color hotCritical;
  final Color warmWarning;
  final Color coldMuted;
  final Color compliantGreen;
  final Color infoSky;

  const PharmaLeadPalette({
    required this.scaffold,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceModal,
    required this.inputFill,
    required this.hairlineBorder,
    required this.shadowColor,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.clinicalTeal,
    required this.clinicalTealBright,
    required this.signalOrange,
    required this.hotCritical,
    required this.warmWarning,
    required this.coldMuted,
    required this.compliantGreen,
    required this.infoSky,
  });

  static const PharmaLeadPalette light = PharmaLeadPalette(
    scaffold: Color(0xFFF4F7F9),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFF8FAFC),
    surfaceModal: Color(0xFFFFFFFF),
    inputFill: Color(0xFFF1F5F9),
    hairlineBorder: Color(0xFFE2E8F0),
    shadowColor: Color(0x140F172A),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF475569),
    textMuted: Color(0xFF64748B),
    clinicalTeal: Color(0xFF0D9488),
    clinicalTealBright: Color(0xFF0F766E),
    signalOrange: Color(0xFFEA580C),
    hotCritical: Color(0xFFDC2626),
    warmWarning: Color(0xFFD97706),
    coldMuted: Color(0xFF64748B),
    compliantGreen: Color(0xFF059669),
    infoSky: Color(0xFF0284C7),
  );

  static const PharmaLeadPalette dark = PharmaLeadPalette(
    scaffold: Color(0xFF0A0D10),
    surface: Color(0xFF12171D),
    surfaceElevated: Color(0xFF161C24),
    surfaceModal: Color(0xFF161C24),
    inputFill: Color(0xFF0F141A),
    hairlineBorder: Color(0x14FFFFFF),
    shadowColor: Color(0x47000000),
    textPrimary: Color(0xFFF1F5F9),
    textSecondary: Color(0xFF94A3B8),
    textMuted: Color(0xFF64748B),
    clinicalTeal: Color(0xFF16A085),
    clinicalTealBright: Color(0xFF2DD4BF),
    signalOrange: Color(0xFFFF6B00),
    hotCritical: Color(0xFFEF4444),
    warmWarning: Color(0xFFF59E0B),
    coldMuted: Color(0xFF64748B),
    compliantGreen: Color(0xFF10B981),
    infoSky: Color(0xFF38BDF8),
  );

  @override
  PharmaLeadPalette copyWith({
    Color? scaffold,
    Color? surface,
    Color? surfaceElevated,
    Color? surfaceModal,
    Color? inputFill,
    Color? hairlineBorder,
    Color? shadowColor,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? clinicalTeal,
    Color? clinicalTealBright,
    Color? signalOrange,
    Color? hotCritical,
    Color? warmWarning,
    Color? coldMuted,
    Color? compliantGreen,
    Color? infoSky,
  }) {
    return PharmaLeadPalette(
      scaffold: scaffold ?? this.scaffold,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceModal: surfaceModal ?? this.surfaceModal,
      inputFill: inputFill ?? this.inputFill,
      hairlineBorder: hairlineBorder ?? this.hairlineBorder,
      shadowColor: shadowColor ?? this.shadowColor,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      clinicalTeal: clinicalTeal ?? this.clinicalTeal,
      clinicalTealBright: clinicalTealBright ?? this.clinicalTealBright,
      signalOrange: signalOrange ?? this.signalOrange,
      hotCritical: hotCritical ?? this.hotCritical,
      warmWarning: warmWarning ?? this.warmWarning,
      coldMuted: coldMuted ?? this.coldMuted,
      compliantGreen: compliantGreen ?? this.compliantGreen,
      infoSky: infoSky ?? this.infoSky,
    );
  }

  @override
  PharmaLeadPalette lerp(covariant ThemeExtension<PharmaLeadPalette>? other, double t) {
    if (other is! PharmaLeadPalette) return this;
    return PharmaLeadPalette(
      scaffold: Color.lerp(scaffold, other.scaffold, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceModal: Color.lerp(surfaceModal, other.surfaceModal, t)!,
      inputFill: Color.lerp(inputFill, other.inputFill, t)!,
      hairlineBorder: Color.lerp(hairlineBorder, other.hairlineBorder, t)!,
      shadowColor: Color.lerp(shadowColor, other.shadowColor, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      clinicalTeal: Color.lerp(clinicalTeal, other.clinicalTeal, t)!,
      clinicalTealBright: Color.lerp(clinicalTealBright, other.clinicalTealBright, t)!,
      signalOrange: Color.lerp(signalOrange, other.signalOrange, t)!,
      hotCritical: Color.lerp(hotCritical, other.hotCritical, t)!,
      warmWarning: Color.lerp(warmWarning, other.warmWarning, t)!,
      coldMuted: Color.lerp(coldMuted, other.coldMuted, t)!,
      compliantGreen: Color.lerp(compliantGreen, other.compliantGreen, t)!,
      infoSky: Color.lerp(infoSky, other.infoSky, t)!,
    );
  }
}

extension PharmaLeadThemeContext on BuildContext {
  PharmaLeadPalette get palette {
    final ext = Theme.of(this).extension<PharmaLeadPalette>();
    if (ext != null) return ext;
    return Theme.of(this).brightness == Brightness.light
        ? PharmaLeadPalette.light
        : PharmaLeadPalette.dark;
  }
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
    BuildContext? context,
  }) {
    final resolved = color ??
        (context != null ? context.palette.textPrimary : PharmaLeadColors.textPrimary);
    return TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: resolved,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static ThemeData get lightTheme => _buildTheme(Brightness.light, PharmaLeadPalette.light);

  static ThemeData get darkTheme => _buildTheme(Brightness.dark, PharmaLeadPalette.dark);

  static ThemeData _buildTheme(Brightness brightness, PharmaLeadPalette p) {
    final isDark = brightness == Brightness.dark;
    final borderSide = BorderSide(color: p.hairlineBorder, width: 1);
    const radius16 = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(PharmaLeadRadii.lg)),
    );
    const radius12 = BorderRadius.all(Radius.circular(PharmaLeadRadii.md));

    final colorScheme = isDark
        ? ColorScheme.dark(
            primary: p.clinicalTeal,
            secondary: p.signalOrange,
            surface: p.surface,
            error: p.hotCritical,
            onPrimary: Colors.white,
            onSecondary: Colors.white,
            onSurface: p.textPrimary,
            outline: p.hairlineBorder,
          )
        : ColorScheme.light(
            primary: p.clinicalTeal,
            secondary: p.signalOrange,
            surface: p.surface,
            error: p.hotCritical,
            onPrimary: Colors.white,
            onSecondary: Colors.white,
            onSurface: p.textPrimary,
            outline: p.hairlineBorder,
          );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: p.scaffold,
      colorScheme: colorScheme,
      extensions: [p],
      appBarTheme: AppBarTheme(
        backgroundColor: p.surface,
        foregroundColor: p.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: p.textSecondary),
        shape: Border(bottom: BorderSide(color: p.hairlineBorder)),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: p.surfaceModal,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surfaceModal,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: p.textPrimary,
        ),
        contentTextStyle: TextStyle(
          fontSize: 13,
          color: p.textSecondary,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PharmaLeadRadii.lg),
          side: borderSide,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surfaceModal,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          side: borderSide,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surfaceModal,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PharmaLeadRadii.md),
          side: borderSide,
        ),
        textStyle: TextStyle(color: p.textPrimary, fontSize: 13),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: p.surface,
        indicatorColor: p.clinicalTeal.withValues(alpha: isDark ? 0.18 : 0.12),
        selectedIconTheme: IconThemeData(color: p.clinicalTealBright),
        unselectedIconTheme: IconThemeData(color: p.textSecondary),
        selectedLabelTextStyle: TextStyle(
          color: p.clinicalTealBright,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
        unselectedLabelTextStyle: TextStyle(
          color: p.textSecondary,
          fontWeight: FontWeight.w500,
          fontSize: 12,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.clinicalTeal.withValues(alpha: isDark ? 0.2 : 0.14),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: p.clinicalTealBright);
          }
          return IconThemeData(color: p.textSecondary);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return TextStyle(
              color: p.clinicalTealBright,
              fontWeight: FontWeight.w700,
              fontSize: 11,
            );
          }
          return TextStyle(
            color: p.textSecondary,
            fontWeight: FontWeight.w500,
            fontSize: 11,
          );
        }),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PharmaLeadRadii.lg),
          side: borderSide,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.inputFill,
        labelStyle: TextStyle(color: p.textSecondary, fontSize: 13),
        hintStyle: TextStyle(color: p.textMuted, fontSize: 12),
        border: OutlineInputBorder(borderRadius: radius12, borderSide: borderSide),
        enabledBorder: OutlineInputBorder(borderRadius: radius12, borderSide: borderSide),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius12,
          borderSide: BorderSide(color: p.clinicalTeal, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: radius12,
          borderSide: BorderSide(color: p.hotCritical, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: radius12,
          borderSide: BorderSide(color: p.hotCritical, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.clinicalTeal,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(PharmaLeadRadii.md)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.textPrimary,
          side: borderSide,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(PharmaLeadRadii.md)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.clinicalTealBright,
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return p.clinicalTeal.withValues(alpha: isDark ? 0.24 : 0.14);
            }
            return p.surface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return p.clinicalTealBright;
            }
            return p.textSecondary;
          }),
          side: WidgetStatePropertyAll(borderSide),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.surfaceElevated,
        selectedColor: p.clinicalTeal.withValues(alpha: isDark ? 0.22 : 0.14),
        side: borderSide,
        shape: radius16,
        labelStyle: TextStyle(fontSize: 11, color: p.textPrimary),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.surfaceModal,
        contentTextStyle: TextStyle(color: p.textPrimary, fontSize: 13),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PharmaLeadRadii.md),
          side: borderSide,
        ),
        behavior: SnackBarBehavior.floating,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(color: Colors.white, fontSize: 11),
      ),
      dividerTheme: DividerThemeData(
        color: p.hairlineBorder,
        thickness: 1,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.clinicalTeal,
        linearTrackColor: p.hairlineBorder,
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(p.surfaceElevated),
        headingTextStyle: TextStyle(
          color: p.textSecondary,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
        dataTextStyle: TextStyle(color: p.textPrimary, fontSize: 12),
        dividerThickness: 1,
      ),
      textTheme: TextTheme(
        headlineSmall: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: p.textPrimary,
          letterSpacing: -0.2,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
        ),
        bodyMedium: TextStyle(
          fontSize: 13,
          color: p.textPrimary,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          color: p.textSecondary,
        ),
        labelLarge: TextStyle(
          fontFeatures: const [FontFeature.tabularFigures()],
          fontWeight: FontWeight.w800,
          color: p.textPrimary,
        ),
      ),
    );
  }
}
