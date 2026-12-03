import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';
import '../text/app_text.dart';

/// A single plotted point on [HecwaVitalLineChart].
@immutable
class VitalChartPoint {
  const VitalChartPoint({
    required this.xLabel,
    required this.primaryY,
    this.secondaryY,
  });

  final String xLabel;
  final double primaryY;
  final double? secondaryY;
}

/// Lightweight, zero-dependency interactive clinical vital trend chart
/// (`lib/core/widgets/chart/hecwa_vital_line_chart.dart`) replacing `fl_chart`.
///
/// Features:
/// - Smooth cubic curve (for 3+ points) or clean segment/dot (for 1–2 points)
/// - Dual-line Blood Pressure support (solid Systolic + dashed Diastolic)
/// - Clinical dashed danger alert line with pill badge
/// - Soft gradient area fill beneath primary trend line
/// - Interactive tap/drag tooltip using bundled `IBMPlexSans`
/// - Wrapped in [RepaintBoundary] for 60–120 fps smoothness
class HecwaVitalLineChart extends StatefulWidget {
  const HecwaVitalLineChart({
    super.key,
    required this.points,
    required this.minY,
    required this.maxY,
    required this.dangerThreshold,
    required this.unit,
    this.decimalY = false,
    this.height = 176,
  });

  final List<VitalChartPoint> points;
  final double minY;
  final double maxY;
  final double dangerThreshold;
  final String unit;
  final bool decimalY;
  final double height;

  @override
  State<HecwaVitalLineChart> createState() => _HecwaVitalLineChartState();
}

class _HecwaVitalLineChartState extends State<HecwaVitalLineChart> {
  int? _selectedIndex;

  static const double _leftAxisWidth = 40;
  static const double _rightPad = 12;

  String _formatY(double val) =>
      widget.decimalY ? val.toStringAsFixed(1) : val.round().toString();

