import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/hecwa_colors.dart';
import '../text/app_text.dart';

/// Unified Hecwa list row widget (`lib/core/widgets/listTile/app_list_tile.dart`).
///
/// Supports icon badge leading tiles, custom leading widgets, bundled `IBMPlexSans`
/// title/subtitle typography, trailing widgets or RTL-aware chevrons, optional
/// toggle switch via [AppListTile.toggle], and selectable/card styling.
class AppListTile extends StatelessWidget {
  const AppListTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leadingIcon,
    this.leading,
    this.leadingTint,
    this.iconColor,
    this.titleColor,
    this.trailing,
    this.showChevron = false,
    this.selected = false,
    this.cardStyle = false,
    this.dense = false,
    this.radius = 18,
    this.padding,
    this.onTap,
    this.onLongPress,
  }) : _isToggle = false,
       toggleValue = false,
       onToggleChanged = null;

  const AppListTile.toggle({
    super.key,
    required this.title,
    required this.toggleValue,
    required this.onToggleChanged,
    this.subtitle,
    this.leadingIcon,
    this.leading,
    this.leadingTint,
    this.iconColor,
    this.titleColor,
    this.cardStyle = false,
    this.dense = false,
    this.radius = 18,
    this.padding,
  }) : _isToggle = true,
       trailing = null,
       showChevron = false,
       selected = false,
       onTap = null,
       onLongPress = null;

  final String title;
  final String? subtitle;
  final IconData? leadingIcon;
  final Widget? leading;
  final Color? leadingTint;
  final Color? iconColor;
  final Color? titleColor;
  final Widget? trailing;
  final bool showChevron;
  final bool selected;
  final bool cardStyle;
  final bool dense;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  final bool _isToggle;
  final bool toggleValue;
  final ValueChanged<bool>? onToggleChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final primary = context.colors.primary;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final dark = context.isDark;

    Widget? resolvedLeading = leading;
    if (resolvedLeading == null && leadingIcon != null) {
      resolvedLeading = Container(
        width: dense ? 36 : 42,
        height: dense ? 36 : 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color:
              leadingTint ??
              (selected
                  ? primary.withValues(alpha: 0.22)
                  : tokens.primarySoftTint),
          borderRadius: BorderRadius.circular(dense ? 12 : 14),
        ),
        child: Icon(
          leadingIcon,
          size: dense ? 18 : 20,
          color: iconColor ?? primary,
        ),
      );
    }

    Widget? resolvedTrailing = trailing;
    if (_isToggle) {
      resolvedTrailing = Switch(
        value: toggleValue,
        onChanged: onToggleChanged,
      );
    } else if (resolvedTrailing == null && showChevron) {
      resolvedTrailing = Icon(
        isRtl ? LucideIcons.chevronLeft : LucideIcons.chevronRight,
        size: 18,
        color: tokens.textMuted,
      );
    }

    final effectiveTap = _isToggle
        ? (onToggleChanged != null
              ? () => onToggleChanged!(!toggleValue)
              : null)
        : onTap;

    final rowContent = Padding(
      padding:
          padding ??
          EdgeInsets.symmetric(
            horizontal: cardStyle ? 14 : 4,
            vertical: dense ? 10 : 13,
          ),
      child: Row(
        children: [
          if (resolvedLeading != null) ...[
            resolvedLeading,
            const SizedBox(width: 13),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AppText(
                  title,
                  variant: AppTextVariant.titleSmall,
                  fontWeight: FontWeight.w600,
                  color: titleColor ?? tokens.textPrimary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  AppText(
                    subtitle!,
                    variant: AppTextVariant.bodySmall,
                    color: tokens.textSecondary,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (resolvedTrailing != null) ...[
            const SizedBox(width: 10),
            resolvedTrailing,
          ],
        ],
      ),
    );

    final bgColor = selected
        ? primary.withValues(alpha: dark ? 0.16 : 0.09)
        : (cardStyle ? tokens.surfaceElevated : Colors.transparent);

    final border = selected
        ? Border.all(color: primary.withValues(alpha: 0.45), width: 1.2)
        : (cardStyle ? Border.all(color: tokens.subtleBorder, width: 1) : null);

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: border != null
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(radius),
                border: border,
              )
            : null,
        child: (effectiveTap == null && onLongPress == null)
            ? rowContent
            : InkWell(
                onTap: effectiveTap,
                onLongPress: onLongPress,
                borderRadius: BorderRadius.circular(radius),
                child: rowContent,
              ),
      ),
    );
  }
}
