import 'dart:io';

import 'package:hecwa/core/widgets/chart/hecwa_vital_line_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/cloud_agent_service.dart';
import 'package:hecwa/core/ai/scan_analysis_models.dart';
import 'package:hecwa/core/database/local_db_mobile.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/services/hecwa_sync_service.dart';
import 'package:hecwa/core/services/notification_service.dart';
import 'package:hecwa/core/services/tracker_and_vital_analytics.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/features/records/presentation/sehat_file_screen.dart';
import 'package:hecwa/features/tracker/presentation/schedule_review_screen.dart';
import 'package:hecwa/features/tracker/presentation/tracker_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Phase3TestProfilesNotifier extends FamilyProfilesNotifier {
  @override
  Future<List<FamilyProfile>> build() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    return [
      FamilyProfile(
        id: 'ammi_p3',
        name: 'Ammi (Fatima)',
        relation: 'Mother',
        age: 62,
        gender: 'Female',
        preferredLanguage: 'ur',
        allergies: const ['Penicillin'],
        conditions: const ['Type 2 Diabetes', 'Hypertension'],
        updatedAt: now,
      ),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group(
    'Phase 3 Notification Schedule, Adherence Streak & Vital Delta Math',
    () {
      test('generates deterministic positive notification & snooze IDs and next alarm times', () {
        final id0 = NotificationScheduleCalculator.notificationIdFor(
          'med_gluco',
          0,
        );
        final id1 = NotificationScheduleCalculator.notificationIdFor(
          'med_gluco',
          1,
        );
        final snooze0 = NotificationScheduleCalculator.snoozeIdFor(
          'med_gluco',
          0,
        );

        expect(id0, greaterThan(0));
        expect(id1, greaterThan(0));
        expect(snooze0, greaterThan(0));
        expect(id0, isNot(equals(id1)));
        expect(snooze0, isNot(equals(id0)));

        final morningNow = DateTime(2026, 11, 29, 7, 30);
        expect(
          NotificationScheduleCalculator.nextOccurrenceForTime(
            '08:00',
            morningNow,
          ),
          DateTime(2026, 11, 29, 8, 0),
        );
        expect(
          NotificationScheduleCalculator.nextOccurrenceForTime(
            '07:00',
            morningNow,
          ),
          DateTime(2026, 11, 30, 7, 0),
        );
        expect(
          NotificationScheduleCalculator.snoozeTime(morningNow),
          DateTime(2026, 11, 29, 7, 45),
        );
        expect(
          NotificationScheduleCalculator.periodLabelForTime('08:00'),
          'Subah',
        );
        expect(
          NotificationScheduleCalculator.periodLabelForTime('14:00'),
          'Dopahar',
        );
        expect(
          NotificationScheduleCalculator.periodLabelForTime('21:00'),
          'Raat',
        );
      });

      test('computes daily adherence completion, 3-day streak, and low-stock refill alerts', () {
        final today = DateTime(2026, 11, 29, 10, 0);
        final yesterday = today.subtract(const Duration(days: 1));
        final twoDaysAgo = today.subtract(const Duration(days: 2));
        final nowMs = today.millisecondsSinceEpoch;

        final meds = [
          MedicationRecord(
            id: 'm1',
            profileId: 'p1',
            brand: 'Glucophage',
            salt: 'Metformin',
            strength: '500mg',
            form: 'Tablet',
            doseCode: '1+0+1',
            times: const ['08:00', '20:00'],
            withFood: 'after_food',
            startDate: nowMs,
            stock: 5, // Low stock (<= 7)
            active: true,
            updatedAt: nowMs,
          ),
        ];

        final logs = [
          // Today: 1 of 2 taken
          DoseLogRecord(
            id: TrackerAnalytics.doseLogId(
              medId: 'm1',
              date: today,
              slotTime: '08:00',
            ),
            profileId: 'p1',
            medId: 'm1',
            scheduledAt: nowMs,
            status: 'taken',
            takenAt: nowMs,
            updatedAt: nowMs,
          ),
          // Yesterday: 2 of 2 taken
          DoseLogRecord(
            id: TrackerAnalytics.doseLogId(
              medId: 'm1',
              date: yesterday,
              slotTime: '08:00',
            ),
            profileId: 'p1',
            medId: 'm1',
            scheduledAt: yesterday.millisecondsSinceEpoch,
            status: 'taken',
            updatedAt: nowMs,
          ),
          DoseLogRecord(
            id: TrackerAnalytics.doseLogId(
              medId: 'm1',
              date: yesterday,
              slotTime: '20:00',
            ),
            profileId: 'p1',
            medId: 'm1',
            scheduledAt: yesterday.millisecondsSinceEpoch,
            status: 'taken',
            updatedAt: nowMs,
          ),
          // 2 days ago: 2 of 2 taken
          DoseLogRecord(
            id: TrackerAnalytics.doseLogId(
              medId: 'm1',
              date: twoDaysAgo,
              slotTime: '08:00',
            ),
            profileId: 'p1',
            medId: 'm1',
            scheduledAt: twoDaysAgo.millisecondsSinceEpoch,
            status: 'taken',
            updatedAt: nowMs,
          ),
          DoseLogRecord(
            id: TrackerAnalytics.doseLogId(
              medId: 'm1',
              date: twoDaysAgo,
              slotTime: '20:00',
            ),
            profileId: 'p1',
            medId: 'm1',
            scheduledAt: twoDaysAgo.millisecondsSinceEpoch,
            status: 'taken',
            updatedAt: nowMs,
          ),
        ];

        final summary = TrackerAnalytics.computeSummary(
          medications: meds,
          logs: logs,
          referenceDate: today,
        );

        expect(summary.takenCount, 1);
        expect(summary.totalCount, 2);
        expect(summary.completionPercent, 50);
        expect(summary.streakDays, 3);
        expect(summary.lowStockMeds.length, 1);
        expect(summary.lowStockMeds.first.brand, 'Glucophage');
      });

      test('evaluates blood sugar jump delta, BP elevation, and single-point baseline', () {
        final now = DateTime.now().millisecondsSinceEpoch;
        final sugarJump = VitalTrendEvaluator.evaluate([
          VitalRecord(
            id: 'v1',
            profileId: 'p1',
            type: 'sugar',
            value: 142,
            unit: 'mg/dL',
            source: 'lab',
            takenAt: now - 86400000,
            updatedAt: now,
          ),
          VitalRecord(
            id: 'v2',
            profileId: 'p1',
            type: 'sugar',
            value: 195,
            unit: 'mg/dL',
            source: 'photo',
            takenAt: now,
            updatedAt: now,
          ),
        ]);

        expect(sugarJump, isNotNull);
        expect(sugarJump!.deltaLabel, '+53 mg/dL vs previous');
        expect(sugarJump.isElevated, isTrue);
        expect(
          sugarJump.guidanceNote,
          endsWith('Please confirm with your doctor or pharmacist.'),
        );

        final singleHba1c = VitalTrendEvaluator.evaluate([
          VitalRecord(
            id: 'v3',
            profileId: 'p1',
            type: 'hba1c',
            value: 6.4,
            unit: '%',
            source: 'lab',
            takenAt: now,
            updatedAt: now,
          ),
        ]);
        expect(singleHba1c!.deltaLabel, 'Baseline reading recorded');
        expect(singleHba1c.isElevated, isFalse);
      });
    },
  );

  group(
    'Phase 3 Offline SQLite Sync Queue, Stock Auto-Decrement & Scan Delete',
    () {
      late LocalDbMobile db;
      late HecwaSyncService sync;

      setUpAll(() {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
      });

      setUp(() async {
        db = LocalDbMobile(
          customDbPath: inMemoryDatabasePath,
          assetLoader: (p) => File(p).readAsString(),
        );
        await db.init();
        sync = HecwaSyncService(localDb: db);
      });

      tearDown(() async => db.close());

      test('queues all 5 tables offline, decrements/restores stock on Taken, and drains queue on reconnect', () async {
        final now = DateTime.now().millisecondsSinceEpoch;

        final profile = FamilyProfile(
          id: 'p_offline',
          name: 'Ammi',
          relation: 'Mother',
          age: 62,
          gender: 'Female',
          preferredLanguage: 'ur',
          updatedAt: now,
          isSynced: false,
        );
        await db.upsertProfile(profile);

        final med = MedicationRecord(
          id: 'm_offline',
          profileId: profile.id,
          brand: 'Norvasc',
          salt: 'Amlodipine',
          strength: '5mg',
          form: 'Tablet',
          doseCode: 'OD',
          times: const ['08:00'],
          withFood: 'anytime',
          startDate: now,
          stock: 10,
          active: true,
          updatedAt: now,
          isSynced: false,
        );
        await db.upsertMedication(med);

        // Mark Taken offline -> creates unsynced dose_log AND decrements stock 10 -> 9
        final today = DateTime(2026, 11, 29, 8, 5);
        await sync.logDoseAction(
          medication: med,
          date: today,
          slotTime: '08:00',
          nextStatus: 'taken',
          previousStatus: 'pending',
        );
        var updatedMed = (await db.getMedications(profile.id)).first;
        expect(updatedMed.stock, 9);

        // Un-toggle Taken -> Pending restores stock 9 -> 10
        await sync.logDoseAction(
          medication: updatedMed,
          date: today,
          slotTime: '08:00',
          nextStatus: 'pending',
          previousStatus: 'taken',
        );
        updatedMed = (await db.getMedications(profile.id)).first;
        expect(updatedMed.stock, 10);

        // Add offline vital & scan
        await db.upsertVital(
          VitalRecord(
            id: 'v_offline',
            profileId: profile.id,
            type: 'sugar',
            value: 165,
            unit: 'mg/dL',
            source: 'manual',
            takenAt: now,
            updatedAt: now,
            isSynced: false,
          ),
        );
        await db.upsertScan(
          ScanRecord(
            id: 's_offline',
            profileId: profile.id,
            type: 'prescription',
            imageUrl: '',
            extracted: const {'clinicOrLabName': 'Al-Shifa Clinic'},
            summaryLocalized: 'Metformin & Norvasc',
            summaryEn: 'Metformin & Norvasc',
            safety: const {'overallLevel': 'safe'},
            trace: const [],
            createdAt: now,
            updatedAt: now,
            isSynced: false,
          ),
        );

        expect(await db.getUnsyncedCount(), 5);

        // Simulate reconnect: drain offline queue in dependency order
        final uploadedPaths = <String>[];
        final synced = await sync.syncPendingRecords(
          customUploader: (path, docId, _) async {
            uploadedPaths.add('$path/$docId');
          },
        );

        expect(synced, 5);
        expect(await db.getUnsyncedCount(), 0);
        expect(uploadedPaths[0], contains('/profiles/p_offline'));
        expect(uploadedPaths[1], contains('/medications/m_offline'));
        expect(uploadedPaths[2], contains('/doseLogs/'));
        expect(uploadedPaths[3], contains('/vitals/v_offline'));
        expect(uploadedPaths[4], contains('/scans/s_offline'));

        // Verify scan delete removes locally cleanly
        await sync.deleteScan(profileId: profile.id, scanId: 's_offline');
        expect(await db.getScans(profile.id), isEmpty);
      });
    },
  );

  group(
    'Phase 3 Widget Tests (Tracker, Schedule Review & Sehat File fl_chart)',
    () {
      testWidgets(
        'TrackerScreen renders adherence ring, streak, 7-day strip & low stock without overflow in 360px Urdu RTL + Bara Text',
        (tester) async {
          tester.view.physicalSize = const Size(360, 780);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() => tester.view.resetPhysicalSize());

          SharedPreferences.setMockInitialValues({
            'hecwa_lang': 'ur',
            'hecwa_bara_text': true,
          });
          final prefs = await SharedPreferences.getInstance();
          final today = DateTime.now();
          final now = today.millisecondsSinceEpoch;

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sharedPrefsProvider.overrideWithValue(prefs),
                familyProfilesProvider.overrideWith(
                  _Phase3TestProfilesNotifier.new,
                ),
                activeProfileMedicationsProvider.overrideWith(
                  (ref) async => [
                    MedicationRecord(
                      id: 'med_panadol',
                      profileId: 'ammi_p3',
                      brand: 'Panadol',
                      salt: 'Paracetamol',
                      strength: '500mg',
                      form: 'Tablet',
                      doseCode: '1+0+1',
                      times: const ['08:00', '20:00'],
                      withFood: 'after_food',
                      startDate: now,
                      stock: 5,
                      active: true,
                      updatedAt: now,
                    ),
                  ],
                ),
                activeProfileDoseLogsProvider.overrideWith(
                  (ref) async => [
                    DoseLogRecord(
                      id: TrackerAnalytics.doseLogId(
                        medId: 'med_panadol',
                        date: today,
                        slotTime: '08:00',
                      ),
                      profileId: 'ammi_p3',
                      medId: 'med_panadol',
                      scheduledAt: now,
                      status: 'taken',
                      takenAt: now,
                      updatedAt: now,
                    ),
                  ],
                ),
              ],
              child: Consumer(
                builder: (context, ref, _) {
                  final settings = ref.watch(appSettingsProvider);
                  return MaterialApp(
                    theme: AppTheme.light(isRtl: settings.language.isRtl),
                    builder: (ctx, child) => Directionality(
                      textDirection: settings.language.textDirection,
                      child: MediaQuery(
                        data: MediaQuery.of(ctx).copyWith(
                          textScaler: TextScaler.linear(
                            settings.textScaleFactor,
                          ),
                        ),
                        child: child!,
                      ),
                    ),
                    home: const TrackerScreen(),
                  );
                },
              ),
            ),
          );

          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text('50%'), findsOneWidget);
          expect(find.text('1 of 2 doses today'), findsOneWidget);
          expect(find.textContaining('1-day streak'), findsOneWidget);
          expect(find.textContaining('1 refill soon'), findsOneWidget);

          await tester.scrollUntilVisible(
            find.textContaining('Refill soon'),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.textContaining('Refill soon'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'ScheduleReviewScreen allows customizing Days & Stock steppers before Confirm',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          final prefs = await SharedPreferences.getInstance();

          await tester.pumpWidget(
            ProviderScope(
              overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
              child: MaterialApp(
                theme: AppTheme.light(),
                home: const ScheduleReviewScreen(
                  overrideDrafts: [
                    DraftScheduleEntry(
                      brand: 'Norvasc',
                      salt: 'Amlodipine',
                      strength: '5mg',
                      form: 'Tablet',
                      doseCode: 'OD',
                      times: ['08:00'],
                      periodLabels: ['Subah'],
                      withFood: 'anytime',
                      durationDays: 14,
                      estimatedPkrSavings: 300,
                    ),
                  ],
                ),
              ),
            ),
          );

          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Days'), findsOneWidget);
          expect(find.text('Stock'), findsOneWidget);
          expect(find.text('14'), findsNWidgets(2)); // 14 days & 14 stock

          // Tap the first '+' icon to bump Days from 14 -> 15
          await tester.tap(find.byIcon(LucideIcons.plus).first);
          await tester.pump();
          expect(find.text('15'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'SehatFileScreen renders fl_chart trends (Sugar, dual-line BP, sparse 1-point HbA1c) & keyword scan search + delete confirmation',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          final prefs = await SharedPreferences.getInstance();
          final now = DateTime.now().millisecondsSinceEpoch;
          final dayMs = const Duration(days: 1).inMilliseconds;

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sharedPrefsProvider.overrideWithValue(prefs),
                familyProfilesProvider.overrideWith(
                  _Phase3TestProfilesNotifier.new,
                ),
                activeProfileVitalsProvider.overrideWith(
                  (ref) async => [
                    VitalRecord(
                      id: 'vs1',
                      profileId: 'ammi_p3',
                      type: 'sugar',
                      value: 140,
                      unit: 'mg/dL',
                      source: 'lab',
                      takenAt: now - (dayMs * 5),
                      updatedAt: now,
                    ),
                    VitalRecord(
                      id: 'vs2',
                      profileId: 'ammi_p3',
                      type: 'sugar',
                      value: 176,
                      unit: 'mg/dL',
                      source: 'photo',
                      takenAt: now,
                      updatedAt: now,
                    ),
                    VitalRecord(
                      id: 'vb1',
                      profileId: 'ammi_p3',
                      type: 'bp',
                      value: 138,
                      secondaryValue: 86,
                      unit: 'mmHg',
                      source: 'manual',
                      takenAt: now - (dayMs * 3),
                      updatedAt: now,
                    ),
                    VitalRecord(
                      id: 'vb2',
                      profileId: 'ammi_p3',
                      type: 'bp',
                      value: 146,
                      secondaryValue: 92,
                      unit: 'mmHg',
                      source: 'photo',
                      takenAt: now,
                      updatedAt: now,
                    ),
                    VitalRecord(
                      id: 'vh1',
                      profileId: 'ammi_p3',
                      type: 'hba1c',
                      value: 7.4,
                      unit: '%',
                      source: 'lab',
                      takenAt: now,
                      updatedAt: now,
                    ),
                  ],
                ),
                activeProfileScansProvider.overrideWith(
                  (ref) async => [
                    ScanRecord(
                      id: 'scan_1',
                      profileId: 'ammi_p3',
                      type: 'prescription',
                      imageUrl: '',
                      extracted: const {'clinicOrLabName': 'Al-Shifa Clinic'},
                      summaryLocalized: 'Norvasc 5mg and Augmentin 625mg.',
                      summaryEn: 'Norvasc and Augmentin',
                      safety: const {'overallLevel': 'danger'},
                      trace: const [],
                      createdAt: now,
                      updatedAt: now,
                    ),
                    ScanRecord(
                      id: 'scan_2',
                      profileId: 'ammi_p3',
                      type: 'lab',
                      imageUrl: '',
                      extracted: const {'clinicOrLabName': 'Chughtai Lab'},
                      summaryLocalized: 'Fasting sugar 168 mg/dL, CBC normal.',
                      summaryEn: 'Fasting sugar and CBC',
                      safety: const {'overallLevel': 'safe'},
                      trace: const [],
                      createdAt: now - dayMs,
                      updatedAt: now,
                    ),
                    ScanRecord(
                      id: 'private-other',
                      profileId: 'different-member',
                      type: 'lab',
                      imageUrl: '',
                      extracted: const {},
                      summaryLocalized: 'Another member report',
                      summaryEn: '',
                      safety: const {},
                      trace: const [],
                      createdAt: now,
                      updatedAt: now,
                    ),
                    ScanRecord(
                      id: 'demo-only',
                      profileId: 'ammi_p3',
                      type: 'lab',
                      imageUrl: 'assets/demo_samples/sample_lab_report_1.jpg',
                      extracted: const {},
                      summaryLocalized: 'Demo report',
                      summaryEn: '',
                      safety: const {},
                      trace: const [],
                      createdAt: now,
                      updatedAt: now,
                    ),
                  ],
                ),
              ],
              child: MaterialApp(
                theme: AppTheme.light(),
                home: const SehatFileScreen(),
              ),
            ),
          );

          await tester.pump(const Duration(milliseconds: 400));
          // 1. The report page opens on user scans; vitals remain a secondary view.
          expect(find.text('Saved scans'), findsOneWidget);
          expect(find.text('Another member report'), findsNothing);
          expect(find.text('Demo report'), findsNothing);
          expect(find.text('Scans (2)'), findsOneWidget);
          expect(find.text('Camera'), findsOneWidget);
          expect(find.text('Upload'), findsOneWidget);
          expect(find.text('Priority review'), findsOneWidget);
          expect(find.text('Needs review'), findsOneWidget);
          await tester.tap(find.text('Vitals (5)'));
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byType(HecwaVitalLineChart), findsOneWidget);
          expect(find.text('+36 mg/dL vs previous'), findsOneWidget);

          // 2. Dual-line BP chart
          await tester.tap(find.text('BP'));
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byType(HecwaVitalLineChart), findsOneWidget);
          expect(find.text('146/92'), findsNWidgets(2));

          // 3. Sparse 1-point HbA1c chart (must not divide-by-zero!)
          await tester.tap(find.text('HbA1c'));
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.byType(HecwaVitalLineChart), findsOneWidget);
          expect(find.text('Baseline reading recorded'), findsOneWidget);

          // 4. Switch to Scans tab -> filter by "Chughtai" -> verify 1 match -> open delete confirmation
          await tester.tap(find.text('Scans (2)'));
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.textContaining('Al-Shifa Clinic'), findsOneWidget);
          expect(find.textContaining('Chughtai Lab'), findsOneWidget);

          await tester.enterText(find.byType(TextField), 'Chughtai');
          await tester.pump();
          expect(find.textContaining('Al-Shifa Clinic'), findsNothing);
          expect(find.textContaining('Chughtai Lab'), findsOneWidget);

          final report = find.byKey(const ValueKey('saved-report-scan_2'));
          await tester.ensureVisible(report);
          await tester.tap(report);
          await tester.pumpAndSettle();
          expect(find.text('Report Details'), findsOneWidget);
          expect(find.text('Plain-Language Explanation'), findsOneWidget);
          expect(find.text('Audio: English'), findsOneWidget);
          expect(find.textContaining('No saved Urdu summary'), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();

          final deleteScan = find.byTooltip('Delete Scan');
          await tester.ensureVisible(deleteScan);
          await tester.tap(deleteScan);
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Delete Saved Scan?'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    },
  );
}
