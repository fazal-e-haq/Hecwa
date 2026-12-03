import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';
import '../text/app_text.dart';

/// Visual hierarchy variants for [AppButton].
enum AppButtonVariant { primary, tonal, outlined, text, danger }

/// Unified Hecwa button widget (`lib/core/widgets/button/app_button.dart`).
///
/// Wraps Material 3 [FilledButton], [OutlinedButton], and [TextButton] with
/// bundled `IBMPlexSans` typography, consistent stadium shapes, loading state,
/// and clinical Light/Dark contrast.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.onPressed,
    this.label,
    this.child,
    this.icon,
    this.leading,
    this.trailingIcon,
    this.variant = AppButtonVariant.primary,
    this.isLoading = false,
    this.expand = false,
    this.compact = false,
    this.foregroundColor,
    this.backgroundColor,
    this.borderColor,
    this.style,
  }) : assert(
         label != null || child != null,
         'AppButton requires either label or child.',
       );

  const AppButton.primary({
    super.key,
    required this.onPressed,
    this.label,
    this.child,
    this.icon,
    this.leading,
    this.trailingIcon,
    this.isLoading = false,
    this.expand = false,
    this.compact = false,
    this.foregroundColor,
    this.backgroundColor,
    this.style,
  }) : variant = AppButtonVariant.primary,
       borderColor = null;

  const AppButton.tonal({
    super.key,
    required this.onPressed,
    this.label,
    this.child,
    this.icon,
    this.leading,
    this.trailingIcon,
    this.isLoading = false,
    this.expand = false,
    this.compact = false,
    this.foregroundColor,
    this.backgroundColor,
    this.style,
  }) : variant = AppButtonVariant.tonal,
       borderColor = null;

  const AppButton.outlined({
    super.key,
    required this.onPressed,
    this.label,
    this.child,
    this.icon,
    this.leading,
    this.trailingIcon,
    this.isLoading = false,
    this.expand = false,
    this.compact = false,
    this.foregroundColor,
    this.backgroundColor,
    this.borderColor,
    this.style,
  }) : variant = AppButtonVariant.outlined;

  const AppButton.text({
    super.key,
    required this.onPressed,
    this.label,
    this.child,
    this.icon,
    this.leading,
    this.trailingIcon,
    this.isLoading = false,
    this.expand = false,
    this.compact = false,
    this.foregroundColor,
    this.backgroundColor,
    this.style,
  }) : variant = AppButtonVariant.text,
       borderColor = null;

  const AppButton.danger({
    super.key,
    required this.onPressed,
    this.label,
    this.child,
    this.icon,
    this.leading,
    this.trailingIcon,
    this.isLoading = false,
    this.expand = false,
    this.compact = false,
    this.foregroundColor,
    this.backgroundColor,
    this.style,
  }) : variant = AppButtonVariant.danger,
       borderColor = null;

  final VoidCallback? onPressed;
  final String? label;
  final Widget? child;
  final IconData? icon;
  final Widget? leading;
  final IconData? trailingIcon;
  final AppButtonVariant variant;
  final bool isLoading;
  final bool expand;
  final bool compact;
  final Color? foregroundColor;
  final Color? backgroundColor;
  final Color? borderColor;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final colors = context.colors;
    final effectiveOnPressed = isLoading ? null : onPressed;

    final resolvedFg = switch (variant) {
      AppButtonVariant.primary => foregroundColor ?? Colors.white,
      AppButtonVariant.tonal => foregroundColor ?? colors.primary,
      AppButtonVariant.outlined => foregroundColor ?? tokens.textPrimary,
      AppButtonVariant.text => foregroundColor ?? colors.primary,
      AppButtonVariant.danger => foregroundColor ?? Colors.white,
    };

    final textStyle = TextStyle(
      fontFamily: AppTheme.fontFamily,
      fontSize: compact ? 13.5 : 15,
      fontWeight: FontWeight.w600,
    );

    final padding = compact
        ? const EdgeInsets.symmetric(horizontal: 14, vertical: 9)
        : null;
    final minimumSize = compact
        ? const Size(0, 38)
        : (expand ? const Size(double.infinity, 52) : null);

    Widget buildLabelWidget() {
      if (child != null) return child!;
      final textWidget = AppText(
        label!,
        variant: AppTextVariant.labelLarge,
        fontSize: compact ? 13.5 : 15,
        fontWeight: FontWeight.w600,
        color: resolvedFg,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
      if (trailingIcon == null) return textWidget;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: textWidget),
          const SizedBox(width: 6),
          Icon(trailingIcon, size: compact ? 15 : 17),
        ],
      );
    }

    Widget? leadingWidget;
    if (isLoading) {
      leadingWidget = SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: resolvedFg,
        ),
      );
    } else if (leading != null) {
      leadingWidget = leading;
    } else if (icon != null) {
      leadingWidget = Icon(icon, size: compact ? 16 : 18);
    }

    final labelWidget = buildLabelWidget();
    Widget button;

    switch (variant) {
      case AppButtonVariant.primary:
      case AppButtonVariant.danger:
        final bg = variant == AppButtonVariant.danger
            ? (backgroundColor ?? tokens.dangerForeground)
            : backgroundColor;
        final mergedStyle =
            FilledButton.styleFrom(
              backgroundColor: bg,
              foregroundColor: resolvedFg,
              padding: padding,
              minimumSize: minimumSize,
              visualDensity: compact ? VisualDensity.compact : null,
              textStyle: textStyle,
            ).merge(style);
        button = leadingWidget != null
            ? FilledButton.icon(
                onPressed: effectiveOnPressed,
                style: mergedStyle,
                icon: leadingWidget,
                label: labelWidget,
              )
            : FilledButton(
                onPressed: effectiveOnPressed,
                style: mergedStyle,
                child: labelWidget,
              );
      case AppButtonVariant.tonal:
        final mergedStyle =
            FilledButton.styleFrom(
              backgroundColor: backgroundColor ?? tokens.primarySoftTint,
              foregroundColor: resolvedFg,
              padding: padding,
              minimumSize: minimumSize,
              visualDensity: compact ? VisualDensity.compact : null,
              textStyle: textStyle,
            ).merge(style);
        button = leadingWidget != null
            ? FilledButton.tonalIcon(
                onPressed: effectiveOnPressed,
                style: mergedStyle,
                icon: leadingWidget,
                label: labelWidget,
              )
            : FilledButton.tonal(
                onPressed: effectiveOnPressed,
                style: mergedStyle,
                child: labelWidget,
              );
      case AppButtonVariant.outlined:
        final mergedStyle =
            OutlinedButton.styleFrom(
              backgroundColor: backgroundColor,
              foregroundColor: resolvedFg,
              side: borderColor != null
                  ? BorderSide(color: borderColor!)
                  : null,
              padding: padding,
              minimumSize: minimumSize,
              visualDensity: compact ? VisualDensity.compact : null,
              textStyle: textStyle,
            ).merge(style);
        button = leadingWidget != null
            ? OutlinedButton.icon(
                onPressed: effectiveOnPressed,
                style: mergedStyle,
                icon: leadingWidget,
                label: labelWidget,
              )
            : OutlinedButton(
                onPressed: effectiveOnPressed,
                style: mergedStyle,
                child: labelWidget,
              );
      case AppButtonVariant.text:
        final mergedStyle =
            TextButton.styleFrom(
              backgroundColor: backgroundColor,
              foregroundColor: resolvedFg,
              padding: padding,
              minimumSize: minimumSize,
              visualDensity: compact ? VisualDensity.compact : null,
              textStyle: textStyle,
            ).merge(style);
        button = leadingWidget != null
            ? TextButton.icon(
                onPressed: effectiveOnPressed,
                style: mergedStyle,
                icon: leadingWidget,
                label: labelWidget,
              )
            : TextButton(
                onPressed: effectiveOnPressed,
                style: mergedStyle,
                child: labelWidget,
              );
    }

    if (expand) {
      return SizedBox(width: double.infinity, child: button);
    }
    return button;
  }
}
