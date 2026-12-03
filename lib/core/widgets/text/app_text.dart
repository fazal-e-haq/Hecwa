import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';

/// Semantic typography slots matching Hecwa's Light & Dark [TextTheme].
enum AppTextVariant {
  displayLarge,
  displayMedium,
  displaySmall,
  headlineLarge,
  headlineMedium,
  headlineSmall,
  titleLarge,
  titleMedium,
  titleSmall,
  bodyLarge,
  bodyMedium,
  bodySmall,
  labelLarge,
  labelMedium,
  labelSmall,
}

/// Bundled IBM Plex Sans optical widths from `assets/fonts/ibm_plex_sans/`.
enum AppFontWidth { regular, semiCondensed, condensed }

/// Unified Hecwa text widget (`lib/core/widgets/text/app_text.dart`).
///
/// Always renders using the bundled `IBMPlexSans` font family from
/// `assets/fonts/ibm_plex_sans/` (or its SemiCondensed / Condensed variants),
/// automatically inherits Light/Dark clinical colors, and respects RTL & text scaling.
class AppText extends StatelessWidget {
  const AppText(
    this.data, {
    super.key,
    this.variant = AppTextVariant.bodyMedium,
    this.fontWidth = AppFontWidth.regular,
    this.color,
    this.fontSize,
    this.fontWeight,
    this.fontStyle,
    this.height,
    this.letterSpacing,
    this.decoration,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.softWrap,
    this.textDirection,
    this.semanticsLabel,
    this.style,
  }) : textSpan = null;

  /// Rich text variant enforcing the bundled `IBMPlexSans` font family on its base style.
  const AppText.rich(
    InlineSpan this.textSpan, {
    super.key,
    this.variant = AppTextVariant.bodyMedium,
    this.fontWidth = AppFontWidth.regular,
    this.color,
    this.fontSize,
    this.fontWeight,
    this.fontStyle,
    this.height,
    this.letterSpacing,
    this.decoration,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.softWrap,
    this.textDirection,
    this.semanticsLabel,
    this.style,
  }) : data = null;

  const AppText.display(
    this.data, {
    super.key,
    this.fontWidth = AppFontWidth.regular,
    this.color,
    this.fontSize,
    this.fontWeight,
    this.fontStyle,
    this.height,
    this.letterSpacing,
    this.decoration,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.softWrap,
    this.textDirection,
    this.semanticsLabel,
    this.style,
  }) : variant = AppTextVariant.displaySmall,
       textSpan = null;

  const AppText.headline(
    this.data, {
    super.key,
    this.fontWidth = AppFontWidth.regular,
    this.color,
    this.fontSize,
    this.fontWeight,
    this.fontStyle,
    this.height,
    this.letterSpacing,
    this.decoration,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.softWrap,
    this.textDirection,
    this.semanticsLabel,
    this.style,
  }) : variant = AppTextVariant.headlineSmall,
       textSpan = null;

  const AppText.title(
    this.data, {
    super.key,
    this.fontWidth = AppFontWidth.regular,
    this.color,
    this.fontSize,
    this.fontWeight,
    this.fontStyle,
    this.height,
    this.letterSpacing,
    this.decoration,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.softWrap,
    this.textDirection,
    this.semanticsLabel,
    this.style,
  }) : variant = AppTextVariant.titleMedium,
       textSpan = null;

  const AppText.body(
    this.data, {
    super.key,
    this.fontWidth = AppFontWidth.regular,
    this.color,
    this.fontSize,
    this.fontWeight,
    this.fontStyle,
    this.height,
    this.letterSpacing,
    this.decoration,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.softWrap,
    this.textDirection,
    this.semanticsLabel,
    this.style,
  }) : variant = AppTextVariant.bodyMedium,
       textSpan = null;

  const AppText.label(
    this.data, {
    super.key,
    this.fontWidth = AppFontWidth.regular,
    this.color,
    this.fontSize,
    this.fontWeight,
    this.fontStyle,
    this.height,
    this.letterSpacing,
    this.decoration,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.softWrap,
    this.textDirection,
    this.semanticsLabel,
    this.style,
  }) : variant = AppTextVariant.labelMedium,
       textSpan = null;

