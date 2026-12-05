import 'package:flutter/material.dart';

import '../models/context_models.dart';

// Restrained Monochrome Graphite + Muted Hardware Palette (Zero blue, purple, or neon glow)
class ContextTheme {
  const ContextTheme._();

  // Neutral dark surfaces & 1px hairlines
  static const Color bgDark = Color(0xFF0E0E10);
  static const Color surfaceDark = Color(0xFF17171A);
  static const Color navDark = Color(0xFF111113);
  static const Color surfaceOled = Color(0xFF0A0A0B);
  static const Color hairlineDark = Color(0xFF27272B);
  static const Color hairlineOled = Color(0xFF1D1D21);

  // Neutral typography hierarchy
  static const Color textPrimary = Color(0xFFF4F4F5);
  static const Color textSecondary = Color(0xFFA1A1AA);
  static const Color textMuted = Color(0xFF71717A);

  // Muted semantic tokens (bone, sage, ochre, taupe, crimson)
  static const Color bone = Color(0xFFE4E4E7);
  static const Color sage = Color(0xFF6B9E78);
  static const Color ochre = Color(0xFFC98A4B);
  static const Color taupe = Color(0xFFA89F91);
  static const Color crimson = Color(0xFFCF4B4B);

  static Color accentFor(PolicyMode mode) {
    return switch (mode) {
      PolicyMode.distressStealthSos => crimson,
      PolicyMode.survivalEco => sage,
      PolicyMode.commuteNoisy => ochre,
      PolicyMode.quietDiscreet => taupe,
      PolicyMode.balanced => bone,
    };
  }

  static IconData iconFor(PolicyMode mode) {
    return switch (mode) {
      PolicyMode.distressStealthSos => Icons.shield_outlined,
      PolicyMode.survivalEco => Icons.battery_saver_rounded,
      PolicyMode.commuteNoisy => Icons.directions_walk_rounded,
      PolicyMode.quietDiscreet => Icons.nights_stay_outlined,
      PolicyMode.balanced => Icons.adjust_rounded,
    };
  }

  // Returns crisp 1px border color matching dark or OLED surface
  static Color hairlineFor(ExecutionPolicy policy) =>
      policy.oledBlackTheme ? hairlineOled : hairlineDark;

  // Builds a flat, neutral Material 3 theme without tinted blue/purple seed bleed
  static ThemeData buildFor(ExecutionPolicy policy) {
    final accent = accentFor(policy.mode);
    final isOled = policy.oledBlackTheme;

    final scaffoldBg = isOled ? Colors.black : bgDark;
    final cardSurface = isOled ? surfaceOled : surfaceDark;
    final navSurface = isOled ? Colors.black : navDark;
    final hairline = hairlineFor(policy);

    final colorScheme = ColorScheme.dark(
      primary: bone,
      onPrimary: bgDark,
      secondary: accent,
      onSecondary: bgDark,
      surface: cardSurface,
      onSurface: textPrimary,
      onSurfaceVariant: textSecondary,
      outline: hairline,
      error: crimson,
      onError: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBg,
      splashFactory: policy.pauseAnimations
          ? NoSplash.splashFactory
          : InkRipple.splashFactory,
      dividerTheme: DividerThemeData(color: hairline, thickness: 1, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg,
        foregroundColor: textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: cardSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: hairline, width: 1),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: bone,
          foregroundColor: bgDark,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          side: BorderSide(color: hairline),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: textSecondary,
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? bgDark : textMuted,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? accent : hairlineDark,
        ),
        trackOutlineColor: WidgetStatePropertyAll(hairline),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: bone,
        inactiveTrackColor: hairline,
        thumbColor: bone,
        overlayColor: bone.withValues(alpha: 0.12),
        trackHeight: 3,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cardSurface,
        selectedColor: bone.withValues(alpha: 0.14),
        side: BorderSide(color: hairline),
        labelStyle: const TextStyle(fontSize: 12, color: textPrimary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? bone.withValues(alpha: 0.14)
                : Colors.transparent,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? textPrimary
                : textSecondary,
          ),
          side: WidgetStatePropertyAll(BorderSide(color: hairline)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: navSurface,
        surfaceTintColor: Colors.transparent,
        height: 64,
        indicatorColor: bone.withValues(alpha: 0.10),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 21,
            color: states.contains(WidgetState.selected)
                ? textPrimary
                : textMuted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11.5,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? textPrimary
                : textMuted,
          ),
        ),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
    );
  }
}
