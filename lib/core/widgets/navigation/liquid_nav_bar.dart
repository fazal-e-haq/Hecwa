import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/hecwa_colors.dart';
import '../text/app_text.dart';

/// Immutable tab descriptor shared by [HecwaBottomBar] and [HecwaSideBar].
@immutable
class HecwaBottomBarItem {
  const HecwaBottomBarItem({
    required this.icon,
    required this.label,
    required this.route,
    this.badgeText,
  });

  final IconData icon;
  final String label;
  final String route;
  final String? badgeText;
}

/// Compact floating stadium-pill navigation bar with crisp color-change selection
/// (no heavy green dome animation).
///
/// Supports both horizontal bottom-bar mode ([Axis.horizontal]) and vertical
/// tablet sidebar mode ([Axis.vertical]) with full RTL & Bara Text responsiveness.
class HecwaLiquidNavBar extends StatelessWidget {
  const HecwaLiquidNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.axis = Axis.horizontal,
  });

  final List<HecwaBottomBarItem> items;
  final int? selectedIndex;
  final ValueChanged<int> onSelected;
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.hecwaColors;
    final isDark = context.isDark;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final isVertical = axis == Axis.vertical;

    final barBreadth = isVertical
        ? (textScale > 1.15 ? 78.0 : 68.0)
        : (textScale > 1.15 ? 64.0 : 58.0);
    final capsuleRadius = barBreadth / 2;

    final inactiveColor = isDark
        ? tokens.textSecondary
        : const Color(0xFF64748B);

    final children = List.generate(items.length, (index) {
      final item = items[index];
      final selected = selectedIndex == index;
      return Expanded(
        child: _ColorShiftTabItem(
          item: item,
          isSelected: selected,
          activeColor: colors.primary,
          inactiveColor: inactiveColor,
          axis: axis,
          onTap: () => onSelected(index),
        ),
      );
    });

    Widget buildCapsule(double? verticalHeight) {
      return RepaintBoundary(
        child: Container(
          width: isVertical ? barBreadth : null,
          height: isVertical ? verticalHeight : barBreadth,
          decoration: BoxDecoration(
            color: tokens.surfaceElevated,
            borderRadius: BorderRadius.circular(capsuleRadius),
            border: Border.all(
              color: isDark
                  ? tokens.subtleBorder
                  : tokens.subtleBorder.withValues(alpha: 0.78),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: isDark
                    ? Colors.black.withValues(alpha: 0.42)
                    : const Color(0xFF0F172A).withValues(alpha: 0.09),
                blurRadius: isDark ? 22 : 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Padding(
            padding: isVertical
                ? const EdgeInsets.symmetric(vertical: 8, horizontal: 4)
                : const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: isVertical
                ? Column(children: children)
                : Row(children: children),
          ),
        ),
      );
    }

    if (isVertical) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final idealHeight =
              (items.length * (textScale > 1.15 ? 78.0 : 72.0)) + 16.0;
          final maxH = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : 320.0;
          final resolvedHeight = math.min(320.0, math.min(idealHeight, maxH));
          return buildCapsule(resolvedHeight);
        },
      );
    }

    return buildCapsule(null);
  }
}

class _ColorShiftTabItem extends StatelessWidget {
  const _ColorShiftTabItem({
    required this.item,
    required this.isSelected,
    required this.activeColor,
    required this.inactiveColor,
    required this.axis,
    required this.onTap,
  });

  final HecwaBottomBarItem item;
  final bool isSelected;
  final Color activeColor;
  final Color inactiveColor;
  final Axis axis;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isVertical = axis == Axis.vertical;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 200);
    final targetColor = isSelected ? activeColor : inactiveColor;

    return Semantics(
      button: true,
      selected: isSelected,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: targetColor),
          duration: duration,
          curve: Curves.easeOutCubic,
          builder: (context, animatedColor, _) {
            final color = animatedColor ?? targetColor;
            return Center(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: isVertical ? 2 : 4,
                  vertical: 2,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedScale(
                      scale: isSelected ? 1.07 : 1.0,
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      child: Icon(item.icon, size: 20, color: color),
                    ),
                    const SizedBox(height: 2),
                    AppText(
                      item.label,
                      variant: AppTextVariant.labelSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      fontSize: 10.5,
                      fontWeight: isSelected
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: color,
                      height: 1.15,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