  const AppText.caption(
    this.data, {
    super.key,
    this.fontWidth = AppFontWidth.regular,
    this.color,
    this.fontSize,
    this.fontWeight,
    this.fontStyle,
    this.height,
    this.letterSpacing,
    this.decoration,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.softWrap,
    this.textDirection,
    this.semanticsLabel,
    this.style,
  }) : variant = AppTextVariant.bodySmall,
       textSpan = null;

  final String? data;
  final InlineSpan? textSpan;
  final AppTextVariant variant;
  final AppFontWidth fontWidth;
  final Color? color;
  final double? fontSize;
  final FontWeight? fontWeight;
  final FontStyle? fontStyle;
  final double? height;
  final double? letterSpacing;
  final TextDecoration? decoration;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final bool? softWrap;
  final TextDirection? textDirection;
  final String? semanticsLabel;
  final TextStyle? style;

  /// Resolves the bundled font family name for [fontWidth].
  static String resolveFontFamily(AppFontWidth width) {
    switch (width) {
      case AppFontWidth.regular:
        return AppTheme.fontFamily;
      case AppFontWidth.semiCondensed:
        return AppTheme.fontFamilySemiCondensed;
      case AppFontWidth.condensed:
        return AppTheme.fontFamilyCondensed;
    }
  }

  /// Resolves a complete [TextStyle] guaranteed to carry Hecwa's bundled font.
  static TextStyle resolveStyle(
    BuildContext context, {
    AppTextVariant variant = AppTextVariant.bodyMedium,
    AppFontWidth fontWidth = AppFontWidth.regular,
    Color? color,
    double? fontSize,
    FontWeight? fontWeight,
    FontStyle? fontStyle,
    double? height,
    double? letterSpacing,
    TextDecoration? decoration,
    TextStyle? style,
  }) {
    final textTheme = context.textStyles;
    final base = switch (variant) {
      AppTextVariant.displayLarge => textTheme.displayLarge,
      AppTextVariant.displayMedium => textTheme.displayMedium,
      AppTextVariant.displaySmall => textTheme.displaySmall,
      AppTextVariant.headlineLarge => textTheme.headlineLarge,
      AppTextVariant.headlineMedium => textTheme.headlineMedium,
      AppTextVariant.headlineSmall => textTheme.headlineSmall,
      AppTextVariant.titleLarge => textTheme.titleLarge,
      AppTextVariant.titleMedium => textTheme.titleMedium,
      AppTextVariant.titleSmall => textTheme.titleSmall,
      AppTextVariant.bodyLarge => textTheme.bodyLarge,
      AppTextVariant.bodyMedium => textTheme.bodyMedium,
      AppTextVariant.bodySmall => textTheme.bodySmall,
      AppTextVariant.labelLarge => textTheme.labelLarge,
      AppTextVariant.labelMedium => textTheme.labelMedium,
      AppTextVariant.labelSmall => textTheme.labelSmall,
    };

    final family = resolveFontFamily(fontWidth);
    final merged = (base ?? const TextStyle()).merge(style);
    return merged.copyWith(
      fontFamily: style?.fontFamily ?? family,
      color: color ?? merged.color,
      fontSize: fontSize ?? merged.fontSize,
      fontWeight: fontWeight ?? merged.fontWeight,
      fontStyle: fontStyle ?? merged.fontStyle,
      height: height ?? merged.height,
      letterSpacing: letterSpacing ?? merged.letterSpacing,
      decoration: decoration ?? merged.decoration,
    );
  }

  @override
  Widget build(BuildContext context) {
    final resolved = resolveStyle(
      context,
      variant: variant,
      fontWidth: fontWidth,
      color: color,
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontStyle: fontStyle,
      height: height,
      letterSpacing: letterSpacing,
      decoration: decoration,
      style: style,
    );

    if (textSpan != null) {
      return Text.rich(
        textSpan!,
        style: resolved,
        maxLines: maxLines,
        overflow: overflow,
        textAlign: textAlign,
        softWrap: softWrap,
        textDirection: textDirection,
        semanticsLabel: semanticsLabel,
      );
    }

    return Text(
      data ?? '',
      style: resolved,
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
      softWrap: softWrap,
      textDirection: textDirection,
      semanticsLabel: semanticsLabel,
    );
  }
}
