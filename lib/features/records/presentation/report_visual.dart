import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../core/models/hecwa_models.dart';
import '../../../core/theme/hecwa_colors.dart';

/// This is a document-review cue, never an assessment of someone's health.
enum ReportReview {
  noFlags('No flags detected'),
  needsReview('Needs review'),
  flagged('Priority review');

  const ReportReview(this.label);

  final String label;

  Color background(HecwaColors colors) => switch (this) {
    noFlags => colors.safeBackground,
    needsReview => colors.cautionBackground,
    flagged => colors.dangerBackground,
  };

  Color foreground(HecwaColors colors) => switch (this) {
    noFlags => colors.safeForeground,
    needsReview => colors.cautionForeground,
    flagged => colors.dangerForeground,
  };

  static ReportReview fromRecord(ScanRecord record) {
    return fromExtracted(record.type, record.extracted, record.safety);
  }

  static ReportReview fromExtracted(
    String type,
    Map<String, dynamic> extracted,
    Map<String, dynamic> safety,
  ) {
    final level = safety['overallLevel']?.toString().trim().toLowerCase();
    final findings = extracted['labTests'];
    final medicineFindings = extracted['medicines'];
    final uncertain = extracted['unclearItems'];
    final issues = safety['issues'];
    if (level == 'danger' ||
        issues is List &&
            issues.whereType<Map>().any(
              (issue) => issue['severity'] == 'danger',
            )) {
      return flagged;
    }
    if (findings is List &&
        findings.whereType<Map>().any(
          (finding) => _status(finding['status']) == 'high-risk',
        )) {
      return flagged;
    }
    if (level != 'safe' ||
        uncertain is List && uncertain.isNotEmpty ||
        issues is List && issues.isNotEmpty) {
      return needsReview;
    }
    if (type == 'lab' || findings is List && findings.isNotEmpty) {
      if (findings is! List ||
          findings.isEmpty ||
          !findings.every(_isExplicitlyNormalLabResult)) {
        return needsReview;
      }
      return noFlags;
    }
    if (type == 'prescription' &&
        medicineFindings is List &&
        medicineFindings.isNotEmpty &&
        medicineFindings.every(
          (medicine) =>
              medicine is Map &&
              _present(medicine['brand']) &&
              _present(medicine['strength']),
        )) {
      return noFlags;
    }
    return needsReview;
  }

  static bool _isExplicitlyNormalLabResult(Object? row) =>
      row is Map &&
      _status(row['status']) == 'normal' &&
      _present(row['testName']) &&
      _present(row['patientValue']) &&
      _present(row['referenceRange']);

  static bool _present(Object? value) {
    final text = value?.toString().trim().toLowerCase();
    return text != null &&
        text.isNotEmpty &&
        !const {
          '-',
          '—',
          'n/a',
          'not available',
          'unknown',
          'unreadable',
        }.contains(text);
  }

  static String _status(Object? value) =>
      value?.toString().trim().toLowerCase().replaceAll(' ', '-') ?? '';
}

/// Expand the tapped surface into the report, following the food card motion.
Route<void> reportDetailRoute({
  required Color color,
  required Rect? source,
  required Widget child,
}) {
  return PageRouteBuilder<void>(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 420),
    reverseTransitionDuration: const Duration(milliseconds: 330),
    pageBuilder: (context, animation, secondaryAnimation) => child,
    transitionsBuilder: (context, animation, secondaryAnimation, page) {
      if (MediaQuery.disableAnimationsOf(context)) return page;
      final size = MediaQuery.sizeOf(context);
      final bounds = Offset.zero & size;
      final origin = source == null || !source.overlaps(bounds)
          ? Rect.fromCenter(
              center: bounds.center,
              width: size.width * .8,
              height: 160,
            )
          : source.intersect(bounds);
      return AnimatedBuilder(
        animation: animation,
        child: page,
        builder: (context, builtPage) {
          final progress = Curves.easeInOutCubicEmphasized.transform(
            animation.value.clamp(0.0, 1.0),
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: Colors.black.withValues(alpha: .20 * progress)),
              Positioned.fromRect(
                rect: Rect.lerp(origin, bounds, progress)!,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(
                    ui.lerpDouble(22, 0, progress)!,
                  ),
                  child: ColoredBox(
                    color: color,
                    child: OverflowBox(
                      minWidth: size.width,
                      maxWidth: size.width,
                      minHeight: size.height,
                      maxHeight: size.height,
                      alignment: Alignment.topCenter,
                      child: Opacity(
                        opacity: const Interval(.22, .85).transform(progress),
                        child: builtPage,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}
