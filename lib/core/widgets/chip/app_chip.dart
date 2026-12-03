import 'package:material_ui/material_ui.dart';

import '../../theme/hecwa_colors.dart';
import '../text/app_text.dart';

/// Unified selectable pill chip (`lib/core/widgets/chip/app_chip.dart`).
///
/// Renders cleanly in Light & Dark themes with bundled `IBMPlexSans` text,
/// optional leading icon, and emerald active highlight.
class AppChip extends StatelessWidget {
  const AppChip({
    super.key,
    required this.label,
    this.selected = false,
    this.icon,
    this.onTap,
    this.selectedColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
  });

  final String label;
  final bool selected;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color? selectedColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final accent = selectedColor ?? context.colors.primary;
    final bg = selected
        ? accent.withValues(alpha: context.isDark ? 0.22 : 0.13)
        : tokens.surfaceElevated;
    final border = selected ? accent : tokens.subtleBorder;
    final fg = selected ? accent : tokens.textPrimary;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border, width: selected ? 1.3 : 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: fg),
                const SizedBox(width: 6),
              ],
              AppText(
                label,
                variant: AppTextVariant.labelMedium,
                color: fg,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
