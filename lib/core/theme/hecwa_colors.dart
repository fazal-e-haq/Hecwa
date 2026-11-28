import 'package:material_ui/material_ui.dart';

/// Semantic clinical status & surface tokens for Hecwa (Light Theme Only).
/// Access strictly via `Theme.of(context).extension<HecwaColors>()!`.
@immutable
class HecwaColors extends ThemeExtension<HecwaColors> {
  const HecwaColors({
    required this.primarySoftTint,
    required this.cardBorder,
    required this.dividerSubtle,
    required this.textPrimary,
    required this.textSecondary,
    required this.safeForeground,
    required this.safeBackground,
    required this.cautionForeground,
    required this.cautionBackground,
    required this.dangerForeground,
    required this.dangerBackground,
    required this.offlineBadgeForeground,
    required this.offlineBadgeBackground,
  });

  final Color primarySoftTint;
  final Color cardBorder;
  final Color dividerSubtle;
  final Color textPrimary;
  final Color textSecondary;
  final Color safeForeground;
  final Color safeBackground;
  final Color cautionForeground;
  final Color cautionBackground;
  final Color dangerForeground;
  final Color dangerBackground;
  final Color offlineBadgeForeground;
  final Color offlineBadgeBackground;

  static const light = HecwaColors(
    primarySoftTint: Color(0xFFCCFBF1),
    cardBorder: Color(0xFFE2E8F0),
    dividerSubtle: Color(0xFFF1F5F9),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF475569),
    safeForeground: Color(0xFF15803D),
    safeBackground: Color(0xFFDCFCE7),
    cautionForeground: Color(0xFFB45309),
    cautionBackground: Color(0xFFFEF3C7),
    dangerForeground: Color(0xFFDC2626),
    dangerBackground: Color(0xFFFEE2E2),
    offlineBadgeForeground: Color(0xFF4F46E5),
    offlineBadgeBackground: Color(0xFFEEF2FF),
  );

  @override
  HecwaColors copyWith({
    Color? primarySoftTint,
    Color? cardBorder,
    Color? dividerSubtle,
    Color? textPrimary,
    Color? textSecondary,
    Color? safeForeground,
    Color? safeBackground,
    Color? cautionForeground,
    Color? cautionBackground,
    Color? dangerForeground,
    Color? dangerBackground,
    Color? offlineBadgeForeground,
    Color? offlineBadgeBackground,
  }) {
    return HecwaColors(
      primarySoftTint: primarySoftTint ?? this.primarySoftTint,
      cardBorder: cardBorder ?? this.cardBorder,
      dividerSubtle: dividerSubtle ?? this.dividerSubtle,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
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
    );
  }

  @override
  HecwaColors lerp(covariant ThemeExtension<HecwaColors>? other, double t) {
    if (other is! HecwaColors) return this;
    return HecwaColors(
      primarySoftTint: Color.lerp(primarySoftTint, other.primarySoftTint, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      dividerSubtle: Color.lerp(dividerSubtle, other.dividerSubtle, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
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
    );
  }
}

extension HecwaThemeContext on BuildContext {
  HecwaColors get hecwaColors =>
      Theme.of(this).extension<HecwaColors>() ?? HecwaColors.light;
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get textStyles => Theme.of(this).textTheme;
}
