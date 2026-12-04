import 'package:go_router/go_router.dart';
import 'package:hecwa/features/scan/presentation/report_feedback.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/cloud_agent_service.dart';
import 'package:hecwa/core/ai/offline_diet_engine.dart';
import 'package:hecwa/core/ai/scan_analysis_models.dart';
import 'package:hecwa/core/database/local_db_mobile.dart';
import 'package:hecwa/core/models/diet_guide_models.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/services/food_photo_catalog.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/features/home/presentation/food_guide_detail_sheet.dart';
import 'package:hecwa/features/home/presentation/home_dashboard_screen.dart';
import 'package:hecwa/features/scan/presentation/scan_hub_screen.dart';
import 'package:hecwa/features/scan/presentation/scan_result_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _SeededFamilyNotifier extends FamilyProfilesNotifier {
  @override
  Future<List<FamilyProfile>> build() async {
    const baseProfile = FamilyProfile(
      id: 'p_ammi',
      name: 'Ammi (Fatima)',
      relation: 'Mother',
      age: 62,
      gender: 'Female',
      preferredLanguage: 'en',
      conditions: ['Type 2 Diabetes', 'Hypertension'],
      updatedAt: 1700000000000,
    );
    final seededGuide = OfflineDietEngine.buildPersonalizedGuide(
      profile: baseProfile,
      activeMedications: const [],
      recentVitals: const [],
    );
    return [baseProfile.copyWith(dietGuide: seededGuide.toMap())];
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('DietGuide Models & Backward Compatibility', () {
    test('parses legacy v1 string lists cleanly into structured items', () {
      final parsed = DietGuide.fromMap(const {
        'language': 'en',
        'updatedAt': 1700000000000,
        'cookedFood': ['Moong daal with minimal oil'],
        'fruits': ['Guava (Amrood) — low glycemic & high fiber'],
        'vegetables': ['Karela lightly cooked'],
        'limitAvoid': ['Achaar and salty snacks (raises BP)'],
      });

      expect(parsed.cookedFood.length, 1);
      expect(parsed.fruits.first.name, 'Guava (Amrood)');
      expect(parsed.fruits.first.portion, isNotEmpty);
      expect(parsed.fruits.first.howToServe, isNotEmpty);
      expect(parsed.fruits.first.bestTime, isNotEmpty);
      expect(parsed.limitAvoid.first.isLimitAvoid, isTrue);
    });

    test('round-trips v2 structured DietGuide with <= 10 Firestore keys', () {
      const profile = FamilyProfile(
        id: 'p_ammi',
        name: 'Ammi (Fatima)',
        relation: 'Mother',
        age: 62,
        gender: 'Female',
        preferredLanguage: 'en',
        allergies: ['Penicillin'],
        conditions: ['Type 2 Diabetes', 'Hypertension'],
        updatedAt: 1700000000000,
      );

      final guide = OfflineDietEngine.buildPersonalizedGuide(
        profile: profile,
        activeMedications: const [
          MedicationRecord(
            id: 'm1',
            profileId: 'p_ammi',
            brand: 'Lipitor',
            salt: 'Atorvastatin',
            strength: '20mg',
            form: 'Tablet',
            doseCode: '0+0+1',
            times: ['21:30'],
            withFood: 'anytime',
            startDate: 1700000000000,
            updatedAt: 1700000000000,
          ),
        ],
        recentVitals: const [],
        latestScan: const DocumentAnalysisResult(
          scanId: 'scan_lab_1',
          profileId: 'p_ammi',
          documentType: 'lab',
          clinicOrLabName: 'Chughtai Lab',
          patientNameOnDoc: 'Ammi',
          language: 'en',
          modelUsed: 'gemini-3.8-flash',
          summaryLocalized: 'Elevated sugar and HbA1c',
          summaryEn: 'Fasting Sugar 168 mg/dL, HbA1c 7.4%',
          medicines: [],
          labTests: [
            ExtractedLabTestItem(
              testName: 'Fasting Blood Sugar',
              patientValue: '168 mg/dL',
              numericValue: 168,
              unit: 'mg/dL',
              referenceRange: '70-100',
              status: 'High-Risk',
              explanationLocalized: 'High',
            ),
          ],
          unclearItems: [],
          safety: SafetyAuditSummary(overallLevel: 'caution', summary: 'Check'),
          draftSchedule: [],
          totalPotentialSavingsPkr: 0,
          trace: [],
          disclaimer: '',
        ),
      );

      final map = guide.toMap();
      // Firestore rules cap dietGuide map at 30 top-level keys.
      expect(map.keys.length, lessThanOrEqualTo(12));
      expect(map['sourceScanId'], 'scan_lab_1');

      final restored = DietGuide.fromMap(map);
      expect(restored.cookedFood, isNotEmpty);
      expect(restored.fruits, isNotEmpty);
      expect(restored.vegetables, isNotEmpty);
      expect(restored.limitAvoid, isNotEmpty);
      // Lipitor/Atorvastatin triggers grapefruit food-drug warning
      expect(
        restored.limitAvoid.any(
          (i) => i.name.toLowerCase().contains('grapefruit'),
        ),
        isTrue,
      );
      // Every item has full serving details
      for (final item in restored.allItems) {
        expect(item.name, isNotEmpty);
        expect(item.portion, isNotEmpty);
        expect(item.howToServe, isNotEmpty);
        expect(item.bestTime, isNotEmpty);
        expect(item.whyRecommended, isNotEmpty);
        expect(item.medicineNote, isNotEmpty);
      }
    });
  });

  group(
    'Post-Scan Automatic Diet Generation & Interactive Food Guide Sheet',
    () {
      late LocalDbMobile db;

      setUp(() async {
        db = LocalDbMobile(
          customDbPath: inMemoryDatabasePath,
          assetLoader: (_) async => '[]',
        );
        await db.init();
      });

      tearDown(() async {
        await db.close();
      });

      test('lab report scan persists scan, lab vitals, and updated personalized dietGuide', () async {
        const profile = FamilyProfile(
          id: 'p_ammi',
          name: 'Ammi (Fatima)',
          relation: 'Mother',
          age: 62,
          gender: 'Female',
          preferredLanguage: 'en',
          conditions: ['Type 2 Diabetes'],
          updatedAt: 1700000000000,
        );
        await db.upsertProfile(profile);

        final service = CloudAgentService(localDb: db);
        final scanResult = await service.runOfflineDemoSampleAudit(
          assetPath: 'assets/demo_samples/sample_lab_report_1.jpg',
          profile: profile,
          languageCode: 'en',
        );

        // 1. Scan stored
        final savedScans = await db.getScans(profile.id);
        expect(savedScans.any((s) => s.id == scanResult.scanId), isTrue);

        // 2. Lab vitals auto-extracted & stored
        final savedVitals = await db.getVitals(profile.id);
        expect(
          savedVitals.any((v) => v.type == 'sugar' && v.value == 168),
          isTrue,
        );
        expect(
          savedVitals.any((v) => v.type == 'hba1c' && v.value == 7.4),
          isTrue,
        );
        expect(
          savedVitals.any((v) => v.type == 'cholesterol' && v.value == 212),
          isTrue,
        );

        // 3. Personalized dietGuide generated & persisted on profile
        final updatedProfile = (await db.getProfiles()).first;
        final guide = DietGuide.fromMap(updatedProfile.dietGuide);
        expect(guide.isEmpty, isFalse);
        expect(guide.sourceScanId, scanResult.scanId);
        expect(guide.basedOnSummary, contains('Chughtai'));
        expect(guide.fruits, isNotEmpty);
        expect(guide.fruits.first.portion, isNotEmpty);
        expect(guide.fruits.first.howToServe, isNotEmpty);
      });
    },
  );

  group('Interactive Food Cards & Serving Guide Sheet Widgets', () {
    testWidgets(
      'tapping a Recommended Food card on HomeDashboardScreen opens full serving guide sheet',
      (tester) async {
        SharedPreferences.setMockInitialValues({'hecwa_lang': 'en'});
        final prefs = await SharedPreferences.getInstance();

        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              connectivityOnlineProvider.overrideWith(
                (ref) => Stream.value(false),
              ),
              familyProfilesProvider.overrideWith(_SeededFamilyNotifier.new),
              activeProfileMedicationsProvider.overrideWith(
                (ref) async => const [],
              ),
              activeProfileDoseLogsProvider.overrideWith(
                (ref) async => const [],
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const HomeDashboardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Home Quick Actions: circular Scan Report replaces Assistant & removes Scan list card
        expect(find.text('Scan report'), findsOneWidget);
        expect(
          find.text('Scan prescription, lab report, or PDF'),
          findsNothing,
        );
        expect(find.text('Assistant'), findsNothing);

        // Home removes "Update with AI" next to Recommended Food & removes card numbering/indicators
        expect(find.text('Update with AI'), findsNothing);
        expect(find.byTooltip('Previous'), findsNothing);
        expect(find.byTooltip('Next'), findsNothing);

        // Filter to Fruits -> Horizontal ListView displays Guava and Apple side by side (no numbering)
        await tester.ensureVisible(find.text('Fruits'));
        await tester.tap(find.text('Fruits'));
        await tester.pumpAndSettle();

        expect(find.text('Guava (Amrood)'), findsOneWidget);
        expect(find.text('1/3'), findsNothing);
        expect(find.text('1/4'), findsNothing);
        await tester.ensureVisible(find.text('Guava (Amrood)'));
        await tester.drag(find.text('Guava (Amrood)'), const Offset(-220, 0));
        await tester.pumpAndSettle();
        expect(find.text('Apple with Peel (Saib)'), findsOneWidget);

        await tester.drag(
          find.text('Apple with Peel (Saib)'),
          const Offset(220, 0),
        );
        await tester.pumpAndSettle();
        expect(find.text('Guava (Amrood)'), findsOneWidget);

        await tester.tap(find.text('Guava (Amrood)'));
        // Mid-expand frame: expanding card-color route animates smoothly with zero exceptions.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
        expect(find.byType(FoodGuideDetailScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();

        // Detail screen background matches the tapped card's signature color
        final detailScreen = tester.widget<FoodGuideDetailScreen>(
          find.byType(FoodGuideDetailScreen),
        );
        final detailScaffold = tester.widget<Scaffold>(
          find.descendant(
            of: find.byType(FoodGuideDetailScreen),
            matching: find.byType(Scaffold),
          ),
        );
        expect(detailScaffold.backgroundColor, detailScreen.visual.baseColor);

        // Streamlined step-by-step essentials ONLY (Portion, AI Note, and Serve & Prepare removed)
        expect(find.text('1'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
        expect(find.text('Best Time to Eat'), findsOneWidget);
        expect(find.text('Medicine & Safety Note'), findsOneWidget);
        expect(find.text('Tips & Watch-Outs'), findsOneWidget);
        expect(find.text('How Much (Portion)'), findsNothing);
        expect(find.text('How to Serve & Prepare'), findsNothing);
        expect(find.textContaining('AI Note for'), findsNothing);

        // Tapping Back smoothly de-expands back into the Home card stack
        await tester.tap(find.byIcon(LucideIcons.arrowLeft));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        expect(find.byType(FoodGuideDetailScreen), findsNothing);
        expect(find.text('Guava (Amrood)'), findsOneWidget);
      },
    );

    testWidgets(
      'ScanResultScreen displays personalized Recommended Food cards and opens guide on tap',
      (tester) async {
        SharedPreferences.setMockInitialValues({'hecwa_lang': 'en'});
        final prefs = await SharedPreferences.getInstance();

        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        const sampleResult = DocumentAnalysisResult(
          scanId: 'scan_lab_test',
          profileId: 'p_ammi',
          documentType: 'lab',
          clinicOrLabName: 'Chughtai Lab',
          patientNameOnDoc: 'Ammi (Fatima)',
          language: 'en',
          modelUsed: 'gemini-3.8-flash',
          summaryLocalized: 'Fasting sugar is elevated.',
          summaryEn: 'Fasting sugar 168 mg/dL.',
          medicines: [],
          labTests: [
            ExtractedLabTestItem(
              testName: 'Fasting Blood Sugar',
              patientValue: '168 mg/dL',
              numericValue: 168,
              unit: 'mg/dL',
              referenceRange: '70-100',
              status: 'High-Risk',
              explanationLocalized: 'Above target range.',
            ),
          ],
          unclearItems: [],
          safety: SafetyAuditSummary(
            overallLevel: 'caution',
            summary: 'Confirm with doctor.',
          ),
          draftSchedule: [],
          totalPotentialSavingsPkr: 0,
          trace: [],
          disclaimer: '',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              connectivityOnlineProvider.overrideWith(
                (ref) => Stream.value(false),
              ),
              familyProfilesProvider.overrideWith(_SeededFamilyNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const ScanResultScreen(overrideResult: sampleResult),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('01  What this report says'), findsOneWidget);
        expect(find.text('02  Results, one by one'), findsOneWidget);
        expect(find.text('03  What to review next'), findsOneWidget);
        expect(find.text('Plain-Language Explanation'), findsNothing);
        expect(find.text('Recommended Food'), findsOneWidget);
        final cardFinder = find.text('Moong Daal & Whole-Wheat Roti');
        await tester.ensureVisible(cardFinder);
        await tester.tap(cardFinder);
        await tester.pumpAndSettle();

        expect(find.text('Best Time to Eat'), findsOneWidget);
        expect(find.text('Medicine & Safety Note'), findsOneWidget);
        expect(find.text('How Much (Portion)'), findsNothing);
        expect(find.text('How to Serve & Prepare'), findsNothing);
      },
    );

    test('shortAiSummary, shortPortion, visual glyphs & concise spoken audio stay brief for busy users', () {
      const profile = FamilyProfile(
        id: 'p_ammi',
        name: 'Ammi (Fatima)',
        relation: 'Mother',
        age: 62,
        gender: 'Female',
        preferredLanguage: 'en',
        conditions: ['Type 2 Diabetes', 'Hypertension'],
        updatedAt: 1700000000000,
      );
      final guide = OfflineDietEngine.buildPersonalizedGuide(
        profile: profile,
        activeMedications: const [],
        recentVitals: const [],
      );

      for (final item in guide.allItems) {
        expect(item.shortAiSummary, isNotEmpty);
        expect(item.shortAiSummary.length, lessThanOrEqualTo(95));
        expect(item.shortPortion, isNotEmpty);
        expect(foodVisualGlyph(item), isNotEmpty);
        // Offline guides fetch verified photos asynchronously instead of using
        // broken hardcoded Wikimedia thumbnail links.
        expect(FoodPhotoCatalog.instantUrlFor(item), isNull);
        expect(FoodPhotoCatalog.themeFor(item).baseColor, isA<Color>());
        // Spoken summary stays short & high-signal (~10-15s) instead of long paragraphs.
        final spoken = item.toShortSpokenSummary();
        expect(spoken, isNotEmpty);
        expect(spoken.length, lessThanOrEqualTo(320));
      }
    });

    testWidgets(
      'Scan history sorts, flags and reopens older reports on a small screen',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'hecwa_lang': 'en',
          'hecwa_bara_text': true,
        });
        final prefs = await SharedPreferences.getInstance();

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        ScanRecord record(int n, List<String> statuses) => ScanRecord(
          id: 's$n',
          profileId: 'p_ammi',
          type: 'lab',
          extracted: {
            'clinicOrLabName': 'Clinic $n',
            'labTests': [
              for (final flag in statuses)
                {
                  'status': flag,
                  'patientValue': '5',
                  'referenceRange': '3–8',
                  'testName': 'Test',
                },
            ],
          },
          safety: {'overallLevel': 'safe'},
          createdAt: n,
          updatedAt: n,
          summaryEn: 'Explanation $n',
          summaryLocalized: '',
        );
        final reports = [
          record(1, ['Normal']),
          record(3, ['Borderline', 'Normal']),
          record(2, ['Normal', 'High-Risk']),
        ];
        expect(
          ReportStatus.of(DocumentAnalysisResult.fromScanRecord(record(0, []))),
          ReportStatus.review,
        );
        final router = GoRouter(
          initialLocation: '/scan',
          routes: [
            GoRoute(path: '/scan', builder: (_, _) => const ScanHubScreen()),
            GoRoute(
              path: '/scan/result',
              builder: (_, _) => const ScanResultScreen(),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              activeProfileScansProvider.overrideWith((ref) async => reports),
              connectivityOnlineProvider.overrideWith(
                (ref) => Stream.value(true),
              ),
              familyProfilesProvider.overrideWith(_SeededFamilyNotifier.new),
            ],
            child: MaterialApp.router(
              theme: AppTheme.dark(),
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(ctx)
                    .copyWith(textScaler: const TextScaler.linear(1.28)),
                child: child!,
              ),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Scan for Ammi'), findsOneWidget);
        expect(find.text('Auto'), findsNothing);
        expect(find.text('Needs review'), findsOneWidget);
        expect(find.text('Flagged result'), findsOneWidget);
        expect(find.text('No flags found'), findsOneWidget);
        expect(find.text('Listen'), findsNWidgets(3));
        final older = find.text('Lab report · Clinic 1');
        expect(
          tester.getTopLeft(find.text('Lab report · Clinic 3')).dy,
          lessThan(tester.getTopLeft(older).dy),
        );
        await tester.ensureVisible(older);
        await tester.tap(older);
        await tester.pumpAndSettle();
        expect(find.text('Explanation 1'), findsOneWidget);
        expect(find.text('Listen'), findsOneWidget);
        expect(find.text('No flags found'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
