import 'dart:async';
import 'dart:ui' as ui;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../theme/hecwa_colors.dart';

/// Tactile scale-on-press wrapper giving Dribbble/iOS-grade spring responsiveness.
/// - Pass [onTap] when wrapping non-interactive visuals (cards, circles, nav pills).
/// - Omit [onTap] (and optionally pass [enabled]) when wrapping a [FilledButton]
///   or [HecwaSurface] that handles its own tap — uses [Listener] so taps never
///   double-fire or fight in the gesture arena.
class BouncyTap extends StatefulWidget {
  const BouncyTap({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.97,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final bool enabled;

  @override
  State<BouncyTap> createState() => _BouncyTapState();
}

class _BouncyTapState extends State<BouncyTap> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;

    final animatedChild = AnimatedScale(
      scale: _pressed ? widget.scale : 1.0,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
      child: widget.child,
    );

    if (widget.onTap == null) {
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => setState(() => _pressed = true),
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: animatedChild,
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap?.call();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: animatedChild,
    );
  }
}

/// Primary floating surface for Hecwa 2.0: pure white, generous 24px corners,
/// whisper-soft ambient shadow, ZERO heavy borders, NEVER nested inside another card.
class HecwaSurface extends StatelessWidget {
  const HecwaSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = 24,
    this.color,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final box = Container(
      decoration: BoxDecoration(
        color: color ?? tokens.surfaceElevated,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: tokens.shadowAmbient,
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? Padding(padding: padding, child: child)
            : InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(radius),
                child: Padding(padding: padding, child: child),
              ),
      ),
    );

    return box;
  }
}

/// Responsive preset sizing for the official Hecwa PNG brand mark.
enum HecwaLogoSize { splash, header, sidebar }

/// Responsive, crisp PNG brand logo widget (`assets/illustrations/brand_logo.png`).
/// Automatically adapts its dimensions and corner radius across compact phones,
/// landscape screens, tablets, and widescreen desktop browsers.
class HecwaBrandLogo extends StatelessWidget {
  const HecwaBrandLogo({
    super.key,
    this.preset = HecwaLogoSize.header,
    this.sizeOverride,
    this.elevated = false,
  });

  final HecwaLogoSize preset;
  final double? sizeOverride;
  final bool elevated;

  static double resolveSize(BuildContext context, HecwaLogoSize preset) {
    final screen = MediaQuery.sizeOf(context);
    switch (preset) {
      case HecwaLogoSize.splash:
        final byShortSide = (screen.shortestSide * 0.25).clamp(84.0, 132.0);
        final byHeight = (screen.height * 0.24).clamp(72.0, 132.0);
        return byShortSide < byHeight ? byShortSide : byHeight;
      case HecwaLogoSize.header:
        return (screen.width * 0.085).clamp(32.0, 40.0);
      case HecwaLogoSize.sidebar:
        return screen.width >= 1120 ? 44.0 : 40.0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final dim = sizeOverride ?? resolveSize(context, preset);
    final radius = (dim * 0.27).clamp(8.0, 36.0);

    return Container(
      width: dim,
      height: dim,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: const Color(0xFF137F6E).withValues(alpha: 0.22),
                  blurRadius: dim * 0.28,
                  offset: Offset(0, dim * 0.09),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.asset(
          'assets/illustrations/brand_logo.png',
          width: dim,
          height: dim,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          gaplessPlayback: true,
          semanticLabel: 'Hecwa logo',
        ),
      ),
    );
  }
}

/// Clean, editorial Illustration / Asset Placeholder Slot.
/// Automatically renders `Image.asset(assetPath)` once you drop the artwork file
/// into `assets/illustrations/` or `assets/icons/`. Until then, renders a serene,
/// proportioned dashed placeholder clearly marking what illustration is needed.
class HecwaAssetSlot extends StatelessWidget {
  const HecwaAssetSlot({
    super.key,
    required this.assetPath,
    required this.label,
    required this.dimensionsHint,
    this.width,
    this.height = 220,
    this.radius = 28,
    this.darkOnEmerald = false,
    this.compact = false,
  });

  final String assetPath;
  final String label;
  final String dimensionsHint;
  final double? width;
  final double height;
  final double radius;
  final bool darkOnEmerald;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.asset(
          assetPath,
          width: width,
          height: height,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          gaplessPlayback: true,
          errorBuilder: (context, _, _) => _EmptyIllustrationPlaceholder(
            label: label,
            assetName: assetPath.split('/').last,
            dimensionsHint: dimensionsHint,
            radius: radius,
            darkOnEmerald: darkOnEmerald,
            compact: compact,
          ),
        ),
      ),
    );
  }
}

class _EmptyIllustrationPlaceholder extends StatelessWidget {
  const _EmptyIllustrationPlaceholder({
    required this.label,
    required this.assetName,
    required this.dimensionsHint,
    required this.radius,
    required this.darkOnEmerald,
    required this.compact,
  });

