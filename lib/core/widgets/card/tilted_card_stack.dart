import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/hecwa_colors.dart';
import '../iconButton/app_icon_button.dart';
import '../text/app_text.dart';

/// Interactive tilted stacked card deck inspired by editorial swipeable stacks.
///
/// Renders up to 3 layered cards with fanned rotations and soft ambient depth.
/// Users can swipe the front card left (next) or right (previous) smoothly at
/// 30fps–120fps, or tap the subtle pagination controls below.
class HecwaTiltedCardStack<T> extends StatefulWidget {
  const HecwaTiltedCardStack({
    super.key,
    required this.items,
    required this.itemBuilder,
    this.height = 248,
    this.selectedIndex,
    this.onIndexChanged,
    this.showControls = true,
    this.swipeHintLabel = 'Swipe card',
  });

  final List<T> items;
  final Widget Function(BuildContext context, T item, bool isFront) itemBuilder;
  final double height;
  final int? selectedIndex;
  final ValueChanged<int>? onIndexChanged;
  final bool showControls;
  final String swipeHintLabel;

  @override
  State<HecwaTiltedCardStack<T>> createState() =>
      _HecwaTiltedCardStackState<T>();
}

class _HecwaTiltedCardStackState<T> extends State<HecwaTiltedCardStack<T>>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  )..addListener(_onAnimTick);

  int _index = 0;
  double _dragDx = 0;
  double _animStartDx = 0;
  double _animEndDx = 0;
  int _pendingDelta = 0;

  @override
  void initState() {
    super.initState();
    _syncSelectedIndex();
  }

  @override
  void didUpdateWidget(covariant HecwaTiltedCardStack<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.items.isEmpty) {
      _index = 0;
      _dragDx = 0;
      return;
    }
    if (widget.selectedIndex != null &&
        widget.selectedIndex != oldWidget.selectedIndex) {
      _syncSelectedIndex();
    } else if (_index >= widget.items.length) {
      _index = 0;
      _dragDx = 0;
    }
  }

  void _syncSelectedIndex() {
    if (widget.items.isEmpty) {
      _index = 0;
      return;
    }
    if (widget.selectedIndex != null) {
      _index = widget.selectedIndex!.clamp(0, widget.items.length - 1);
    }
  }

  void _onAnimTick() {
    if (!mounted) return;
    final curve = _pendingDelta == 0 ? Curves.easeOutBack : Curves.easeOutCubic;
    final t = curve.transform(_animCtrl.value);
    setState(() {
      _dragDx = _animStartDx + (_animEndDx - _animStartDx) * t;
    });
  }

  @override
  void dispose() {
    _animCtrl.removeListener(_onAnimTick);
    _animCtrl.dispose();
    super.dispose();
  }

  void _stepBy(int delta, {double? exitWidth}) {
    if (widget.items.length <= 1 || _animCtrl.isAnimating) return;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final nextIndex =
        (_index + delta + widget.items.length) % widget.items.length;

    if (reducedMotion) {
      setState(() {
        _index = nextIndex;
        _dragDx = 0;
      });
      widget.onIndexChanged?.call(nextIndex);
      return;
    }

    _pendingDelta = delta;
    _animStartDx = _dragDx;
    final travel = (exitWidth ?? 340.0) * 1.15;
    _animEndDx = delta > 0 ? -travel : travel;
    _animCtrl.duration = const Duration(milliseconds: 220);
    _animCtrl.forward(from: 0).then((_) {
      if (!mounted) return;
      setState(() {
        _index = nextIndex;
        _dragDx = 0;
        _pendingDelta = 0;
      });
      widget.onIndexChanged?.call(nextIndex);
    });
  }

  void _springBack() {
    _pendingDelta = 0;
    _animStartDx = _dragDx;
    _animEndDx = 0;
    _animCtrl.duration = const Duration(milliseconds: 230);
    _animCtrl.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();

    final count = widget.items.length;
    final safeIndex = _index % count;
    final visibleDepth = math.min(count, 3);
    final tokens = context.hecwaColors;
    final colors = context.colors;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 360.0;
            final cardWidth = (maxWidth - 26).clamp(220.0, 396.0);
            final dragProgress = (_dragDx.abs() / (cardWidth * 0.65)).clamp(
              0.0,
              1.0,
            );

            // Build from back-most layer to front-most layer.
            final layers = <Widget>[];
            for (var depth = visibleDepth - 1; depth >= 0; depth--) {
              final itemIdx = (safeIndex + depth) % count;
              final item = widget.items[itemIdx];
              final isFront = depth == 0;

              // Organic fanned card geometry matching the tilted stacked reference:
              // - Front card: subtle organic tilt (-0.026 rad), follows user drag
              // - Middle card: opposite fan (+0.058 rad), scales smoothly forward on drag
              // - Back card: subtle counter-fan (-0.068 rad), scales forward on drag
              double scale;
              double rotation;
              double offsetX;
              double offsetY;
              double opacity;

              if (isFront) {
                scale = 1.0;
                rotation =
                    -0.024 + (_dragDx / (cardWidth * 1.45)).clamp(-0.22, 0.22);
                offsetX = _dragDx;
                offsetY = _dragDx.abs() * 0.05;
                opacity = (1.0 - (dragProgress * 0.28)).clamp(0.72, 1.0);
              } else if (depth == 1) {
                scale = 0.945 + (0.055 * dragProgress);
                rotation = 0.056 * (1.0 - dragProgress) - 0.024 * dragProgress;
                offsetX = 7.0 * (1.0 - dragProgress);
                offsetY = 5.0 * (1.0 - dragProgress);
                opacity = 0.96;
              } else {
                scale = 0.895 + (0.05 * dragProgress);
                rotation = -0.064 * (1.0 - dragProgress) + 0.056 * dragProgress;
                offsetX = -8.0 * (1.0 - dragProgress);
                offsetY = 9.0 * (1.0 - dragProgress);
                opacity = 0.88;
              }

              Widget cardWidget = SizedBox(
                width: cardWidth,
                height: widget.height,
                child: widget.itemBuilder(context, item, isFront),
              );

              if (!isFront) {
                cardWidget = IgnorePointer(
                  child: ExcludeSemantics(child: cardWidget),
                );
              } else if (count > 1) {
                cardWidget = GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragUpdate: (details) {
                    if (_animCtrl.isAnimating) return;
                    setState(() {
                      _dragDx += details.delta.dx;
                    });
                  },
                  onHorizontalDragEnd: (details) {
                    if (_animCtrl.isAnimating) return;
                    final velocity = details.primaryVelocity ?? 0;
                    final swipedLeft = _dragDx < -70 || velocity < -380;
                    final swipedRight = _dragDx > 70 || velocity > 380;
                    if (swipedLeft) {
                      _stepBy(1, exitWidth: cardWidth);
                    } else if (swipedRight) {
                      _stepBy(-1, exitWidth: cardWidth);
                    } else {
                      _springBack();
                    }
                  },
                  onHorizontalDragCancel: _springBack,
                  child: cardWidget,
                );
              }

              layers.add(
                Transform.translate(
                  offset: Offset(offsetX, offsetY),
                  child: Transform.rotate(
                    angle: rotation,
                    alignment: Alignment.center,
                    child: Transform.scale(
                      scale: scale,
                      alignment: Alignment.center,
                      child: Opacity(opacity: opacity, child: cardWidget),
                    ),
                  ),
                ),
              );
            }

            return RepaintBoundary(
              child: SizedBox(
                height: widget.height + 28,
                width: double.infinity,
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: layers,
                ),
              ),
            );
          },
        ),

        // Subtle controls + dot indicator for swipeable stack
        if (widget.showControls && count > 1) ...[
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIconButton(
                compact: true,
                tooltip: 'Previous',
                icon: LucideIcons.chevronLeft,
                iconSize: 17,
                color: tokens.textSecondary,
                onPressed: () => _stepBy(-1),
              ),
              const SizedBox(width: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < math.min(count, 6); i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      width: (safeIndex % math.min(count, 6)) == i ? 20 : 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 2.5),
                      decoration: BoxDecoration(
                        color: (safeIndex % math.min(count, 6)) == i
                            ? colors.primary
                            : tokens.subtleBorder,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 8),
              AppText(
                '${safeIndex + 1}/$count',
                variant: AppTextVariant.labelSmall,
                color: tokens.textMuted,
                fontWeight: FontWeight.w600,
              ),
              const SizedBox(width: 4),
              AppIconButton(
                compact: true,
                tooltip: 'Next',
                icon: LucideIcons.chevronRight,
                iconSize: 17,
                color: tokens.textSecondary,
                onPressed: () => _stepBy(1),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
