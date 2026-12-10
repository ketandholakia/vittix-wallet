import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'vittix_colors.dart';

class VittixTheme {
  VittixTheme._();

  // Section headings (titleLarge) were 22sp regular, which dominated the
  // screen. Use a compact, bold heading so content leads.
  static TextTheme _tuned(TextTheme base) => base.copyWith(
    titleLarge: base.titleLarge?.copyWith(
      fontSize: 18,
      fontWeight: FontWeight.w700,
    ),
    titleMedium: base.titleMedium?.copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w600,
    ),
  );

  static final TextTheme _lightTextTheme = _tuned(
    GoogleFonts.interTextTheme().apply(
      bodyColor: VittixColors.textPrimary,
      displayColor: VittixColors.textPrimary,
    ),
  );

  static final TextTheme _darkTextTheme = _tuned(
    GoogleFonts.interTextTheme().apply(
      bodyColor: Colors.white,
      displayColor: Colors.white,
    ),
  );

  static ThemeData light() {
    const colorScheme = ColorScheme.light(
      primary: VittixColors.primaryNavy,
      onPrimary: Colors.white,
      secondary: VittixColors.accent,
      onSecondary: VittixColors.textPrimary,
      error: VittixColors.errorRed,
      onError: Colors.white,
      surface: VittixColors.lightSurface,
      onSurface: VittixColors.textPrimary,
      outline: VittixColors.border,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: VittixColors.lightBackground,
      primaryColor: VittixColors.primaryNavy,
      fontFamily: GoogleFonts.inter().fontFamily,
      textTheme: _lightTextTheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: VittixColors.primaryNavy,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: VittixColors.lightSurface,
        elevation: 2,
        shadowColor: VittixColors.primaryNavy.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: VittixColors.lightSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: VittixColors.accent,
        foregroundColor: VittixColors.textPrimary,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: VittixColors.lightSurface,
        selectedItemColor: VittixColors.primaryNavy,
        unselectedItemColor: VittixColors.textSecondary,
        type: BottomNavigationBarType.fixed,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: VittixColors.accent,
          foregroundColor: VittixColors.textPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: VittixColors.accent,
          foregroundColor: VittixColors.textPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: VittixColors.primaryNavy),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: VittixColors.lightSurface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: VittixColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: VittixColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(
            color: VittixColors.primaryNavy,
            width: 1.5,
          ),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: VittixColors.primaryNavy,
        contentTextStyle: TextStyle(color: Colors.white),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: VittixColors.accent,
        linearTrackColor: VittixColors.border,
      ),
      dividerTheme: const DividerThemeData(color: VittixColors.border),
      listTileTheme: const ListTileThemeData(
        iconColor: Color(0xFF3B5B88),
        titleTextStyle: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: VittixColors.textPrimary,
        ),
        subtitleTextStyle: TextStyle(
          fontSize: 13,
          color: VittixColors.textSecondary,
        ),
      ),
    );
  }

  static ThemeData dark() {
    const colorScheme = ColorScheme.dark(
      primary: VittixColors.accent,
      onPrimary: VittixColors.textPrimary,
      secondary: VittixColors.accent,
      onSecondary: VittixColors.textPrimary,
      error: VittixColors.errorRed,
      onError: Colors.white,
      surface: VittixColors.darkSurface,
      onSurface: Colors.white,
      outline: Color(0xFF28415E),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: VittixColors.darkBackground,
      primaryColor: VittixColors.primaryNavy,
      fontFamily: GoogleFonts.inter().fontFamily,
      textTheme: _darkTextTheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: VittixColors.darkBackground,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: VittixColors.darkSurface,
        elevation: 2,
        shadowColor: Colors.black.withValues(alpha: 0.2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: VittixColors.darkSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: VittixColors.accent,
        foregroundColor: VittixColors.textPrimary,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: VittixColors.darkSurface,
        selectedItemColor: VittixColors.accent,
        unselectedItemColor: Color(0xFF93A4BA),
        type: BottomNavigationBarType.fixed,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: VittixColors.accent,
          foregroundColor: VittixColors.textPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: VittixColors.accent,
          foregroundColor: VittixColors.textPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: VittixColors.accent),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: VittixColors.darkSurface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFF28415E)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFF28415E)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: VittixColors.accent, width: 1.5),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: VittixColors.darkSurface,
        contentTextStyle: TextStyle(color: Colors.white),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: VittixColors.accent,
        linearTrackColor: Color(0xFF28415E),
      ),
      dividerTheme: const DividerThemeData(color: Color(0xFF28415E)),
    );
  }
}
