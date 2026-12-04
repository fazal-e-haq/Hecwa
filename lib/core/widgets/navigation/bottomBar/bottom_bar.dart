import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:material_ui/material_ui.dart';

import '../../../theme/hecwa_colors.dart';
import '../../hecwa_ai_orb.dart';
import '../liquid_nav_bar.dart';

export '../liquid_nav_bar.dart' show HecwaBottomBarItem;

/// Tracks the last tapped screen center of the right-side circular AI button
/// so the Assistant screen expands directly out of the circle and de-expands
/// back into the exact same spot when closed.
abstract final class HecwaAiTransitionOrigin {
  static Offset? lastTapOffset;

  static void recordFromContext(BuildContext context) {
    final renderBox = context.findRenderObject();
    if (renderBox is RenderBox && renderBox.hasSize) {
      lastTapOffset = renderBox.localToGlobal(
        renderBox.size.center(Offset.zero),
      );
    }
  }

  /// Resolves the circle reveal center, falling back cleanly to the trailing
  /// bottom dock position when `/assistant` is pushed programmatically.
  static Offset resolve(Size screenSize, {required bool isRtl}) {
    final recorded = lastTapOffset;
    if (recorded != null &&
        recorded.dx >= 0 &&
        recorded.dx <= screenSize.width &&
        recorded.dy >= 0 &&
        recorded.dy <= screenSize.height) {
      return recorded;
    }
    return Offset(
      isRtl ? 46.0 : math.max(46.0, screenSize.width - 46.0),
      math.max(46.0, screenSize.height - 46.0),
    );
  }
}

/// Compact floating 3-tab stadium-pill bottom navigation bar paired with an
/// external circular [HecwaAiFab] positioned beside it on the trailing side
/// (NOT inside the bottom bar capsule).
class HecwaBottomBar extends StatelessWidget {
  const HecwaBottomBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.trailing,
  });

  /// Strictly 3 primary navigation tabs: Home, Tracker, Profile.
  final List<HecwaBottomBarItem> items;

  /// Active tab index (`0..items.length - 1`), or `null` when on a non-tab route
  /// such as Scan, AI Assistant, or Sehat File.
  final int? selectedIndex;

  final ValueChanged<int> onSelected;

  /// External circular AI button placed cleanly to the right of the pill bar.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Center(
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 268),
                    child: HecwaLiquidNavBar(
                      items: items,
                      selectedIndex: selectedIndex,
                      onSelected: onSelected,
                      axis: Axis.horizontal,
                    ),
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 12), trailing!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Circular AI launcher button placed beside the compact bottom bar (mobile)
/// or below the compact tablet sidebar.
///
/// - **Tap**: Records its screen position and expands into the full Hecwa AI
///   Assistant screen (de-expanding back into this circle on close).
/// - **Custom AI icon**: Drop your icon at [customIconAsset] (`assets/icons/ai_icon.png`)
///   or pass [iconAsset]; automatically falls back to [HecwaAiMark] until provided.
class HecwaAiFab extends StatefulWidget {
  const HecwaAiFab({
    super.key,
    required this.onTap,
    required this.tooltip,
    this.isActive = false,
    this.iconAsset,
    this.size = 58,
  });

  /// Drop-in path for your custom AI button icon.
  static const String customIconAsset = 'assets/icons/ai_icon.png';

  final VoidCallback onTap;
  final String tooltip;
  final bool isActive;
  final String? iconAsset;
  final double size;

  @override
  State<HecwaAiFab> createState() => _HecwaAiFabState();
}

class _HecwaAiFabState extends State<HecwaAiFab> {
  bool _pressed = false;
  bool _held = false;
  Timer? _pressWindow;
  int? _pointer;

  void _handleTap() {
    if (_held) return;
    HecwaAiTransitionOrigin.recordFromContext(context);
    widget.onTap();
  }

  @override
  void dispose() {
    _pressWindow?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.hecwaColors;
    final isDark = context.isDark;
    final dim = widget.size;
    final iconSize = dim * 0.60;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cachePx = (iconSize * dpr).round().clamp(1, 256);

    final fallbackMark = HecwaAiMark(
      size: iconSize,
      color: Colors.white,
      accentColor: const Color(0xFF99F6E4),
    );

    return Tooltip(
      message: widget.tooltip,
      triggerMode: TooltipTriggerMode.manual,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        hint: 'Opens the in-app assistant',
        onTap: widget.onTap,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if (_pointer != null) return;
            _pointer = event.pointer;
            _held = false;
            _pressWindow?.cancel();
            _pressWindow = Timer(kLongPressTimeout, () => _held = true);
          },
          onPointerUp: (event) {
            if (_pointer != event.pointer) return;
            _pressWindow?.cancel();
            _pointer = null;
          },
          onPointerCancel: (event) {
            if (_pointer != event.pointer) return;
            _pressWindow?.cancel();
            _pointer = null;
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: _handleTap,
            child: AnimatedScale(
              scale: _pressed ? 0.90 : 1.0,
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOutCubic,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                width: dim,
                height: dim,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.primary,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [colors.primary, tokens.primaryGradientEnd],
                  ),
                  border: Border.all(
                    color: widget.isActive || _pressed
                        ? Colors.white.withValues(alpha: 0.92)
                        : (isDark
                              ? Colors.white.withValues(alpha: 0.22)
                              : Colors.white.withValues(alpha: 0.65)),
                    width: widget.isActive || _pressed ? 2.2 : 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: colors.primary.withValues(
                        alpha: _pressed ? 0.50 : (isDark ? 0.40 : 0.34),
                      ),
                      blurRadius: _pressed ? 22 : 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Center(
                  child: Image.asset(
                    widget.iconAsset ?? HecwaAiFab.customIconAsset,
                    width: iconSize,
                    height: iconSize,
                    cacheWidth: cachePx,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => fallbackMark,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
