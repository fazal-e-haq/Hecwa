import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show DateUtils;
import '../models/hecwa_models.dart';
import 'notification_service.dart';

/// Represents a single concrete dose slot for a given calendar date.
@immutable
class ScheduledDoseSlot {
  const ScheduledDoseSlot({
    required this.medication,
    required this.time,
    required this.periodLabel,
    required this.logId,
    required this.status, // 'taken' | 'skipped' | 'pending'
  });

  final MedicationRecord medication;
  final String time;
  final String periodLabel;
  final String logId;
  final String status;

  bool get isTaken => status == 'taken';
  bool get isSkipped => status == 'skipped';
}

/// Daily adherence progress, consecutive-day streak, and low-stock refill warnings.
@immutable
class AdherenceSummary {
  const AdherenceSummary({
    required this.takenCount,
    required this.totalCount,
    required this.streakDays,
    required this.lowStockMeds,
  });

  final int takenCount;
  final int totalCount;
  final int streakDays;
  final List<MedicationRecord> lowStockMeds;

  double get completionRatio =>
      totalCount == 0 ? 0.0 : (takenCount / totalCount).clamp(0.0, 1.0);

  int get completionPercent => (completionRatio * 100).round();
}

/// Pure, unit-testable daily/weekly medication tracker analytics.
class TrackerAnalytics {
  TrackerAnalytics._();

  static String dateKeyFor(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y$m$d';
  }

  static String doseLogId({
    required String medId,
    required DateTime date,
    required String slotTime,
  }) {
    return 'log_${medId}_${dateKeyFor(date)}_${slotTime.replaceAll(':', '')}';
  }

  static List<ScheduledDoseSlot> buildSlotsForDate({
    required List<MedicationRecord> medications,
    required List<DoseLogRecord> logs,
    required DateTime date,
  }) {
    final logById = {for (final l in logs) l.id: l};
    final selectedDay = DateUtils.dateOnly(date);
    final activeMeds = medications.where((m) {
      if (!m.active) return false;
      final starts = DateUtils.dateOnly(DateTime.fromMillisecondsSinceEpoch(m.startDate));
      final ends = m.endDate == null
          ? null
          : DateUtils.dateOnly(DateTime.fromMillisecondsSinceEpoch(m.endDate!));
      return !selectedDay.isBefore(starts) &&
          (ends == null || !selectedDay.isAfter(ends));
    }).toList();
    final slots = <ScheduledDoseSlot>[];

    for (final med in activeMeds) {
      for (final hhmm in med.times) {
        final id = doseLogId(medId: med.id, date: date, slotTime: hhmm);
        final status = logById[id]?.status ?? 'pending';
        slots.add(
          ScheduledDoseSlot(
            medication: med,
            time: hhmm,
            periodLabel: NotificationScheduleCalculator.periodLabelForTime(hhmm),
            logId: id,
            status: status,
          ),
        );
      }
    }

    slots.sort((a, b) {
      final cmp = a.time.compareTo(b.time);
      if (cmp != 0) return cmp;
      return a.medication.brand.compareTo(b.medication.brand);
    });
    return slots;
  }

  static AdherenceSummary computeSummary({
    required List<MedicationRecord> medications,
    required List<DoseLogRecord> logs,
    required DateTime referenceDate,
  }) {
    final activeMeds = medications.where((m) => m.active).toList();
    final lowStock = activeMeds.where((m) => m.stock > 0 && m.stock <= 7).toList();
    final todaySlots = buildSlotsForDate(
      medications: activeMeds,
      logs: logs,
      date: referenceDate,
    );
    final takenToday = todaySlots.where((s) => s.isTaken).length;

    // Count consecutive days (up to 30 days back) where at least 1 dose was taken
    // and no active dose was left skipped/pending on past days.
    var streak = 0;
    if (activeMeds.isNotEmpty) {
      for (var dayOffset = 0; dayOffset < 30; dayOffset++) {
        final day = referenceDate.subtract(Duration(days: dayOffset));
        final daySlots = buildSlotsForDate(
          medications: activeMeds,
          logs: logs,
          date: day,
        );
        if (daySlots.isEmpty) break;
        final taken = daySlots.where((s) => s.isTaken).length;
        if (dayOffset == 0) {
          // Today counts toward the active streak once at least 1 dose is taken;
          // if today is still early morning (0 taken), keep checking yesterday so streak isn't broken prematurely.
          if (taken > 0) {
            streak++;
          }
          continue;
        }
        if (taken == daySlots.length) {
          streak++;
        } else {
          break;
        }
      }
    }

    return AdherenceSummary(
      takenCount: takenToday,
      totalCount: todaySlots.length,
      streakDays: streak,
      lowStockMeds: lowStock,
    );
  }
}

