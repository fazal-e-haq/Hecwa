import 'package:material_ui/material_ui.dart';

import '../../theme/hecwa_colors.dart';

/// Visual styles for [AppIconButton].
enum AppIconButtonVariant { standard, surface, tonal, primary, danger }

/// Unified Hecwa icon button widget (`lib/core/widgets/iconButton/app_icon_button.dart`).
///
/// Wraps [IconButton] with consistent circular surface/tonal/primary chrome,
/// optional notification indicator dot, tooltip, and compact sizing.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.variant = AppIconButtonVariant.standard,
    this.iconSize = 20,
    this.size,
    this.color,
    this.backgroundColor,
    this.borderColor,
    this.showBadgeDot = false,
    this.badgeColor,
    this.compact = false,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final AppIconButtonVariant variant;
  final double iconSize;
  final double? size;
  final Color? color;
  final Color? backgroundColor;
  final Color? borderColor;
  final bool showBadgeDot;
  final Color? badgeColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final colors = context.colors;
    final disabled = onPressed == null;

    final resolvedFg = switch (variant) {
      AppIconButtonVariant.standard => color ?? tokens.textPrimary,
      AppIconButtonVariant.surface => color ?? tokens.textPrimary,
      AppIconButtonVariant.tonal => color ?? colors.primary,
      AppIconButtonVariant.primary => color ?? Colors.white,
      AppIconButtonVariant.danger => color ?? tokens.dangerForeground,
    };

    final resolvedBg = switch (variant) {
      AppIconButtonVariant.standard => backgroundColor,
      AppIconButtonVariant.surface => backgroundColor ?? tokens.surfaceElevated,
      AppIconButtonVariant.tonal => backgroundColor ?? tokens.primarySoftTint,
      AppIconButtonVariant.primary => backgroundColor ?? colors.primary,
      AppIconButtonVariant.danger => backgroundColor ?? tokens.dangerBackground,
    };

    final effectiveColor = disabled
        ? resolvedFg.withValues(alpha: 0.35)
        : resolvedFg;

    final iconWidget = Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon, size: iconSize, color: effectiveColor),
        if (showBadgeDot)
          Positioned(
            right: -2,
            top: -2,
            child: Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: badgeColor ?? colors.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
      ],
    );

    final dim = size ?? (compact ? 36.0 : 40.0);
    final hasBorder =
        borderColor != null || variant == AppIconButtonVariant.surface;

    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      visualDensity: compact ? VisualDensity.compact : null,
      padding: EdgeInsets.zero,
      constraints: BoxConstraints(minWidth: dim, minHeight: dim),
      style: IconButton.styleFrom(
        backgroundColor: resolvedBg,
        foregroundColor: effectiveColor,
        fixedSize: Size(dim, dim),
        shape: CircleBorder(
          side: hasBorder
              ? BorderSide(color: borderColor ?? tokens.subtleBorder, width: 1)
              : BorderSide.none,
        ),
      ),
      icon: iconWidget,
    );
  }
}
