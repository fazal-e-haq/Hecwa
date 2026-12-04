import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/services/notification_service.dart';
import 'package:hecwa/core/services/tracker_and_vital_analytics.dart';
import 'package:hecwa/features/tracker/presentation/add_dose_sheet.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  MedicationRecord dose({int? endDate}) => MedicationRecord(
    id: 'manual',
    profileId: 'person',
    brand: 'Prescribed drip',
    salt: '',
    strength: '100 mL',
    form: 'IV drip',
    doseCode: '100 mL over 1 hour',
    times: const ['09:00'],
    withFood: 'anytime',
    startDate: DateTime(2026, 12, 5).millisecondsSinceEpoch,
    endDate: endDate,
    stock: 0,
    updatedAt: 0,
  );

  test('one-time dose appears only on its chosen day', () {
    final once = dose(endDate: DateTime(2026, 12, 5).millisecondsSinceEpoch);
    List<ScheduledDoseSlot> slots(int day) =>
        TrackerAnalytics.buildSlotsForDate(
          medications: [once],
          logs: const [],
          date: DateTime(2026, 12, day),
        );
    expect(slots(4), isEmpty);
    expect(slots(5), hasLength(1));
    expect(slots(6), isEmpty);
  });

  test('daily dose repeats from start and respects an end date', () {
    final ongoing = dose();
    final bounded = dose(endDate: DateTime(2026, 12, 7).millisecondsSinceEpoch);
    List<ScheduledDoseSlot> slots(MedicationRecord med, int day) =>
        TrackerAnalytics.buildSlotsForDate(
          medications: [med],
          logs: const [],
          date: DateTime(2026, 12, day),
        );
    expect(slots(ongoing, 4), isEmpty);
    expect(slots(ongoing, 6), hasLength(1));
    expect(slots(ongoing, 8), hasLength(1));
    expect(slots(bounded, 7), hasLength(1));
    expect(slots(bounded, 8), isEmpty);
    expect(
      TrackerAnalytics.computeSummary(
        medications: [ongoing],
        logs: const [],
        referenceDate: DateTime(2026, 12, 6),
      ).lowStockMeds,
      isEmpty,
    );
  });

  test('dated notification payload retains one-shot time', () {
    final date = DateTime(2026, 12, 5, 9);
    const event = DoseNotificationEvent(
      profileId: 'person',
      medId: 'manual',
      brand: 'Prescribed drip',
      strength: '100 mL',
      slotTime: '09:00',
      slotIndex: 0,
      actionId: 'open',
      repeatsDaily: false,
    );
    final payload = {
      ...event.toPayloadMap(),
      'scheduledFor': date.millisecondsSinceEpoch,
    };
    final restored = DoseNotificationEvent.fromPayload(jsonEncode(payload));
    expect(restored?.repeatsDaily, isFalse);
    expect(restored?.scheduledFor, date);
  });

  testWidgets(
    'manual dose form fits a small phone and changes for an IV drip',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      const profile = FamilyProfile(
        id: 'person',
        name: 'Amina',
        relation: 'Self',
        age: 30,
        gender: 'Female',
        preferredLanguage: 'en',
        updatedAt: 0,
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: FilledButton(
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => const AddDoseSheet(profile: profile),
                    ),
                    child: const Text('Open dose form'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open dose form'));
      await tester.pumpAndSettle();
      expect(find.text('Add a dose'), findsOneWidget);
      expect(find.text('Every day'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('IV drip'));
      await tester.pumpAndSettle();
      expect(find.text('Amount or rate as directed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
