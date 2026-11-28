import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'hecwa_colors.dart';

/// Hecwa 2.0 Calm Clinical Modernism Theme (Light Only).
/// Borderless floating surfaces, generous spacing, refined Plus Jakarta Sans /
/// Noto Sans Arabic typography, pill CTAs, and soft ambient elevation.
class AppTheme {
  AppTheme._();

  static const Color primaryEmerald = Color(0xFF0F766E);
  static const Color secondaryTeal = Color(0xFF0D9488);
  static const Color softMistCanvas = Color(0xFFF5F7F6);
  static const Color pureWhite = Color(0xFFFFFFFF);

  static ThemeData light({bool isRtl = false}) {
    const tokens = HecwaColors.light;

    const colorScheme = ColorScheme.light(
      primary: primaryEmerald,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFE6F6F4),
      onPrimaryContainer: Color(0xFF0A4D48),
      secondary: secondaryTeal,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFE6F6F4),
      onSecondaryContainer: primaryEmerald,
      tertiary: Color(0xFF4F46E5),
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFEEF2FF),
      onTertiaryContainer: Color(0xFF312E81),
      error: Color(0xFFDC2626),
      onError: Colors.white,
      errorContainer: Color(0xFFFEF2F2),
      onErrorContainer: Color(0xFF991B1B),
      surface: softMistCanvas,
      onSurface: Color(0xFF0F172A),
      onSurfaceVariant: Color(0xFF64748B),
      surfaceContainerLowest: pureWhite,
      surfaceContainerLow: Color(0xFFEDF3F1),
      surfaceContainer: Color(0xFFE8EEEC),
      outline: Color(0xFFCBD5E1),
      outlineVariant: Color(0xFFE8EEEC),
    );

    final fontFamily = isRtl
        ? GoogleFonts.notoSansArabic().fontFamily
        : GoogleFonts.plusJakartaSans().fontFamily;

    final textTheme = TextTheme(
      displaySmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 30,
        fontWeight: FontWeight.w700,
        height: 1.22,
        letterSpacing: isRtl ? 0 : -0.8,
        color: tokens.textPrimary,
      ),
      headlineMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 25,
        fontWeight: FontWeight.w700,
        height: 1.28,
        letterSpacing: isRtl ? 0 : -0.5,
        color: tokens.textPrimary,
      ),
      headlineSmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 1.32,
        letterSpacing: isRtl ? 0 : -0.3,
        color: tokens.textPrimary,
      ),
      titleLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        height: 1.35,
        letterSpacing: isRtl ? 0 : -0.2,
        color: tokens.textPrimary,
      ),
      titleMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
        height: 1.38,
        color: tokens.textPrimary,
      ),
      bodyLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 15.5,
        fontWeight: FontWeight.w400,
        height: 1.58,
        color: tokens.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 13.5,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: tokens.textSecondary,
      ),
      labelLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 14.5,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: tokens.textPrimary,
      ),
      labelMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: tokens.textSecondary,
      ),
      labelSmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
        height: 1.3,
        color: tokens.textMuted,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: softMistCanvas,
      textTheme: textTheme,
      extensions: const [tokens],
      appBarTheme: AppBarTheme(
        backgroundColor: softMistCanvas,
        foregroundColor: tokens.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 22,
        titleTextStyle: textTheme.headlineSmall,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: const CardThemeData(
        color: pureWhite,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(24)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryEmerald,
          foregroundColor: Colors.white,
          minimumSize: const Size(52, 56),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 15),
          shape: const StadiumBorder(),
          textStyle: textTheme.labelLarge?.copyWith(
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: tokens.textPrimary,
          backgroundColor: pureWhite,
          minimumSize: const Size(52, 54),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          side: BorderSide(color: tokens.subtleBorder, width: 1),
          shape: const StadiumBorder(),
          textStyle: textTheme.labelLarge?.copyWith(fontSize: 15),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primaryEmerald,
          textStyle: textTheme.labelLarge?.copyWith(
            color: primaryEmerald,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: pureWhite,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide(color: tokens.subtleBorder, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: primaryEmerald, width: 1.6),
        ),
        labelStyle: textTheme.bodyMedium,
        hintStyle: textTheme.bodyMedium?.copyWith(color: tokens.textMuted),
      ),
      dividerTheme: DividerThemeData(
        color: tokens.dividerSubtle,
        thickness: 1,
        space: 1,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: pureWhite,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: tokens.textPrimary,
        contentTextStyle: textTheme.bodyMedium?.copyWith(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}
