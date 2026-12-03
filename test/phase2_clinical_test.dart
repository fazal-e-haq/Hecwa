import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/clinical_safety_engine.dart';
import 'package:hecwa/core/ai/scan_analysis_models.dart';
import 'package:hecwa/core/database/local_db_mobile.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/core/widgets/hecwa_common_widgets.dart';
import 'package:hecwa/features/home/presentation/home_dashboard_screen.dart';
import 'package:hecwa/features/scan/presentation/scan_result_screen.dart';
import 'package:hecwa/features/shell/presentation/hecwa_shell_screen.dart';
import 'package:hecwa/features/tracker/presentation/schedule_review_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _TestFamilyProfilesNotifier extends FamilyProfilesNotifier {
  @override
  Future<List<FamilyProfile>> build() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    return [
      FamilyProfile(
        id: 'ammi_test',
        name: 'Ammi (Fatima)',
        relation: 'Mother',
        age: 62,
        gender: 'Female',
        preferredLanguage: 'ur',
        allergies: const ['Penicillin'],
        conditions: const ['Type 2 Diabetes'],
        updatedAt: now,
      ),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Offline Dart ClinicalSafetyEngine (Duplicate Salt, Allergies, Interactions, Dosage)', () {
    late LocalDbMobile db;
    late ClinicalSafetyEngine engine;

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
      engine = ClinicalSafetyEngine(db);
    });

    tearDown(() async => db.close());

    test('flags duplicate Metformin salt (Neodipar vs Glucophage) AND Penicillin allergy (Augmentin)', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final ammi = FamilyProfile(
        id: 'ammi',
        name: 'Ammi',
        relation: 'Mother',
        age: 62,
        gender: 'Female',
        preferredLanguage: 'ur',
        allergies: const ['Penicillin'],
        conditions: const ['Type 2 Diabetes'],
        updatedAt: now,
      );
      final activeMeds = [
        MedicationRecord(
          id: 'm_gluco',
          profileId: ammi.id,
          brand: 'Glucophage',
          salt: 'Metformin',
          strength: '500mg',
          form: 'Tablet',
          doseCode: '1+0+1',
          times: const ['08:00', '20:00'],
          withFood: 'after_food',
          startDate: now,
          updatedAt: now,
        ),
      ];

      final audit = await engine.auditPrescription(
        newMeds: const [
          (brand: 'Neodipar', salt: 'Metformin', strength: '500mg'),
          (brand: 'Augmentin', salt: 'Amoxicillin + Clavulanic Acid', strength: '625mg'),
          (brand: 'Norvasc', salt: 'Amlodipine', strength: '5mg'),
        ],
        profile: ammi,
        activeMedications: activeMeds,
      );

      expect(audit.overallLevel, 'danger');
      expect(audit.issues.any((i) => i.category == 'duplicate_salt'), isTrue);
      expect(audit.issues.any((i) => i.category == 'allergy_clash'), isTrue);
      for (final issue in audit.issues) {
        expect(
          issue.detail.endsWith(ClinicalSafetyEngine.confirmDoctorSuffix),
          isTrue,
        );
      }
    });

    test('flags curated drug-salt interaction (Clopidogrel + Omeprazole) and elderly NSAID caution', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final abbu = FamilyProfile(
        id: 'abbu',
        name: 'Abbu',
        relation: 'Father',
        age: 68,
        gender: 'Male',
        preferredLanguage: 'ps',
        allergies: const [],
        conditions: const ['Heart'],
        updatedAt: now,
      );
      final activeMeds = [
        MedicationRecord(
          id: 'm_plavix',
          profileId: abbu.id,
          brand: 'Plavix',
          salt: 'Clopidogrel',
          strength: '75mg',
          form: 'Tablet',
          doseCode: 'OD',
          times: const ['08:00'],
          withFood: 'anytime',
          startDate: now,
          updatedAt: now,
        ),
      ];

      final audit = await engine.auditPrescription(
        newMeds: const [
          (brand: 'Risek', salt: 'Omeprazole', strength: '20mg'),
          (brand: 'Brufen', salt: 'Ibuprofen', strength: '400mg'),
        ],
        profile: abbu,
        activeMedications: activeMeds,
      );

      expect(audit.overallLevel, 'danger');
      expect(audit.issues.any((i) => i.category == 'drug_interaction'), isTrue);
      expect(audit.issues.any((i) => i.category == 'age_dose_caution'), isTrue);
    });

    test('parses Pakistani dosage shorthand accurately', () {
      expect(ClinicalSafetyEngine.parseDoseCode('1+0+1').times, ['08:00', '20:00']);
      expect(ClinicalSafetyEngine.parseDoseCode('TDS').periodLabels, ['Subah', 'Dopahar', 'Raat']);
      expect(ClinicalSafetyEngine.parseDoseCode('0+0+1').times, ['20:00']);
      expect(ClinicalSafetyEngine.parseDoseCode('OD').times, ['08:00']);
    });
  });

  group('Phase 2 Scan Result & Human-in-the-Loop Schedule Review Widget Tests', () {
    DocumentAnalysisResult sampleResult() {
      return const DocumentAnalysisResult(
        scanId: 'scan_test_01',
        profileId: 'profile_ammi',
        documentType: 'prescription',
        clinicOrLabName: 'Al-Shifa Medical Clinic',
        patientNameOnDoc: 'Fatima Bibi',
        language: 'en',
        modelUsed: 'gemini-3.8-flash',
        summaryLocalized: 'Ammi has 2 medicines with 1 duplicate salt alert and Rs. 300 verified savings.',
        summaryEn: 'Prescription extracted with duplicate Metformin warning.',
        medicines: [
          ExtractedMedicineItem(
            brand: 'Norvasc',
            salt: 'Amlodipine',
            strength: '5mg',
            form: 'Tablet',
            doseCode: 'OD',
            doseExplanationLocalized: 'Once every morning',
            foodTiming: 'anytime',
            durationDays: 30,
            confidence: 0.96,
            purposeLocalized: 'Controls blood pressure.',
            sideEffectsLocalized: 'Mild ankle swelling.',
            dietTipLocalized: 'Reduce salty foods like achaar.',
            prescribedPricePkr: 445,
            maxSavingsPkr: 300,
            sameSaltAlternatives: [
              SameSaltAlternativeItem(
                id: 'pk_med_022',
                brand: 'Amlod',
                salt: 'Amlodipine',
                strength: '5mg',
                form: 'Tablet',
                manufacturer: 'Getz Pharma',
                drapRegNo: 'DRAP-038105',
                officialPricePkr: 145,
                packSize: '30 tabs',
                savingsPkr: 300,
              ),
            ],
            learnMoreLinks: [
              LearnMoreLink(label: 'DRAP Pakistan', url: 'https://www.dra.gov.pk/'),
            ],
          ),
        ],
        labTests: [],
        unclearItems: [
          UnclearHandwritingItem(
            rawText: 'Tab. Neod.. 500',
            possibleMatch: 'Neodipar 500mg',
            confidence: 0.62,
            reason: 'Smudged ink — confirm before scheduling.',
          ),
        ],
        safety: SafetyAuditSummary(
          overallLevel: 'danger',
          summary: '1 safety flag detected. Please confirm with your doctor or pharmacist.',
          issues: [
            SafetyFlagItem(
              category: 'duplicate_salt',
              severity: 'danger',
              title: 'Duplicate Active Salt: Metformin',
              detail: 'Neodipar matches Glucophage 500mg. Please confirm with your doctor or pharmacist.',
              involvedMedicines: ['Neodipar', 'Glucophage'],
            ),
          ],
        ),
        draftSchedule: [
          DraftScheduleEntry(
            brand: 'Norvasc',
            salt: 'Amlodipine',
            strength: '5mg',
            form: 'Tablet',
            doseCode: 'OD',
            times: ['08:00'],
            periodLabels: ['Subah'],
            withFood: 'anytime',
            durationDays: 30,
            estimatedPkrSavings: 300,
          ),
        ],
        totalPotentialSavingsPkr: 300,
        trace: [
          AgentTraceEntry(
            toolName: 'check_prescription_safety',
            title: 'Deterministic Prescription Safety Audit',
            inputSummary: '2 extracted meds',
            outputSummary: '1 safety flag (DANGER)',
            durationMs: 4,
            status: 'warning',
          ),
        ],
        disclaimer:
            'This information is for guidance only — always consult a qualified doctor or pharmacist.',
      );
    }

    testWidgets(
      'ScanResultScreen renders split-screen desktop layout, Agent Trace, unclear verification, safety alert & PKR savings',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: ScanResultScreen(overrideResult: sampleResult()),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 500));
        expect(find.textContaining('Agent Trace'), findsOneWidget);
        expect(find.textContaining('Human Verification Needed'), findsOneWidget);
        expect(find.text('Critical Safety Audit Alert'), findsOneWidget);
        expect(find.text('Duplicate Active Salt: Metformin'), findsOneWidget);
        expect(find.textContaining('Save Rs. 300'), findsOneWidget);
        expect(find.byIcon(LucideIcons.volume2), findsOneWidget);
        expect(find.byTooltip('Listen'), findsOneWidget);
        expect(
          find.text(
            'This information is for guidance only — always consult a qualified doctor or pharmacist.',
          ),
          findsNothing,
        );

        // Verify progressive disclosure on medicine row (tap expands purpose & DRAP link)
        expect(find.text('Controls blood pressure.'), findsNothing);
        await tester.tap(find.text('Norvasc 5mg'));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Controls blood pressure.'), findsOneWidget);

        // Verify collapsed Agent Trace expands cleanly on tap
        await tester.ensureVisible(find.textContaining('Agent Trace'));
        await tester.tap(find.textContaining('Agent Trace'));
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.textContaining('Deterministic Prescription Safety Audit'),
          findsOneWidget,
        );

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Hecwa 2.0 HomeDashboardScreen & Desktop Shell render without overflow in Urdu RTL + Bara Text (360px & 1280px)',
      (tester) async {
        // 1. Mobile 360px + Urdu RTL + Bara Text (1.28x)
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        SharedPreferences.setMockInitialValues({
          'hecwa_lang': 'ur',
          'hecwa_bara_text': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final now = DateTime.now().millisecondsSinceEpoch;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              connectivityOnlineProvider.overrideWith(
                (ref) => Stream.value(true),
              ),
              familyProfilesProvider.overrideWith(
                _TestFamilyProfilesNotifier.new,
              ),
              activeProfileMedicationsProvider.overrideWith(
                (ref) async => [
                  MedicationRecord(
                    id: 'm_gluco',
                    profileId: 'ammi_test',
                    brand: 'Glucophage',
                    salt: 'Metformin',
                    strength: '500mg',
                    form: 'Tablet',
                    doseCode: '1+0+1',
                    times: const ['08:00', '20:00'],
                    withFood: 'after_food',
                    startDate: now,
                    updatedAt: now,
                  ),
                ],
              ),
              activeProfileDoseLogsProvider.overrideWith(
                (ref) async => const [],
              ),
              totalEstimatedPkrSavingsProvider.overrideWith((ref) async => 300),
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
                        textScaler: TextScaler.linear(settings.textScaleFactor),
                      ),
                      child: child!,
                    ),
                  ),
                  home: const HecwaShellScreen(
                    location: '/home',
                    child: HomeDashboardScreen(),
                  ),
                );
              },
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byIcon(LucideIcons.flaskConical), findsOneWidget);
        expect(find.byIcon(LucideIcons.scanLine), findsOneWidget);
        expect(find.text("Today's Doses"), findsOneWidget);
        expect(find.text('Recommended Food'), findsOneWidget);
        expect(find.text('1122'), findsNothing);
        expect(find.textContaining('Cloud Gemini'), findsNothing);
        expect(find.byType(SubtleDisclaimerText), findsNothing);
        expect(find.byType(HecwaBrandLogo), findsNothing);
        expect(find.text('Glucophage 500mg'), findsOneWidget);
        await tester.ensureVisible(find.text('Expand'));
        await tester.tap(find.text('Expand'));
        await tester.pumpAndSettle();
        expect(find.text('Glucophage 500mg'), findsNWidgets(2));
        await tester.tap(find.text('Collapse'));
        await tester.pumpAndSettle();
        expect(find.text('Glucophage 500mg'), findsOneWidget);
        expect(find.textContaining('Known Allergies'), findsNothing);
        expect(tester.takeException(), isNull);

        // 2. Desktop Web 1280x900 sidebar rail (including 42x42 brand logo slot)
        tester.view.physicalSize = const Size(1280, 900);
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('ScheduleReviewScreen renders Human-in-the-Loop confirmation gate cleanly', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: ScheduleReviewScreen(
              overrideDrafts: sampleResult().draftSchedule,
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Confirm & Set Reminders'), findsOneWidget);
      expect(find.text('Norvasc 5mg'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