  final String label;
  final String assetName;
  final String dimensionsHint;
  final double radius;
  final bool darkOnEmerald;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final bg = darkOnEmerald
        ? Colors.white.withValues(alpha: 0.14)
        : tokens.slotBackground;
    final stroke = darkOnEmerald
        ? Colors.white.withValues(alpha: 0.45)
        : context.colors.primary.withValues(alpha: 0.28);
    final fg = darkOnEmerald ? Colors.white : tokens.textSecondary;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isTiny =
            constraints.maxWidth < 68 || constraints.maxHeight < 68;
        return CustomPaint(
          painter: _DashedRoundedRectPainter(color: stroke, radius: radius),
          child: Container(
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(radius),
            ),
            alignment: Alignment.center,
            padding: EdgeInsets.all(isTiny ? 6 : (compact ? 8 : 20)),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: isTiny
                  ? Icon(
                      LucideIcons.imagePlus,
                      size: 18,
                      color: fg.withValues(alpha: 0.85),
                    )
                  : ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: (constraints.maxWidth.isFinite
                                ? constraints.maxWidth - (compact ? 16 : 40)
                                : 280.0)
                            .clamp(60.0, 420.0)
                            .toDouble(),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.imagePlus,
                            size: compact ? 20 : 30,
                            color: fg.withValues(alpha: 0.8),
                          ),
                          SizedBox(height: compact ? 5 : 10),
                          Text(
                            compact
                                ? 'Illustration\nRequired'
                                : 'Illustration Required',
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: context.textStyles.labelMedium?.copyWith(
                              color: fg,
                              fontWeight: FontWeight.w700,
                              fontSize: compact ? 10.5 : 13,
                            ),
                          ),
                          if (!compact) ...[
                            const SizedBox(height: 4),
                            Text(
                              label,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: context.textStyles.bodyMedium?.copyWith(
                                color: fg.withValues(alpha: 0.85),
                                fontSize: 12.5,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '$assetName · $dimensionsHint',
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textStyles.labelSmall?.copyWith(
                                color: fg.withValues(alpha: 0.7),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _DashedRoundedRectPainter extends CustomPainter {
  _DashedRoundedRectPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(1, 1, size.width - 2, size.height - 2),
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    final dashedPath = Path();
    const dashWidth = 7.0;
    const dashSpace = 5.0;

    for (final ui.PathMetric metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        dashedPath.addPath(
          metric.extractPath(distance, distance + dashWidth),
          Offset.zero,
        );
        distance += dashWidth + dashSpace;
      }
    }
    canvas.drawPath(dashedPath, paint);
  }

  @override
  bool shouldRepaint(covariant _DashedRoundedRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

/// Minimal inline status dot (replaces noisy header pill badges).
class InlineStatusDot extends StatelessWidget {
  const InlineStatusDot({
    super.key,
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.textStyles.labelSmall?.copyWith(
              color: context.hecwaColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

enum ClinicalTone { primary, safe, caution, danger, offline }

/// Soft borderless semantic tag — use SPARINGLY (max 1 per card for high-signal alerts/savings).
class SemanticTag extends StatelessWidget {
  const SemanticTag({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
  });

  final String label;
  final ClinicalTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final colors = context.colors;

    final (fg, bg) = switch (tone) {
      ClinicalTone.primary => (colors.primary, tokens.primarySoftTint),
      ClinicalTone.safe => (tokens.safeForeground, tokens.safeBackground),
      ClinicalTone.caution => (
        tokens.cautionForeground,
        tokens.cautionBackground,
      ),
      ClinicalTone.danger => (tokens.dangerForeground, tokens.dangerBackground),
      ClinicalTone.offline => (
        tokens.offlineBadgeForeground,
        tokens.offlineBadgeBackground,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textStyles.labelSmall?.copyWith(
                color: fg,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Clean bottom-sheet top drag pill.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 40,
        height: 4,
        margin: const EdgeInsets.only(bottom: 18),
        decoration: BoxDecoration(
          color: context.hecwaColors.subtleBorder,
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
  }
}

/// Quiet, accessible clinical safety disclaimer without boxy alert framing.
class SubtleDisclaimerText extends StatelessWidget {
  const SubtleDisclaimerText({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              LucideIcons.shieldCheck,
              size: 14,
              color: tokens.textMuted,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: context.textStyles.labelSmall?.copyWith(
                color: tokens.textMuted,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Smooth staggered fade + gentle upward slide entrance animation.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 380),
    this.offsetY = 14,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;
  final double offsetY;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _opacity = Tween<double>(begin: 0, end: 1).animate(curved);
    _slide = Tween<Offset>(
      begin: Offset(0, widget.offsetY),
      end: Offset.zero,
    ).animate(curved);

    if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      _delayTimer = Timer(widget.delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) => Opacity(
        opacity: _opacity.value,
        child: Transform.translate(offset: _slide.value, child: child),
      ),
      child: widget.child,
    );
  }
}
