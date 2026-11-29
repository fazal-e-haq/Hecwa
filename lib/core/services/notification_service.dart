import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../database/local_db.dart';
import '../models/hecwa_models.dart';

/// Pure deterministic notification ID & schedule time math (100% unit-testable).
class NotificationScheduleCalculator {
  NotificationScheduleCalculator._();

  static const int _maxSlotCount = 6;

  /// Generates a stable positive 30-bit Android notification ID for `(medId, slotIndex)`.
  static int notificationIdFor(String medId, int slotIndex) {
    var hash = 2166136261;
    for (final unit in medId.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7FFFFFFF;
    }
    final combined = ((hash & 0x03FFFFFF) << 3) | (slotIndex & 0x07);
    return combined == 0 ? 100 + slotIndex : combined;
  }

  /// Generates a distinct positive ID for a 15-minute snoozed dose alarm.
  static int snoozeIdFor(String medId, int slotIndex) {
    return 0x20000000 | (notificationIdFor(medId, slotIndex) & 0x1FFFFFFF);
  }

  static List<int> allIdsForMedication(String medId) {
    final ids = <int>[];
    for (var i = 0; i < _maxSlotCount; i++) {
      ids.add(notificationIdFor(medId, i));
      ids.add(snoozeIdFor(medId, i));
    }
    return ids;
  }

