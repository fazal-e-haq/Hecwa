import 'package:material_ui/material_ui.dart';

import '../../theme/hecwa_colors.dart';

/// Unified Hecwa floating surface card (`lib/core/widgets/card/app_card.dart`).
///
/// Provides crisp 24px corners, whisper-soft ambient shadow in Light mode,
/// hairline architectural border in Dark mode, optional gradient/tint, and
/// InkWell tap feedback.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.margin,
    this.radius = 24,
    this.color,
    this.gradient,
    this.borderColor,
    this.borderWidth = 1,
    this.showBorder,
    this.elevated = true,
    this.onTap,
    this.onLongPress,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final Color? color;
  final Gradient? gradient;
  final Color? borderColor;
  final double borderWidth;
  final bool? showBorder;
  final bool elevated;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final dark = context.isDark;
    final effectiveShowBorder = showBorder ?? (dark || borderColor != null);

    final content = Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: (onTap == null && onLongPress == null)
          ? Padding(padding: padding, child: child)
          : InkWell(
              onTap: onTap,
              onLongPress: onLongPress,
              borderRadius: BorderRadius.circular(radius),
              child: Padding(padding: padding, child: child),
            ),
    );

    final card = Container(
      margin: margin,
      decoration: BoxDecoration(
        color: gradient == null ? (color ?? tokens.surfaceElevated) : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
        border: effectiveShowBorder
            ? Border.all(
                color: borderColor ?? tokens.subtleBorder,
                width: borderWidth,
              )
            : null,
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: tokens.shadowAmbient,
                  blurRadius: dark ? 20 : 24,
                  offset: Offset(0, dark ? 6 : 8),
                ),
              ]
            : null,
      ),
      child: content,
    );

    return card;
  }
}