/// Threshold metadata & delta insight for Sehat File `fl_chart` vital trends.
@immutable
class VitalThresholdSpec {
  const VitalThresholdSpec({
    required this.type,
    required this.label,
    required this.unit,
    required this.dangerThreshold,
    required this.secondaryDangerThreshold,
    required this.referenceNote,
  });

  final String type;
  final String label;
  final String unit;
  final double dangerThreshold;
  final double? secondaryDangerThreshold;
  final String referenceNote;
}

@immutable
class VitalDeltaInsight {
  const VitalDeltaInsight({
    required this.latest,
    this.previous,
    required this.deltaLabel,
    required this.isElevated,
    required this.guidanceNote,
  });

  final VitalRecord latest;
  final VitalRecord? previous;
  final String deltaLabel;
  final bool isElevated;
  final String guidanceNote;
}

class VitalTrendEvaluator {
  VitalTrendEvaluator._();

  static const Map<String, VitalThresholdSpec> specs = {
    'sugar': VitalThresholdSpec(
      type: 'sugar',
      label: 'Blood Sugar',
      unit: 'mg/dL',
      dangerThreshold: 180,
      secondaryDangerThreshold: null,
      referenceNote: 'High alert band >= 180 mg/dL (fasting target < 130)',
    ),
    'bp': VitalThresholdSpec(
      type: 'bp',
      label: 'Blood Pressure',
      unit: 'mmHg',
      dangerThreshold: 140,
      secondaryDangerThreshold: 90,
      referenceNote: 'High alert band >= 140/90 mmHg',
    ),
    'hba1c': VitalThresholdSpec(
      type: 'hba1c',
      label: 'HbA1c',
      unit: '%',
      dangerThreshold: 7.0,
      secondaryDangerThreshold: null,
      referenceNote: 'Elevated band >= 7.0%',
    ),
    'cholesterol': VitalThresholdSpec(
      type: 'cholesterol',
      label: 'Cholesterol',
      unit: 'mg/dL',
      dangerThreshold: 200,
      secondaryDangerThreshold: null,
      referenceNote: 'High alert band >= 200 mg/dL',
    ),
  };

  static VitalThresholdSpec specFor(String type) =>
      specs[type] ?? specs['sugar']!;

  static bool isElevated(VitalRecord v) {
    final spec = specFor(v.type);
    if (v.type == 'sugar') return v.value >= 160;
    if (v.type == 'bp') {
      return v.value >= spec.dangerThreshold ||
          (v.secondaryValue != null &&
              v.secondaryValue! >= (spec.secondaryDangerThreshold ?? 90));
    }
    return v.value >= spec.dangerThreshold;
  }

  /// Evaluates a list of vitals of a single type (any order) and returns
  /// chronological delta + clinical guidance framing.
  static VitalDeltaInsight? evaluate(List<VitalRecord> vitalsOfType) {
    if (vitalsOfType.isEmpty) return null;
    final sorted = List<VitalRecord>.from(vitalsOfType)
      ..sort((a, b) => a.takenAt.compareTo(b.takenAt));
    final latest = sorted.last;
    final prev = sorted.length >= 2 ? sorted[sorted.length - 2] : null;
    final elevated = isElevated(latest);

    if (prev == null) {
      return VitalDeltaInsight(
        latest: latest,
        previous: null,
        deltaLabel: 'Baseline reading recorded',
        isElevated: elevated,
        guidanceNote: elevated
            ? 'Reading is above typical target range. Please confirm with your doctor or pharmacist.'
            : 'Baseline saved. Log more readings to track trends over time.',
      );
    }

    final diff = latest.value - prev.value;
    final sign = diff > 0 ? '+' : '';
    final formattedDiff =
        diff % 1 == 0 ? diff.toInt().toString() : diff.toStringAsFixed(1);
    final deltaLabel = '$sign$formattedDiff ${latest.unit} vs previous';

    final sharpJump = (latest.type == 'sugar' && diff >= 30) ||
        (latest.type == 'bp' && diff >= 15) ||
        (latest.type == 'hba1c' && diff >= 0.8);

    final guidance = (elevated || sharpJump)
        ? 'Noticeable elevation compared to earlier baseline ($deltaLabel). Please confirm with your doctor or pharmacist.'
        : 'Stable trend compared to previous reading ($deltaLabel).';

    return VitalDeltaInsight(
      latest: latest,
      previous: prev,
      deltaLabel: deltaLabel,
      isElevated: elevated || sharpJump,
      guidanceNote: guidance,
    );
  }
}
