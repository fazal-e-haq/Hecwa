import 'dart:async';
import 'dart:convert';

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../database/local_db.dart';
import '../models/hecwa_models.dart';
import 'reminder_time.dart';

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
    final minute = (parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0).clamp(
      0,
      59,
    );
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
    this.withFood = '',
    this.snoozedUntil,
    this.isPreview = false,
    this.repeatsDaily = true,
    this.scheduledFor,
  });

  final String profileId;
  final String medId;
  final String brand;
  final String strength;
  final String slotTime;
  final int slotIndex;
  final String actionId; // 'taken' | 'snooze' | 'skip' | 'open'
  final String profileName;
  final String withFood;
  final DateTime? snoozedUntil;
  final bool isPreview;
  final bool repeatsDaily;
  final DateTime? scheduledFor;

  String get title {
    final medicine = [brand.trim(), strength.trim()].where((s) => s.isNotEmpty).join(' ');
    return [if (profileName.trim().isNotEmpty) profileName.trim(), medicine.isEmpty ? 'Medicine reminder' : medicine].join(' · ');
  }

  String message({bool legacySnooze = false}) {
    final time = formatDoseTime(slotTime);
    final snooze = snoozedUntil;
    final food = switch (withFood) {
      'before_food' => 'Before food',
      'after_food' => 'After food',
      'with_food' => 'With food',
      _ => '',
    };
    if (snooze != null) {
      return 'Snoozed · ${reminderClock(snooze.hour, snooze.minute)}';
    }
    if (legacySnooze) {
      return 'Snoozed · $time';
    }
    return [
      if (isPreview) 'Test',
      time,
      food.isNotEmpty ? food : 'Take now',
    ].join(' · ');
  }

  DoseNotificationEvent snoozedTo(DateTime time) => DoseNotificationEvent(
    profileId: profileId, medId: medId, profileName: profileName, brand: brand,
    strength: strength, slotTime: slotTime, slotIndex: slotIndex, actionId: 'open',
    withFood: withFood, isPreview: isPreview, snoozedUntil: time,
    repeatsDaily: false, scheduledFor: time,
  );

  Map<String, dynamic> toPayloadMap() => {
    'profileId': profileId,
    'medId': medId,
    'brand': brand,
    'strength': strength,
    'slotTime': slotTime,
    'slotIndex': slotIndex,
    'profileName': profileName,
    'withFood': withFood,
    if (isPreview) 'preview': true,
    'repeatsDaily': repeatsDaily,
    if (scheduledFor != null) 'scheduledFor': scheduledFor!.millisecondsSinceEpoch,
    if (snoozedUntil != null) 'snoozedUntil': snoozedUntil!.millisecondsSinceEpoch,
  };

  static DoseNotificationEvent? fromResponse(NotificationResponse response) =>
      fromPayload(response.payload, actionId: response.actionId ?? '');

  static DoseNotificationEvent? fromPayload(String? raw, {String actionId = 'open', String legacyBody = ''}) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      if (map['profileId'] is! String ||
          map['medId'] is! String ||
          parseDoseTime(map['slotTime'] as String? ?? '') == null) {
        return null;
      }
      final legacyFood = RegExp(r' · (before food|after food|with food)\. Tap ').firstMatch(legacyBody)?.group(1);
      return DoseNotificationEvent(
        profileId: map['profileId'] as String? ?? '',
        medId: map['medId'] as String? ?? '',
        brand: map['brand'] as String? ?? '',
        strength: map['strength'] as String? ?? '',
        slotTime: map['slotTime'] as String? ?? '08:00',
        slotIndex: (map['slotIndex'] as num?)?.toInt() ?? 0,
        profileName: map['profileName'] as String? ?? '',
        withFood: map['withFood'] as String? ?? legacyFood?.replaceAll(' ', '_') ?? '',
        isPreview: map['preview'] == true,
        repeatsDaily: map['repeatsDaily'] != false,
        scheduledFor: map['scheduledFor'] is int
            ? DateTime.fromMillisecondsSinceEpoch(map['scheduledFor'] as int)
            : null,
        snoozedUntil: map['snoozedUntil'] is int ? DateTime.fromMillisecondsSinceEpoch(map['snoozedUntil'] as int) : null,
        actionId: actionId.isEmpty ? 'open' : actionId,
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

  if (event.isPreview || (event.actionId != 'taken' && event.actionId != 'skip')) return;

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

  // Medication and snooze IDs occupy the low 30 bits.
  static const _previewId = 0x60000002;
  static const _accent = Color(0xFF0D9488);

  static const String _channelId = 'hecwa_dose_reminders';
  static const String _channelName = 'Medicine Reminders';
  static const String _channelDesc =
      'Reminders for your scheduled doses.';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final StreamController<DoseNotificationEvent> _actionController =
      StreamController<DoseNotificationEvent>.broadcast();

  bool _initialized = false;

  bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Stream<DoseNotificationEvent> get actionStream => _actionController.stream;

  Future<void>? _initializing;

  Future<void> init() {
    if (_initialized || !isSupportedPlatform) return Future.value();
    return _initializing ??= _initialize().whenComplete(() { _initializing = null; });
  }

  Future<void> _initialize() async {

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

      const androidInit = AndroidInitializationSettings('ic_stat_hecwa');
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
      await _refreshLegacyDoseAlerts();
      _initialized = true;
    } catch (e) {
      debugPrint('NotificationService init skipped: $e');
    }
  }

  // Replace the copy on existing daily alarms under their original IDs. Older
  // one-shot snoozes have no stored trigger time, so preserve their delivery.
  Future<void> _refreshLegacyDoseAlerts() async {
    try {
      final now = DateTime.now();
      for (final request in await _plugin.pendingNotificationRequests()) {
        final event = DoseNotificationEvent.fromPayload(request.payload, legacyBody: request.body ?? '');
        if (event == null || !event.repeatsDaily || request.id != NotificationScheduleCalculator.notificationIdFor(event.medId, event.slotIndex)) continue;
        if (request.title == event.title && request.body == event.message()) continue;
        var next = NotificationScheduleCalculator.nextOccurrenceForTime(event.slotTime, now);
        if (event.scheduledFor != null && event.scheduledFor!.isAfter(next)) {
          next = event.scheduledFor!;
        }
        await _zonedScheduleWithFallback(id: request.id, title: event.title, body: event.message(),
          scheduledDate: tz.TZDateTime.from(next, tz.local), payload: jsonEncode(event.toPayloadMap()), repeatDaily: true);
      }
    } catch (e) {
      debugPrint('Could not refresh an existing reminder: $e');
    }
  }

  Future<bool?> notificationsEnabled() async {
    if (!isSupportedPlatform) return null;
    await init();
    if (!_initialized) return null;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final enabled = await android?.areNotificationsEnabled();
    if (enabled != true) return enabled;
    final channels = await android?.getNotificationChannels();
    final doses = channels?.where((c) => c.id == _channelId).firstOrNull;
    return doses?.importance != Importance.none;
  }

  Future<bool> openNotificationSettings() async {
    if (!isSupportedPlatform) return false;
    return await const MethodChannel('hecwa/notification_settings').invokeMethod<bool>('open') ?? false;
  }

  Future<List<({String title, String body})>> pendingReminders(String profileId) async {
    if (!isSupportedPlatform) return [];
    await init();
    final now = DateTime.now();
    final reminders = <({DateTime due, String title, String body})>[];
    for (final request in await _plugin.pendingNotificationRequests()) {
      final event = DoseNotificationEvent.fromPayload(request.payload, legacyBody: request.body ?? '');
      if (event == null || event.profileId != profileId || event.isPreview) continue;
      final isSnooze = request.id == NotificationScheduleCalculator.snoozeIdFor(event.medId, event.slotIndex);
      var due = event.snoozedUntil ?? (isSnooze ? now : NotificationScheduleCalculator.nextOccurrenceForTime(event.slotTime, now));
      if (event.scheduledFor != null &&
          (!event.repeatsDaily || event.scheduledFor!.isAfter(due))) {
        due = event.scheduledFor!;
      }
      reminders.add((due: due, title: event.title, body: event.message(legacySnooze: isSnooze)));
    }
    reminders.sort((a, b) {
      final byTime = a.due.compareTo(b.due);
      return byTime != 0 ? byTime : a.title.compareTo(b.title);
    });
    return [for (final reminder in reminders) (title: reminder.title, body: reminder.body)];
  }

  /// Requests notification and exact alarm permissions when a schedule is confirmed.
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
    if (!event.isPreview) _actionController.add(event);
  }

  NotificationDetails _buildDoseDetails({String? bigText}) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        icon: 'ic_stat_hecwa',
        importance: Importance.max,
        priority: Priority.high,
        color: _accent,
        ticker: 'Dose reminder',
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

  /// Schedules indefinite daily reminders or dated one-shot reminders for a
  /// bounded course. Bounded entries are limited to 30 days per sync.
  Future<void> scheduleMedicationReminders(
    MedicationRecord med, {
    String? profileName,
  }) async {
    if (!isSupportedPlatform) return;
    await init();
    await cancelMedicationReminders(med.id);
    if (!med.active || med.times.isEmpty) return;

    final now = DateTime.now();
    final start = DateTime.fromMillisecondsSinceEpoch(med.startDate);
    final startDay = DateTime(start.year, start.month, start.day);
    final end = med.endDate == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(med.endDate!);
    final endDay = end == null ? null : DateTime(end.year, end.month, end.day);
    for (var i = 0; i < med.times.length && i < 6; i++) {
      final hhmm = med.times[i];
      final time = parseDoseTime(hhmm);
      if (time == null) continue;
      if (endDay == null) {
        var next = NotificationScheduleCalculator.nextOccurrenceForTime(hhmm, now);
        final first = DateTime(startDay.year, startDay.month, startDay.day, time.hour, time.minute);
        if (first.isAfter(next)) next = first;
        final event = _doseEvent(med, profileName, i, scheduledFor: first);
        await _zonedScheduleWithFallback(
          id: NotificationScheduleCalculator.notificationIdFor(med.id, i),
          title: event.title,
          body: event.message(),
          scheduledDate: tz.TZDateTime.from(next, tz.local),
          payload: jsonEncode(event.toPayloadMap()),
          repeatDaily: true,
        );
      } else {
        var day = startDay;
        final today = DateTime(now.year, now.month, now.day);
        if (day.isBefore(today)) day = today;
        for (var count = 0; count < 30 && !day.isAfter(endDay); count++) {
          final occurrence = DateTime(day.year, day.month, day.day, time.hour, time.minute);
          if (occurrence.isAfter(now)) {
            final event = _doseEvent(med, profileName, i,
                repeatsDaily: false, scheduledFor: occurrence);
            await _zonedScheduleWithFallback(
              id: NotificationScheduleCalculator.notificationIdFor(
                  '${med.id}_${day.year}${day.month}${day.day}', i),
              title: event.title,
              body: event.message(),
              scheduledDate: tz.TZDateTime.from(occurrence, tz.local),
              payload: jsonEncode(event.toPayloadMap()),
              repeatDaily: false,
            );
          }
          day = DateTime(day.year, day.month, day.day + 1);
        }
      }
    }
  }

  DoseNotificationEvent _doseEvent(MedicationRecord med, String? profileName, int slot,
      {bool preview = false, bool repeatsDaily = true, DateTime? scheduledFor}) =>
      DoseNotificationEvent(
        profileId: med.profileId, medId: med.id, profileName: profileName ?? '',
        brand: med.brand.trim().isEmpty ? med.salt : med.brand, strength: med.strength,
        slotTime: med.times[slot], slotIndex: slot, actionId: 'open', withFood: med.withFood,
        isPreview: preview, repeatsDaily: repeatsDaily, scheduledFor: scheduledFor,
      );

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
    final snoozed = event.snoozedTo(target);
    await _zonedScheduleWithFallback(
      id: event.isPreview ? _previewId : snoozeId,
      title: snoozed.title,
      body: snoozed.message(),
      scheduledDate: tzDate,
      payload: jsonEncode(snoozed.toPayloadMap()),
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
    final slot = med.times.indexWhere((time) => parseDoseTime(time) != null);
    if (slot < 0) return false;
    await init();
    if (!_initialized) return false;
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (await android?.requestNotificationsPermission() == false || await notificationsEnabled() == false) return false;
    final event = _doseEvent(med, profileName, slot, preview: true);
    final body = event.message();
    await _plugin.show(
      id: _previewId,
      title: event.title,
      body: body,
      notificationDetails: _buildDoseDetails(bigText: body),
      payload: jsonEncode(event.toPayloadMap()),
    );
    return true;
  }

  Future<void> cancelMedicationReminders(String medId) async {
    if (!isSupportedPlatform) return;
    await init();
    for (final id in NotificationScheduleCalculator.allIdsForMedication(
      medId,
    )) {
      await _plugin.cancel(id: id);
    }
    // Bounded courses use a separate ID per calendar day.
    for (final request in await _plugin.pendingNotificationRequests()) {
      final event = DoseNotificationEvent.fromPayload(request.payload);
      if (event?.medId == medId) await _plugin.cancel(id: request.id);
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
