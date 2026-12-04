import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/services/notification_service.dart';
import 'package:hecwa/core/services/tracker_and_vital_analytics.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/features/home/presentation/notification_digest.dart';
import 'package:hecwa/features/home/presentation/notifications_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 12, 4, 13);

MedicationRecord _med({
  String id = 'item',
  String member = 'member',
  String name = 'Example tablet',
  String form = 'Tablet',
  List<String> times = const ['08:00', '10:00', '14:00', '20:00'],
  int stock = 3,
  bool active = true,
  DateTime? start,
  DateTime? end,
}) => MedicationRecord(
  id: id,
  profileId: member,
  brand: name,
  salt: '',
  strength: '',
  form: form,
  doseCode: '',
  times: times,
  withFood: 'after_food',
  startDate: (start ?? DateTime(2026, 12, 1)).millisecondsSinceEpoch,
  endDate: end?.millisecondsSinceEpoch,
  stock: stock,
  active: active,
  updatedAt: _now.millisecondsSinceEpoch,
);

DoseLogRecord _log(
  String time,
  String status, {
  String member = 'member',
  DateTime? date,
}) => DoseLogRecord(
  id: TrackerAnalytics.doseLogId(
    medId: 'item',
    date: date ?? _now,
    slotTime: time,
  ),
  profileId: member,
  medId: 'item',
  scheduledAt: (date ?? _now).millisecondsSinceEpoch,
  status: status,
  updatedAt: (date ?? _now).millisecondsSinceEpoch,
);

void main() {
  test('today uses the correct member and schedule window; only real stock is highlighted', () {
    final digest = NotificationDigest(
      profileId: 'member',
      medications: [
        _med(),
        _med(id: 'expired', end: DateTime(2026, 12, 3)),
        _med(id: 'future', start: DateTime(2026, 12, 5)),
        _med(id: 'inactive', active: false),
        _med(id: 'other', member: 'other'),
        _med(id: 'unreadable', times: const ['unknown'], stock: 0),
        _med(id: 'serum', form: 'Serum', times: const ['21:00']),
      ],
      logs: [
        _log('08:00', 'taken'),
        _log('14:00', 'skipped'),
        _log('10:00', 'taken', member: 'other'),
        _log('08:00', 'taken', date: DateTime(2026, 12, 3)),
      ],
      now: _now,
    );
    expect(digest.today.map((entry) => entry.status), [
      TodayDoseStatus.notLogged,
      TodayDoseStatus.upcoming,
      TodayDoseStatus.upcoming,
      TodayDoseStatus.taken,
      TodayDoseStatus.skipped,
    ]);
    expect(digest.today.first.slot.time, '10:00');
    expect(digest.recent, hasLength(1));
    expect(digest.lowStock.map((m) => m.id), ['item']);
  });

  test('Android reminder copy distinguishes schedule from snooze, with no invented directions', () {
    const event = DoseNotificationEvent(
      profileId: 'member',
      medId: 'item',
      brand: 'Serum',
      strength: '',
      slotTime: '08:00',
      slotIndex: 0,
      actionId: 'open',
      profileName: 'Ammi',
    );
    expect(event.title, 'Ammi · Serum');
    expect(event.message(), 'Scheduled for 8:00 AM');
    expect(
      event.snoozedTo(DateTime(2026, 12, 4, 8, 15)).message(),
      'Snoozed until 8:15 AM · Originally scheduled for 8:00 AM',
    );
  });

  testWidgets(
    'compact Notifications shows dose states, permission, and stock without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            activeProfileProvider.overrideWithValue(
              const FamilyProfile(
                id: 'member',
                name: 'Ammi',
                relation: 'Mother',
                age: 60,
                gender: 'Female',
                preferredLanguage: 'en',
                updatedAt: 1,
              ),
            ),
            activeProfileMedicationsProvider.overrideWith(
              (_) async => [_med()],
            ),
            activeProfileDoseLogsProvider.overrideWith(
              (_) async => [_log('08:00', 'taken')],
            ),
            reminderPermissionProvider.overrideWith((_) async => false),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: NotificationsScreen(initialClock: _now),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Today’s doses'), findsOneWidget);
      expect(find.text('10:00 AM · Not logged · After food'), findsOneWidget);
      expect(find.text('8:00 AM · Taken'), findsOneWidget);
      await tester.ensureVisible(find.text('Dose alerts are turned off'));
      expect(find.text('Needs attention'), findsOneWidget);
      expect(find.text('Check supply: Example tablet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