  /// Parses `HH:mm` and returns the next local occurrence strictly after [now].
  static DateTime nextOccurrenceForTime(String hhmm, DateTime now) {
    final parts = hhmm.split(':');
    final hour = (int.tryParse(parts.first) ?? 8).clamp(0, 23);
    final minute =
        (parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0).clamp(0, 59);
    var scheduled = DateTime(now.year, now.month, now.day, hour, minute);
    if (!scheduled.isAfter(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  /// Returns a one-shot snooze timestamp (+15 minutes default).
  static DateTime snoozeTime(DateTime now, {int minutes = 15}) {
    return now.add(Duration(minutes: minutes));
  }

  static String periodLabelForTime(String hhmm) {
    final hour = int.tryParse(hhmm.split(':').first) ?? 8;
    if (hour < 12) return 'Subah';
    if (hour < 17) return 'Dopahar';
    return 'Raat';
  }
}

/// Event emitted when the user taps Taken / Snooze / Skip or opens a dose reminder.
@immutable
class DoseNotificationEvent {
  const DoseNotificationEvent({
    required this.profileId,
    required this.medId,
    required this.brand,
    required this.strength,
    required this.slotTime,
    required this.slotIndex,
    required this.actionId,
    this.profileName = '',
  });

  final String profileId;
  final String medId;
  final String brand;
  final String strength;
  final String slotTime;
  final int slotIndex;
  final String actionId; // 'taken' | 'snooze' | 'skip' | 'open'
  final String profileName;

  Map<String, dynamic> toPayloadMap() => {
    'profileId': profileId,
    'medId': medId,
    'brand': brand,
    'strength': strength,
    'slotTime': slotTime,
    'slotIndex': slotIndex,
    'profileName': profileName,
  };

  static DoseNotificationEvent? fromResponse(NotificationResponse response) {
    final raw = response.payload;
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return DoseNotificationEvent(
        profileId: map['profileId'] as String? ?? '',
        medId: map['medId'] as String? ?? '',
        brand: map['brand'] as String? ?? '',
        strength: map['strength'] as String? ?? '',
        slotTime: map['slotTime'] as String? ?? '08:00',
        slotIndex: (map['slotIndex'] as num?)?.toInt() ?? 0,
        profileName: map['profileName'] as String? ?? '',
        actionId: (response.actionId ?? '').isNotEmpty
            ? response.actionId!
            : 'open',
      );
    } catch (_) {
      return null;
    }
  }
}

/// Background isolate handler for Android notification actions (Taken / Snooze / Skip)
/// when the app is terminated or backgrounded. Writes straight to local SQLite
/// with `is_synced = 0` so the sync queue reconciles with Firestore on next launch.
@pragma('vm:entry-point')
Future<void> hecwaBackgroundNotificationHandler(
  NotificationResponse response,
) async {
  if (kIsWeb) return;
  final event = DoseNotificationEvent.fromResponse(response);
  if (event == null || event.medId.isEmpty || event.profileId.isEmpty) return;

  if (event.actionId == 'snooze') {
    await HecwaNotificationService.instance.scheduleSnoozeFromEvent(event);
    return;
  }

  if (event.actionId != 'taken' && event.actionId != 'skip') return;

  try {
    final localDb = createPlatformLocalDb();
    await localDb.init();

    final now = DateTime.now();
    final dateKey =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final status = event.actionId == 'taken' ? 'taken' : 'skipped';
    final log = DoseLogRecord(
      id: 'log_${event.medId}_${dateKey}_${event.slotTime.replaceAll(':', '')}',
      profileId: event.profileId,
      medId: event.medId,
      scheduledAt: now.millisecondsSinceEpoch,
      status: status,
      takenAt: status == 'taken' ? now.millisecondsSinceEpoch : null,
      updatedAt: now.millisecondsSinceEpoch,
      isSynced: false,
    );
    await localDb.upsertDoseLog(log);

    if (status == 'taken') {
      final meds = await localDb.getMedications(event.profileId);
      final med = meds.where((m) => m.id == event.medId).firstOrNull;
      if (med != null && med.stock > 0) {
        await localDb.upsertMedication(
          med.copyWith(
            stock: med.stock - 1,
            updatedAt: now.millisecondsSinceEpoch,
            isSynced: false,
          ),
        );
      }
    }
  } catch (e) {
    debugPrint('Background notification DB log error: $e');
  }
}

/// Platform-safe Android exact medication reminder service (`flutter_local_notifications` v23).
/// Strictly guarded on Web (`kIsWeb`) so Flutter Web remains 100% crash-free.
class HecwaNotificationService {
  HecwaNotificationService._();

  static final HecwaNotificationService instance = HecwaNotificationService._();

  static const String _channelId = 'hecwa_dose_reminders';
  static const String _channelName = 'Medicine Reminders';
  static const String _channelDesc =
      'Daily Subah, Dopahar, and Raat medication alarms with Taken, Snooze, and Skip actions.';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final StreamController<DoseNotificationEvent> _actionController =
      StreamController<DoseNotificationEvent>.broadcast();

  bool _initialized = false;

  bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Stream<DoseNotificationEvent> get actionStream => _actionController.stream;

  Future<void> init() async {
    if (_initialized || !isSupportedPlatform) return;

    try {
      tz_data.initializeTimeZones();
      var tzName = 'Asia/Karachi';
      try {
        final tzInfo = await FlutterTimezone.getLocalTimezone();
        if (tzInfo.identifier.isNotEmpty) {
          tzName = tzInfo.identifier;
        }
      } catch (_) {
        // Fallback to Asia/Karachi on devices where timezone lookup fails.
      }
      try {
        tz.setLocalLocation(tz.getLocation(tzName));
      } catch (_) {
        tz.setLocalLocation(tz.getLocation('Asia/Karachi'));
      }

      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const settings = InitializationSettings(android: androidInit);

      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: _handleForegroundResponse,
        onDidReceiveBackgroundNotificationResponse:
            hecwaBackgroundNotificationHandler,
      );

      final androidImpl = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: _channelDesc,
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
        ),
      );
      _initialized = true;
    } catch (e) {
      debugPrint('NotificationService init skipped: $e');
    }
  }

  /// Requests Android 13+ notification and exact alarm permissions when the user
  /// confirms their first medication schedule (human-in-the-loop timing).
  Future<void> requestPermissionsIfNeeded() async {
    if (!isSupportedPlatform) return;
    await init();
    try {
      final androidImpl = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await androidImpl?.requestNotificationsPermission();
      await androidImpl?.requestExactAlarmsPermission();
    } catch (e) {
      debugPrint('Notification permission prompt skipped: $e');
    }
  }

  void _handleForegroundResponse(NotificationResponse response) {
    final event = DoseNotificationEvent.fromResponse(response);
    if (event == null) return;
    if (event.actionId == 'snooze') {
      unawaited(scheduleSnoozeFromEvent(event));
    }
    _actionController.add(event);
  }

  NotificationDetails _buildDoseDetails({String? bigText}) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.max,
        priority: Priority.high,
        ticker: 'Hecwa Medicine Reminder',
        category: AndroidNotificationCategory.alarm,
        styleInformation: bigText != null
            ? BigTextStyleInformation(bigText)
            : null,
        actions: const <AndroidNotificationAction>[
          AndroidNotificationAction(
            'taken',
            'Taken',
            cancelNotification: true,
            showsUserInterface: false,
          ),
          AndroidNotificationAction(
            'snooze',
            'Snooze 15m',
            cancelNotification: true,
            showsUserInterface: false,
          ),
          AndroidNotificationAction(
            'skip',
            'Skip',
            cancelNotification: true,
            showsUserInterface: false,
          ),
        ],
      ),
    );
  }

  /// Schedules (or cancels if inactive) daily recurring reminders for all time slots
  /// on a confirmed [MedicationRecord].
  Future<void> scheduleMedicationReminders(
    MedicationRecord med, {
    String? profileName,
  }) async {
    if (!isSupportedPlatform) return;
    await init();
    await cancelMedicationReminders(med.id);
    if (!med.active || med.times.isEmpty) return;

    final now = DateTime.now();
    final firstName = (profileName ?? '').split(' ').first;
    final prefix = firstName.isNotEmpty ? '$firstName · ' : '';

    for (var i = 0; i < med.times.length && i < 6; i++) {
      final hhmm = med.times[i];
      final period = NotificationScheduleCalculator.periodLabelForTime(hhmm);
      final nextDate = NotificationScheduleCalculator.nextOccurrenceForTime(
        hhmm,
        now,
      );
      final tzDate = tz.TZDateTime.from(nextDate, tz.local);
      final id = NotificationScheduleCalculator.notificationIdFor(med.id, i);
      final foodLabel = med.withFood.replaceAll('_', ' ');
      final body =
          '$period dose ($hhmm) · ${med.salt} · $foodLabel. Tap Taken, Snooze, or Skip.';

      final payload = jsonEncode(
        DoseNotificationEvent(
          profileId: med.profileId,
          medId: med.id,
          brand: med.brand,
          strength: med.strength,
          slotTime: hhmm,
          slotIndex: i,
          actionId: 'open',
          profileName: profileName ?? '',
        ).toPayloadMap(),
      );

      await _zonedScheduleWithFallback(
        id: id,
        title: '$prefix${med.brand} ${med.strength}',
        body: body,
        scheduledDate: tzDate,
        payload: payload,
        repeatDaily: true,
      );
    }
  }

  Future<void> _zonedScheduleWithFallback({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required String payload,
    required bool repeatDaily,
  }) async {
    final details = _buildDoseDetails(bigText: body);
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        matchDateTimeComponents: repeatDaily ? DateTimeComponents.time : null,
        payload: payload,
      );
    } catch (_) {
      // Fallback cleanly if exact alarm permission is currently restricted on Android 14+.
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: repeatDaily ? DateTimeComponents.time : null,
        payload: payload,
      );
    }
  }

  /// Schedules a one-shot +15 minute snooze notification after tapping Snooze.
  Future<void> scheduleSnoozeFromEvent(DoseNotificationEvent event) async {
    if (!isSupportedPlatform) return;
    await init();
    final target = NotificationScheduleCalculator.snoozeTime(DateTime.now());
    final tzDate = tz.TZDateTime.from(target, tz.local);
    final snoozeId = NotificationScheduleCalculator.snoozeIdFor(
      event.medId,
      event.slotIndex,
    );
    final prefix = event.profileName.isNotEmpty
        ? '${event.profileName.split(' ').first} · '
        : '';

    await _zonedScheduleWithFallback(
      id: snoozeId,
      title: 'Snoozed: $prefix${event.brand} ${event.strength}',
      body:
          'Reminder after 15 minutes (${event.slotTime} dose). Tap Taken or Skip.',
      scheduledDate: tzDate,
      payload: jsonEncode(event.toPayloadMap()),
      repeatDaily: false,
    );
  }

  /// Fires an immediate interactive dose notification on Android so users and
  /// judges can verify Taken / Snooze 15m / Skip actions right away.
  Future<bool> showInstantTestReminder(
    MedicationRecord med, {
    String? profileName,
  }) async {
    if (!isSupportedPlatform) return false;
    await requestPermissionsIfNeeded();
    final hhmm = med.times.isNotEmpty ? med.times.first : '08:00';
    final period = NotificationScheduleCalculator.periodLabelForTime(hhmm);
    final firstName = (profileName ?? '').split(' ').first;
    final prefix = firstName.isNotEmpty ? '$firstName · ' : '';
    final body =
        '$period dose ($hhmm) · ${med.salt} · ${med.withFood.replaceAll('_', ' ')}. Tap Taken, Snooze 15m, or Skip.';

    final payload = jsonEncode(
      DoseNotificationEvent(
        profileId: med.profileId,
        medId: med.id,
        brand: med.brand,
        strength: med.strength,
        slotTime: hhmm,
        slotIndex: 0,
        actionId: 'open',
        profileName: profileName ?? '',
      ).toPayloadMap(),
    );

    await _plugin.show(
      id: NotificationScheduleCalculator.notificationIdFor(med.id, 0),
      title: '$prefix${med.brand} ${med.strength}',
      body: body,
      notificationDetails: _buildDoseDetails(bigText: body),
      payload: payload,
    );
    return true;
  }

  Future<void> cancelMedicationReminders(String medId) async {
    if (!isSupportedPlatform) return;
    await init();
    for (final id in NotificationScheduleCalculator.allIdsForMedication(medId)) {
      await _plugin.cancel(id: id);
    }
  }

  Future<void> syncAllMedicationReminders(
    List<MedicationRecord> meds, {
    Map<String, String> profileNames = const {},
  }) async {
    if (!isSupportedPlatform) return;
    await init();
    for (final med in meds) {
      await scheduleMedicationReminders(
        med,
        profileName: profileNames[med.profileId],
      );
    }
  }

  Future<void> cancelAll() async {
    if (!isSupportedPlatform) return;
    await init();
    await _plugin.cancelAll();
  }
}

final notificationServiceProvider = Provider<HecwaNotificationService>(
  (ref) => HecwaNotificationService.instance,
);
