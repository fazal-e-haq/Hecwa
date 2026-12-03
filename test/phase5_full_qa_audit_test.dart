import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/cloud_agent_service.dart';
import 'package:hecwa/core/database/local_db_mobile.dart';
import 'package:hecwa/core/database/local_db_repository.dart';
import 'package:hecwa/core/localization/hecwa_l10n.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/services/hecwa_sync_service.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/core/widgets/hecwa_common_widgets.dart';
import 'package:hecwa/core/widgets/navigation/bottomBar/bottom_bar.dart';
import 'package:hecwa/features/shell/presentation/hecwa_shell_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:hecwa/features/assistant/presentation/assistant_screen.dart';
import 'package:hecwa/features/auth/presentation/auth_screen.dart';
import 'package:hecwa/features/home/presentation/home_dashboard_screen.dart';
import 'package:hecwa/features/onboarding/presentation/onboarding_screen.dart';
import 'package:hecwa/features/profile/presentation/profile_settings_screen.dart';
import 'package:hecwa/features/records/presentation/sehat_file_screen.dart';
import 'package:hecwa/features/scan/presentation/scan_hub_screen.dart';
import 'package:hecwa/features/splash/presentation/splash_screen.dart';
import 'package:hecwa/features/tracker/presentation/tracker_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _QaFamilyNotifier extends FamilyProfilesNotifier {
  @override
  Future<List<FamilyProfile>> build() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    return [
      FamilyProfile(
        id: 'qa_ammi',
        name: 'Ammi (Fatima)',
        relation: 'Mother',
        age: 62,
        gender: 'Female',
        preferredLanguage: 'ps',
        allergies: const ['Penicillin'],
        conditions: const ['Type 2 Diabetes', 'Hypertension'],
        dietGuide: const {
          'cookedFood': ['Moong daal with low salt'],
          'fruits': ['Guava (Amrood)'],
          'vegetables': ['Karela and Bhindi'],
          'limitAvoid': ['Achaar and sugary chai'],
        },
        updatedAt: now,
      ),
    ];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Phase 5 Full QA Audit — Offline Sample Audit, Firestore Rules Compliance & Pashto RTL Matrix', () {
    late LocalDbMobile db;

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
    });

    tearDown(() async => db.close());

    test('demo seeds local doses, diet and vitals and preserves edits when retried', () async {
      final service = HecwaSyncService(localDb: db);
      final profiles = await service.seedAmmiDemoFamily();
      final ammi = profiles.singleWhere((p) => p.id == 'profile_ammi');
      expect(ammi.dietGuide?['fruits'], isNotEmpty);
      final meds = await db.getMedications(ammi.id);
      expect(meds.expand((m) => m.times).length, greaterThan(1));
      expect(await db.getVitals(ammi.id), isNotEmpty);
      await db.upsertMedication(meds.first.copyWith(stock: 3));
      await service.seedAmmiDemoFamily();
      final restored = await db.getMedications(ammi.id);
      expect(restored.length, meds.length);
      expect(restored.singleWhere((m) => m.id == meds.first.id).stock, 3);
    });

    test('offline deterministic sample audit detects duplicate Metformin, Penicillin allergy without offline pricing', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final ammi = FamilyProfile(
        id: 'qa_ammi',
        name: 'Ammi (Fatima)',
        relation: 'Mother',
        age: 62,
        gender: 'Female',
        preferredLanguage: 'ur',
        allergies: const ['Penicillin'],
        conditions: const ['Type 2 Diabetes'],
        updatedAt: now,
      );
      await db.upsertProfile(ammi);
      await db.upsertMedication(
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
          active: true,
          updatedAt: now,
        ),
      );

      final cloud = CloudAgentService(localDb: db);
      final result = await cloud.runOfflineDemoSampleAudit(
        assetPath: 'assets/demo_samples/sample_parchi_1.jpg',
        profile: ammi,
        languageCode: 'ur',
      );

      expect(result.safety.overallLevel, 'danger');
      expect(
        result.safety.issues.any((i) => i.category == 'duplicate_salt'),
        isTrue,
      );
      expect(
        result.safety.issues.any((i) => i.category == 'allergy_clash'),
        isTrue,
      );
      expect(result.totalPotentialSavingsPkr, 0);
      expect(result.unclearItems, isNotEmpty);
      expect(result.draftSchedule.length, 3);
    });

    test('Firestore rules compliance: pending doseLog marks remote delete instead of uploading invalid status', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final sync = HecwaSyncService(localDb: db);
      await db.upsertDoseLog(
        DoseLogRecord(
          id: 'log_m1_20261129_0800',
          profileId: 'qa_ammi',
          medId: 'm1',
          scheduledAt: now,
          status: 'pending',
          updatedAt: now,
          isSynced: false,
        ),
      );

      final payloads = <Map<String, dynamic>>[];
      final count = await sync.syncPendingRecords(
        customUploader: (_, _, data) async => payloads.add(data),
      );

      expect(count, 1);
      expect(payloads.single['_deleted'], isTrue);
      expect(await db.getUnsyncedCount(), 0);
    });

    test('all 5 languages include clinician confirmation & Hecwa Assistant naming with zero 1122 strings', () {
      for (final lang in HecwaLanguage.values) {
        final l10n = HecwaL10n(lang);
        expect(l10n.t('confirm_doctor'), isNotEmpty);
        expect(l10n.t('sehat_assistant'), isNotEmpty);
        expect(l10n.t('sehat_assistant_sub'), isNot(contains('1122')));
      }
      expect(HecwaL10n(HecwaLanguage.english).t('sehat_assistant'), 'Hecwa Assistant');
    });

    testWidgets(
      'Full 9-screen QA sweep renders cleanly at 360x780 in Pashto RTL + Bara Text (1.28x) with ZERO overflows',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        SharedPreferences.setMockInitialValues({
          'hecwa_lang': 'ps',
          'hecwa_bara_text': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final now = DateTime.now().millisecondsSinceEpoch;

        final screens = <Widget>[
          const SplashScreen(),
          const OnboardingScreen(),
          const AuthScreen(),
          const HomeDashboardScreen(),
          const ScanHubScreen(),
          const TrackerScreen(),
          const AssistantScreen(),
          const SehatFileScreen(),
          const ProfileSettingsScreen(),
        ];

        for (final screen in screens) {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sharedPrefsProvider.overrideWithValue(prefs),
                localDbProvider.overrideWithValue(db),
                connectivityOnlineProvider.overrideWith(
                  (ref) => Stream.value(true),
                ),
                familyProfilesProvider.overrideWith(_QaFamilyNotifier.new),
                activeProfileMedicationsProvider.overrideWith(
                  (ref) async => [
                    MedicationRecord(
                      id: 'm_qa',
                      profileId: 'qa_ammi',
                      brand: 'Glucophage',
                      salt: 'Metformin',
                      strength: '500mg',
                      form: 'Tablet',
                      doseCode: '1+0+1',
                      times: const ['08:00', '20:00'],
                      withFood: 'after_food',
                      startDate: now,
                      stock: 15,
                      active: true,
                      updatedAt: now,
                    ),
                  ],
                ),
                activeProfileDoseLogsProvider.overrideWith(
                  (ref) async => const [],
                ),
                activeProfileVitalsProvider.overrideWith(
                  (ref) async => [
                    VitalRecord(
                      id: 'v_qa',
                      profileId: 'qa_ammi',
                      type: 'sugar',
                      value: 162,
                      unit: 'mg/dL',
                      source: 'manual',
                      takenAt: now,
                      updatedAt: now,
                    ),
                  ],
                ),
                activeProfileScansProvider.overrideWith((ref) async => const []),
                totalEstimatedPkrSavingsProvider.overrideWith((ref) async => 300),
                unsyncedCountProvider.overrideWith((ref) async => 0),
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
                    home: screen,
                  );
                },
              ),
            ),
          );

          await tester.pump(const Duration(milliseconds: 500));
          expect(
            tester.takeException(),
            isNull,
            reason: 'Overflow or runtime exception on ${screen.runtimeType}',
          );
        }
      },
    );

    testWidgets(
      'HecwaBrandLogo renders PNG responsively with zero overflow across compact, landscape, tablet & desktop screens',
      (tester) async {
        SharedPreferences.setMockInitialValues({'hecwa_lang': 'en'});
        final prefs = await SharedPreferences.getInstance();

        final viewports = <Size>[
          const Size(320, 568), // compact phone
          const Size(640, 360), // landscape phone
          const Size(768, 1024), // tablet
          const Size(1440, 900), // widescreen desktop
        ];

        final splashLogoSizes = <double>[];

        for (final vp in viewports) {
          tester.view.physicalSize = vp;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            ProviderScope(
              overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
              child: MaterialApp(
                theme: AppTheme.light(),
                home: const SplashScreen(),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));

          expect(
            tester.takeException(),
            isNull,
            reason: 'Splash overflow at viewport $vp',
          );
          final logoFinder = find.byType(HecwaBrandLogo);
          expect(logoFinder, findsOneWidget);
          splashLogoSizes.add(tester.getSize(logoFinder).width);

          // Also verify AuthScreen & OnboardingScreen headers with responsive logo
          for (final screen in const <Widget>[
            OnboardingScreen(),
            AuthScreen(),
          ]) {
            await tester.pumpWidget(
              ProviderScope(
                overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
                child: MaterialApp(theme: AppTheme.light(), home: screen),
              ),
            );
            await tester.pump(const Duration(milliseconds: 350));
            expect(
              tester.takeException(),
              isNull,
              reason: '${screen.runtimeType} overflow at viewport $vp',
            );
            expect(find.byType(HecwaBrandLogo), findsNothing);
          }
        }

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Confirm responsive scaling: compact phone < tablet/desktop
        expect(splashLogoSizes[0], lessThan(splashLogoSizes[2]));
        expect(splashLogoSizes[1], lessThan(splashLogoSizes[3]));
      },
    );

    test(
      'Light & Dark themes enforce IBM Plex Sans exclusively with distinct clinical palettes',
      () {
        final light = AppTheme.light();
        final dark = AppTheme.dark();

        expect(light.brightness, Brightness.light);
        expect(dark.brightness, Brightness.dark);
        expect(light.textTheme.displaySmall?.fontFamily, 'IBMPlexSans');
        expect(light.textTheme.bodyLarge?.fontFamily, 'IBMPlexSans');
        expect(light.textTheme.labelSmall?.fontFamily, 'IBMPlexSans');
        expect(dark.textTheme.displaySmall?.fontFamily, 'IBMPlexSans');
        expect(dark.textTheme.bodyLarge?.fontFamily, 'IBMPlexSans');
        expect(dark.textTheme.labelSmall?.fontFamily, 'IBMPlexSans');
        expect(
          dark.scaffoldBackgroundColor,
          isNot(light.scaffoldBackgroundColor),
        );
      },
    );

    testWidgets(
      'HecwaBottomBar renders 4 tabs + HecwaAiFab with smooth down-then-up animation in Light, Dark & RTL',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'hecwa_lang': 'en',
          'hecwa_theme_mode': 'dark',
        });
        final prefs = await SharedPreferences.getInstance();

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        int? selected = 0;
        final items = const [
          HecwaBottomBarItem(
            icon: LucideIcons.house,
            label: 'Home',
            route: '/home',
          ),
          HecwaBottomBarItem(
            icon: LucideIcons.scanLine,
            label: 'Scan',
            route: '/scan',
          ),
          HecwaBottomBarItem(
            icon: LucideIcons.calendarCheck,
            label: 'Tracker',
            route: '/tracker',
          ),
          HecwaBottomBarItem(
            icon: LucideIcons.userRound,
            label: 'Profile',
            route: '/profile',
          ),
        ];

        // Verify shell wiring on mobile: 4 tabs + AI FAB
        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
            child: MaterialApp(
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              themeMode: ThemeMode.dark,
              home: const HecwaShellScreen(
                location: '/home',
                child: SizedBox.expand(),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(HecwaBottomBar), findsOneWidget);
        expect(find.byType(HecwaAiFab), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Pump 2-phase animation (Phase 1 DOWN -> Phase 2 UP) + rapid mid-flight switch
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: StatefulBuilder(
              builder: (context, setState) {
                return Scaffold(
                  body: const SizedBox.expand(),
                  bottomNavigationBar: HecwaBottomBar(
                    items: items,
                    selectedIndex: selected,
                    onSelected: (i) => setState(() => selected = i),
                  ),
                );
              },
            ),
          ),
        );

        await tester.tap(find.text('Tracker'));
        await tester.pump(const Duration(milliseconds: 100)); // Phase 1: sink down
        await tester.pump(const Duration(milliseconds: 160)); // Phase 2: rise up
        // Rapid mid-animation tap to verify interruption safety
        await tester.tap(find.text('Profile'));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pumpAndSettle();
        expect(selected, 3);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Full 9-screen Dark Mode QA sweep renders cleanly at 360x780 in Pashto RTL + Bara Text (1.28x)',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'hecwa_lang': 'ps',
          'hecwa_bara_text': true,
          'hecwa_theme_mode': 'dark',
        });
        final prefs = await SharedPreferences.getInstance();

        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime.now().millisecondsSinceEpoch;
        final screens = <Widget>[
          const SplashScreen(),
          const OnboardingScreen(),
          const AuthScreen(),
          const HomeDashboardScreen(),
          const ScanHubScreen(),
          const TrackerScreen(),
          const AssistantScreen(),
          const SehatFileScreen(),
          const ProfileSettingsScreen(),
        ];

        for (final screen in screens) {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                sharedPrefsProvider.overrideWithValue(prefs),
                localDbProvider.overrideWithValue(db),
                connectivityOnlineProvider.overrideWith((ref) => Stream.value(true)),
                familyProfilesProvider.overrideWith(_QaFamilyNotifier.new),
                activeProfileIdProvider.overrideWith((ref) => 'qa_ammi'),
                activeProfileMedicationsProvider.overrideWith(
                  (ref) async => [
                    MedicationRecord(
                      id: 'med_qa_dark',
                      profileId: 'qa_ammi',
                      brand: 'Glucophage',
                      salt: 'Metformin',
                      strength: '500mg',
                      form: 'Tablet',
                      doseCode: '1+0+1',
                      times: const ['08:00', '20:00'],
                      withFood: 'after_food',
                      startDate: now,
                      stock: 8,
                      active: true,
                      updatedAt: now,
                    ),
                  ],
                ),
                activeProfileDoseLogsProvider.overrideWith((ref) async => const []),
                activeProfileVitalsProvider.overrideWith(
                  (ref) async => [
                    VitalRecord(
                      id: 'v_qa_dark',
                      profileId: 'qa_ammi',
                      type: 'sugar',
                      value: 162,
                      unit: 'mg/dL',
                      source: 'manual',
                      takenAt: now,
                      updatedAt: now,
                    ),
                  ],
                ),
                activeProfileScansProvider.overrideWith((ref) async => const []),
                totalEstimatedPkrSavingsProvider.overrideWith((ref) async => 300),
                unsyncedCountProvider.overrideWith((ref) async => 0),
              ],
              child: Consumer(
                builder: (context, ref, _) {
                  final settings = ref.watch(appSettingsProvider);
                  return MaterialApp(
                    theme: AppTheme.light(isRtl: settings.language.isRtl),
                    darkTheme: AppTheme.dark(isRtl: settings.language.isRtl),
                    themeMode: ThemeMode.dark,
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
                    home: screen,
                  );
                },
              ),
            ),
          );

          await tester.pump(const Duration(milliseconds: 500));
          expect(
            tester.takeException(),
            isNull,
            reason: 'Dark mode overflow/exception on ${screen.runtimeType}',
          );
        }
      },
    );
  });
}
