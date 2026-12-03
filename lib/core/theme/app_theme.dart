import 'package:material_ui/material_ui.dart';
import 'dark/dark_theme.dart';
import 'light/light_theme.dart';

export 'dark/dark_theme.dart';
export 'hecwa_colors.dart';
export 'light/light_theme.dart';

/// Unified Hecwa 2.0 Theme facade delegating to [LightTheme] & [DarkTheme].
/// Uses bundled IBM Plex Sans exclusively across the entire application.
class AppTheme {
  AppTheme._();

  static const String fontFamily = 'IBMPlexSans';
  static const String fontFamilyCondensed = 'IBMPlexSansCondensed';
  static const String fontFamilySemiCondensed = 'IBMPlexSansSemiCondensed';
  static const Color primaryEmerald = LightTheme.primaryEmerald;
  static const Color secondaryTeal = LightTheme.secondaryTeal;
  static const Color softMistCanvas = LightTheme.softMistCanvas;
  static const Color pureWhite = LightTheme.pureWhite;

  static ThemeData light({bool isRtl = false}) =>
      LightTheme.build(isRtl: isRtl);

  static ThemeData dark({bool isRtl = false}) =>
      DarkTheme.build(isRtl: isRtl);
}
