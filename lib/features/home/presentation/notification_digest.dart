import '../../../core/models/hecwa_models.dart';
import '../../../core/services/reminder_time.dart';
import '../../../core/services/tracker_and_vital_analytics.dart';
import '../../tracker/presentation/assistant_tracker_flow.dart';
import '../../tracker/presentation/tracker_date_wheel.dart';

enum TodayDoseStatus {
  notLogged('Not logged'),
  upcoming('Upcoming'),
  taken('Taken'),
  skipped('Skipped');

  const TodayDoseStatus(this.label);
  final String label;
}

typedef TodayDose = ({
  ScheduledDoseSlot slot,
  TodayDoseStatus status,
  DateTime due,
});

/// All timestamps use the device calendar, just like the Tracker. No dose
/// is inferred as missed or taken merely from its scheduled time.
class NotificationDigest {
  NotificationDigest({
    required String profileId,
    required List<MedicationRecord> medications,
    required List<DoseLogRecord> logs,
    required DateTime now,
  }) {
    final own = medications.where((m) => m.profileId == profileId).toList();
    final ownLogs = logs.where((l) => l.profileId == profileId).toList();
    final activeToday = own
        .where((m) => m.active && trackerItemScheduledOn(m, now))
        .toList();
    final seen = <String>{};
    for (final slot in TrackerAnalytics.buildSlotsForDate(
      medications: activeToday,
      logs: ownLogs,
      date: now,
    )) {
      final time = parseDoseTime(slot.time);
      if (time == null || !seen.add(slot.logId)) continue;
      final due = DateTime(
        now.year,
        now.month,
        now.day,
        time.hour,
        time.minute,
      );
      final status = slot.isTaken
          ? TodayDoseStatus.taken
          : slot.isSkipped
          ? TodayDoseStatus.skipped
          : due.isAfter(now)
          ? TodayDoseStatus.upcoming
          : TodayDoseStatus.notLogged;
      today.add((slot: slot, status: status, due: due));
    }
    today.sort((a, b) {
      final order = a.status.index.compareTo(b.status.index);
      return order == 0 ? a.due.compareTo(b.due) : order;
    });
    // Zero can mean the user never entered a stock count. Do not turn it
    // into a misleading out-of-stock alert or assume a serum is countable.
    lowStock.addAll(
      activeToday.where(
        (m) => trackerUsesDoseUnitStock(m.form) && m.stock > 0 && m.stock <= 7,
      ),
    );
    lowStock.sort((a, b) => a.stock.compareTo(b.stock));
    final todayIds = today.map((entry) => entry.slot.logId).toSet();
    recent.addAll(
      ownLogs.where(
        (row) =>
            (row.status == 'taken' || row.status == 'skipped') &&
            !todayIds.contains(row.id),
      ),
    );
    recent.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    names.addEntries(own.map((m) => MapEntry(m.id, medicationLabel(m))));
  }

  final today = <TodayDose>[];
  final lowStock = <MedicationRecord>[];
  final recent = <DoseLogRecord>[];
  final names = <String, String>{};

  int count(TodayDoseStatus status) =>
      today.where((entry) => entry.status == status).length;

  static String medicationLabel(MedicationRecord medication) {
    final brand = medication.brand.trim();
    final salt = medication.salt.trim();
    final name = brand.isNotEmpty ? brand : salt;
    return [
      if (name.isEmpty) 'Tracker item' else name,
      if (medication.strength.trim().isNotEmpty) medication.strength.trim(),
    ].join(' ');
  }

  static String? foodTiming(String value) => switch (value) {
    'before_food' => 'Before food',
    'after_food' => 'After food',
    'with_food' => 'With food',
    _ => null,
  };
}