  void _updateSelection(Offset localPosition, Size size) {
    final count = widget.points.length;
    if (count == 0) return;
    final plotWidth = math.max(1.0, size.width - _leftAxisWidth - _rightPad);
    final dx = (localPosition.dx - _leftAxisWidth).clamp(0.0, plotWidth);
    final idx = count == 1
        ? 0
        : ((dx / plotWidth) * (count - 1)).round().clamp(0, count - 1);
    if (_selectedIndex != idx) {
      setState(() => _selectedIndex = idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.hecwaColors;
    final safeSelected =
        (_selectedIndex != null && _selectedIndex! < widget.points.length)
        ? _selectedIndex
        : null;

    return SizedBox(
      height: widget.height,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, widget.height);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _updateSelection(d.localPosition, size),
            onHorizontalDragUpdate: (d) =>
                _updateSelection(d.localPosition, size),
            onLongPressMoveUpdate: (d) =>
                _updateSelection(d.localPosition, size),
            onTapUp: (_) {},
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                RepaintBoundary(
                  child: CustomPaint(
                    size: size,
                    painter: _VitalLineChartPainter(
                      points: widget.points,
                      minY: widget.minY,
                      maxY: widget.maxY,
                      dangerThreshold: widget.dangerThreshold,
                      decimalY: widget.decimalY,
                      primaryColor: colors.primary,
                      secondaryColor: tokens.primaryGradientEnd.withValues(
                        alpha: 0.72,
                      ),
                      dangerColor: tokens.dangerForeground,
                      gridColor: tokens.dividerSubtle,
                      labelColor: tokens.textMuted,
                      selectedIndex: safeSelected,
                    ),
                  ),
                ),
                if (safeSelected != null)
                  _buildTooltip(
                    context,
                    point: widget.points[safeSelected],
                    index: safeSelected,
                    totalWidth: size.width,
                    tokens: tokens,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildTooltip(
    BuildContext context, {
    required VitalChartPoint point,
    required int index,
    required double totalWidth,
    required HecwaColors tokens,
  }) {
    final count = widget.points.length;
    final plotWidth = math.max(1.0, totalWidth - _leftAxisWidth - _rightPad);
    final x = count == 1
        ? _leftAxisWidth + plotWidth / 2
        : _leftAxisWidth + (index / (count - 1)) * plotWidth;
    final reading = point.secondaryY != null
        ? '${_formatY(point.primaryY)}/${_formatY(point.secondaryY!)} ${widget.unit}'
        : '${_formatY(point.primaryY)} ${widget.unit}';

    const tooltipWidth = 112.0;
    final left = (x - tooltipWidth / 2)
        .clamp(
          _leftAxisWidth,
          math.max(_leftAxisWidth, totalWidth - tooltipWidth),
        )
        .toDouble();

    return Positioned(
      left: left,
      top: 0,
      child: IgnorePointer(
        child: Container(
          constraints: const BoxConstraints(minWidth: 84, maxWidth: 140),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: tokens.textPrimary,
            borderRadius: BorderRadius.circular(10),
          ),
          child: AppText(
            reading,
            variant: AppTextVariant.labelSmall,
            color: tokens.canvas,
            fontWeight: FontWeight.w700,
            fontSize: 11,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

class _VitalLineChartPainter extends CustomPainter {
  _VitalLineChartPainter({
    required this.points,
    required this.minY,
    required this.maxY,
    required this.dangerThreshold,
    required this.decimalY,
    required this.primaryColor,
    required this.secondaryColor,
    required this.dangerColor,
    required this.gridColor,
    required this.labelColor,
    required this.selectedIndex,
  });

  final List<VitalChartPoint> points;
  final double minY;
  final double maxY;
  final double dangerThreshold;
  final bool decimalY;
  final Color primaryColor;
  final Color secondaryColor;
  final Color dangerColor;
  final Color gridColor;
  final Color labelColor;
  final int? selectedIndex;

  static const double _leftPad = 40;
  static const double _rightPad = 12;
  static const double _topPad = 14;
  static const double _bottomPad = 24;

  String _fmt(double v) =>
      decimalY ? v.toStringAsFixed(1) : v.round().toString();

  @override
  void paint(Canvas canvas, Size size) {
    final plotLeft = _leftPad;
    final plotRight = math.max(plotLeft + 1, size.width - _rightPad);
    final plotTop = _topPad;
    final plotBottom = math.max(plotTop + 1, size.height - _bottomPad);
    final plotW = plotRight - plotLeft;
    final plotH = plotBottom - plotTop;
    final spanY = math.max(0.001, maxY - minY);

    double yFor(double val) =>
        plotBottom - ((val - minY) / spanY).clamp(0.0, 1.0) * plotH;

    double xFor(int idx) {
      if (points.length <= 1) return plotLeft + plotW / 2;
      return plotLeft + (idx / (points.length - 1)) * plotW;
    }

    // 1. Horizontal grid lines & Y-axis labels (4 ticks)
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    const gridSteps = 3;
    for (var i = 0; i <= gridSteps; i++) {
      final frac = i / gridSteps;
      final val = minY + spanY * frac;
      final y = plotBottom - plotH * frac;
      canvas.drawLine(Offset(plotLeft, y), Offset(plotRight, y), gridPaint);
      _drawText(
        canvas,
        _fmt(val),
        Offset(0, y - 6),
        maxWidth: _leftPad - 6,
        color: labelColor,
        align: TextAlign.right,
      );
    }

    // 2. Clinical dashed danger alert line + badge
    if (dangerThreshold >= minY && dangerThreshold <= maxY) {
      final dy = yFor(dangerThreshold);
      final dangerPaint = Paint()
        ..color = dangerColor.withValues(alpha: 0.58)
        ..strokeWidth = 1.4;
      _drawDashedLine(
        canvas,
        Offset(plotLeft, dy),
        Offset(plotRight, dy),
        dangerPaint,
        dash: 6,
        gap: 4,
      );
      _drawText(
        canvas,
        'Alert ${_fmt(dangerThreshold)}',
        Offset(plotRight - 72, math.max(0, dy - 14)),
        maxWidth: 72,
        color: dangerColor,
        fontWeight: FontWeight.w700,
        align: TextAlign.right,
      );
    }

    if (points.isEmpty) return;

    // 3. Secondary BP Diastolic dashed line (if present)
    final secondaryOffsets = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final sec = points[i].secondaryY;
      if (sec != null) {
        secondaryOffsets.add(Offset(xFor(i), yFor(sec)));
      }
    }
    if (secondaryOffsets.length >= 2) {
      final secPaint = Paint()
        ..color = secondaryColor
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < secondaryOffsets.length - 1; i++) {
        _drawDashedLine(
          canvas,
          secondaryOffsets[i],
          secondaryOffsets[i + 1],
          secPaint,
          dash: 5,
          gap: 4,
        );
      }
    }
    for (final pt in secondaryOffsets) {
      canvas.drawCircle(pt, 3.2, Paint()..color = secondaryColor);
    }

    // 4. Primary trend line + smooth gradient fill
    final primaryOffsets = <Offset>[
      for (var i = 0; i < points.length; i++)
        Offset(xFor(i), yFor(points[i].primaryY)),
    ];

    if (primaryOffsets.length >= 2) {
      final linePath = _buildSmoothPath(primaryOffsets);
      final fillPath = Path.from(linePath)
        ..lineTo(primaryOffsets.last.dx, plotBottom)
        ..lineTo(primaryOffsets.first.dx, plotBottom)
        ..close();

      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            primaryColor.withValues(alpha: 0.16),
            primaryColor.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTRB(plotLeft, plotTop, plotRight, plotBottom));
      canvas.drawPath(fillPath, fillPaint);

      final linePaint = Paint()
        ..color = primaryColor
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(linePath, linePaint);
    }

    // 5. Data point dots & selected indicator
    for (var i = 0; i < points.length; i++) {
      final pt = primaryOffsets[i];
      final isDanger = points[i].primaryY >= dangerThreshold;
      final isSelected = selectedIndex == i;
      final ringColor = isDanger ? dangerColor : primaryColor;

      if (isSelected) {
        canvas.drawLine(
          Offset(pt.dx, plotTop),
          Offset(pt.dx, plotBottom),
          Paint()
            ..color = ringColor.withValues(alpha: 0.25)
            ..strokeWidth = 1.2,
        );
      }
      canvas.drawCircle(
        pt,
        isSelected ? 6.0 : 4.5,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        pt,
        isSelected ? 6.0 : 4.5,
        Paint()
          ..color = ringColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }

    // 6. X-axis date labels (evenly sampled so they never collide)
    final maxLabels = (plotW / 54).floor().clamp(2, 6);
    final step = points.length <= maxLabels
        ? 1
        : (points.length / maxLabels).ceil();
    for (var i = 0; i < points.length; i += step) {
      final x = xFor(i);
      _drawText(
        canvas,
        points[i].xLabel,
        Offset((x - 24).clamp(plotLeft - 8, plotRight - 44), plotBottom + 6),
        maxWidth: 48,
        color: labelColor,
        align: TextAlign.center,
      );
    }
  }

  Path _buildSmoothPath(List<Offset> pts) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    if (pts.length == 2) {
      path.lineTo(pts[1].dx, pts[1].dy);
      return path;
    }
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i];
      final p1 = pts[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      path.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }
    return path;
  }

  void _drawDashedLine(
    Canvas canvas,
    Offset start,
    Offset end,
    Paint paint, {
    required double dash,
    required double gap,
  }) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist <= 0) return;
    final ux = dx / dist;
    final uy = dy / dist;
    double traveled = 0;
    while (traveled < dist) {
      final segEnd = math.min(traveled + dash, dist);
      canvas.drawLine(
        Offset(start.dx + ux * traveled, start.dy + uy * traveled),
        Offset(start.dx + ux * segEnd, start.dy + uy * segEnd),
        paint,
      );
      traveled += dash + gap;
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset, {
    required double maxWidth,
    required Color color,
    FontWeight fontWeight = FontWeight.w500,
    TextAlign align = TextAlign.left,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: AppTheme.fontFamily,
          fontSize: 10,
          fontWeight: fontWeight,
          color: color,
        ),
      ),
      textAlign: align,
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(minWidth: maxWidth, maxWidth: maxWidth);
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _VitalLineChartPainter old) =>
      old.points != points ||
      old.minY != minY ||
      old.maxY != maxY ||
      old.dangerThreshold != dangerThreshold ||
      old.selectedIndex != selectedIndex ||
      old.primaryColor != primaryColor;
}
