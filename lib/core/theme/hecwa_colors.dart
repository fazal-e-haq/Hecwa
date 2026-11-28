import 'package:material_ui/material_ui.dart';

/// Refined Dribbble-grade clinical palette tokens for Hecwa 2.0 (Light Only).
/// 90% calm neutral mist & pure white floating surfaces, 10% intentional clinical emerald.
@immutable
class HecwaColors extends ThemeExtension<HecwaColors> {
  const HecwaColors({
    required this.canvas,
    required this.surfaceElevated,
    required this.primarySoftTint,
    required this.primaryGradientEnd,
    required this.subtleBorder,
    required this.dividerSubtle,
    required this.shadowAmbient,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.safeForeground,
    required this.safeBackground,
    required this.cautionForeground,
    required this.cautionBackground,
    required this.dangerForeground,
    required this.dangerBackground,
    required this.offlineBadgeForeground,
    required this.offlineBadgeBackground,
    required this.slotBackground,
  });

  final Color canvas;
  final Color surfaceElevated;
  final Color primarySoftTint;
  final Color primaryGradientEnd;
  final Color subtleBorder;
  final Color dividerSubtle;
  final Color shadowAmbient;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color safeForeground;
  final Color safeBackground;
  final Color cautionForeground;
  final Color cautionBackground;
  final Color dangerForeground;
  final Color dangerBackground;
  final Color offlineBadgeForeground;
  final Color offlineBadgeBackground;
  final Color slotBackground;

  /// Backwards-compatible alias for subtle hairlines where genuinely needed.
  Color get cardBorder => subtleBorder;

  static const light = HecwaColors(
    canvas: Color(0xFFF5F7F6),
    surfaceElevated: Color(0xFFFFFFFF),
    primarySoftTint: Color(0xFFE6F6F4),
    primaryGradientEnd: Color(0xFF0D9488),
    subtleBorder: Color(0xFFE8EEEC),
    dividerSubtle: Color(0xFFF1F5F4),
    shadowAmbient: Color(0x0B0F172A),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF64748B),
    textMuted: Color(0xFF94A3B8),
    safeForeground: Color(0xFF15803D),
    safeBackground: Color(0xFFECFDF5),
    cautionForeground: Color(0xFFB45309),
    cautionBackground: Color(0xFFFFFBEB),
    dangerForeground: Color(0xFFDC2626),
    dangerBackground: Color(0xFFFEF2F2),
    offlineBadgeForeground: Color(0xFF4F46E5),
    offlineBadgeBackground: Color(0xFFEEF2FF),
    slotBackground: Color(0xFFEDF3F1),
  );

  @override
  HecwaColors copyWith({
    Color? canvas,
    Color? surfaceElevated,
    Color? primarySoftTint,
    Color? primaryGradientEnd,
    Color? subtleBorder,
    Color? dividerSubtle,
    Color? shadowAmbient,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? safeForeground,
    Color? safeBackground,
    Color? cautionForeground,
    Color? cautionBackground,
    Color? dangerForeground,
    Color? dangerBackground,
    Color? offlineBadgeForeground,
    Color? offlineBadgeBackground,
    Color? slotBackground,
  }) {
    return HecwaColors(
      canvas: canvas ?? this.canvas,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      primarySoftTint: primarySoftTint ?? this.primarySoftTint,
      primaryGradientEnd: primaryGradientEnd ?? this.primaryGradientEnd,
      subtleBorder: subtleBorder ?? this.subtleBorder,
      dividerSubtle: dividerSubtle ?? this.dividerSubtle,
      shadowAmbient: shadowAmbient ?? this.shadowAmbient,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      safeForeground: safeForeground ?? this.safeForeground,
      safeBackground: safeBackground ?? this.safeBackground,
      cautionForeground: cautionForeground ?? this.cautionForeground,
      cautionBackground: cautionBackground ?? this.cautionBackground,
      dangerForeground: dangerForeground ?? this.dangerForeground,
      dangerBackground: dangerBackground ?? this.dangerBackground,
      offlineBadgeForeground:
          offlineBadgeForeground ?? this.offlineBadgeForeground,
      offlineBadgeBackground:
          offlineBadgeBackground ?? this.offlineBadgeBackground,
      slotBackground: slotBackground ?? this.slotBackground,
    );
  }

  @override
  HecwaColors lerp(covariant ThemeExtension<HecwaColors>? other, double t) {
    if (other is! HecwaColors) return this;
    return HecwaColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      primarySoftTint: Color.lerp(primarySoftTint, other.primarySoftTint, t)!,
      primaryGradientEnd:
          Color.lerp(primaryGradientEnd, other.primaryGradientEnd, t)!,
      subtleBorder: Color.lerp(subtleBorder, other.subtleBorder, t)!,
      dividerSubtle: Color.lerp(dividerSubtle, other.dividerSubtle, t)!,
      shadowAmbient: Color.lerp(shadowAmbient, other.shadowAmbient, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      safeForeground: Color.lerp(safeForeground, other.safeForeground, t)!,
      safeBackground: Color.lerp(safeBackground, other.safeBackground, t)!,
      cautionForeground:
          Color.lerp(cautionForeground, other.cautionForeground, t)!,
      cautionBackground:
          Color.lerp(cautionBackground, other.cautionBackground, t)!,
      dangerForeground:
          Color.lerp(dangerForeground, other.dangerForeground, t)!,
      dangerBackground:
          Color.lerp(dangerBackground, other.dangerBackground, t)!,
      offlineBadgeForeground:
          Color.lerp(offlineBadgeForeground, other.offlineBadgeForeground, t)!,
      offlineBadgeBackground:
          Color.lerp(offlineBadgeBackground, other.offlineBadgeBackground, t)!,
      slotBackground: Color.lerp(slotBackground, other.slotBackground, t)!,
    );
  }
}

extension HecwaThemeContext on BuildContext {
  HecwaColors get hecwaColors =>
      Theme.of(this).extension<HecwaColors>() ?? HecwaColors.light;
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get textStyles => Theme.of(this).textTheme;
}
