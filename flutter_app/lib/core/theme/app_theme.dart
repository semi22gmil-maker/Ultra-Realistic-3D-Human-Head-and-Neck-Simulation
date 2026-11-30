import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../models/motion_models.dart';

class AppColors {
  AppColors._();

  static const Color bgCanvas = Color(0xFF000000);
  static const Color bgPureBlack = bgCanvas;
  static const Color bgPanel = Color(0xFF0A0D14);
  static const Color bgSurface = Color(0xFF111622);
  static const Color bgSubPanel = bgSurface;
  static const Color bgElevated = Color(0xFF161C2C);
  static const Color bgCard = bgElevated;

  static const Color borderSubtle = Color(0xFF232B3E);
  static const Color borderStrong = Color(0xFF334155);

  static const Color cyan = Color(0xFF22D3EE);
  static const Color cyanDark = Color(0xFF083344);
  static const Color indigo = Color(0xFF818CF8);
  static const Color emerald = Color(0xFF34D399);
  static const Color emeraldDark = Color(0xFF064E3B);
  static const Color amber = Color(0xFFFBBF24);
  static const Color amberDark = Color(0xFF451A03);
  static const Color purple = Color(0xFFC084FC);
  static const Color purpleDark = Color(0xFF3B0764);
  static const Color red = Color(0xFFF87171);
  static const Color redSolid = Color(0xFFDC2626);
  static const Color redDark = Color(0xFF450A0A);

  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color textMuted = Color(0xFF64748B);

  static Color alpha(Color color, double opacity) =>
      color.withAlpha((opacity.clamp(0.0, 1.0) * 255).round());

  static Color commandAccent(WheelchairCommand cmd) {
    switch (cmd) {
      case WheelchairCommand.forward:
        return emerald;
      case WheelchairCommand.backward:
        return amber;
      case WheelchairCommand.left:
        return cyan;
      case WheelchairCommand.right:
        return purple;
      case WheelchairCommand.stop:
        return textSecondary;
    }
  }

  static Color commandBackground(WheelchairCommand cmd) {
    switch (cmd) {
      case WheelchairCommand.forward:
        return alpha(emeraldDark, 0.55);
      case WheelchairCommand.backward:
        return alpha(amberDark, 0.55);
      case WheelchairCommand.left:
        return alpha(cyanDark, 0.55);
      case WheelchairCommand.right:
        return alpha(purpleDark, 0.55);
      case WheelchairCommand.stop:
        return bgCard;
    }
  }
}

class AppTheme {
  AppTheme._();

  static TextStyle mono({
    double size = 12,
    FontWeight weight = FontWeight.w500,
    Color color = AppColors.textPrimary,
    double? letterSpacing,
  }) {
    return GoogleFonts.jetBrainsMono(
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: letterSpacing,
    );
  }

  static ThemeData get darkTheme => buildDarkTheme();

  static ThemeData buildDarkTheme() {
    final base = ThemeData.dark(useMaterial3: true);
    final cairoText = GoogleFonts.cairoTextTheme(base.textTheme).apply(
      bodyColor: AppColors.textPrimary,
      displayColor: AppColors.textPrimary,
    );

    return base.copyWith(
      scaffoldBackgroundColor: AppColors.bgCanvas,
      colorScheme: const ColorScheme.dark(
        primary: AppColors.cyan,
        secondary: AppColors.emerald,
        error: AppColors.red,
        surface: AppColors.bgPanel,
        surfaceContainerLow: AppColors.bgSurface,
        onPrimary: Colors.black,
        onSecondary: Colors.black,
        onSurface: AppColors.textPrimary,
      ),
      textTheme: cairoText,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.bgPanel,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppColors.cyan;
          return AppColors.textMuted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return AppColors.alpha(AppColors.cyan, 0.35);
          }
          return AppColors.bgElevated;
        }),
      ),
      sliderTheme: const SliderThemeData(
        activeTrackColor: AppColors.cyan,
        inactiveTrackColor: AppColors.borderSubtle,
        thumbColor: AppColors.cyan,
        overlayColor: Color(0x3322D3EE),
        trackHeight: 4,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.bgCanvas,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.cyan, width: 1.4),
        ),
      ),
      dividerColor: AppColors.borderSubtle,
    );
  }
}
