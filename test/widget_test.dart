import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/database/local_db_mobile.dart';
import 'package:hecwa/core/localization/hecwa_l10n.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/features/auth/presentation/auth_screen.dart';
import 'package:hecwa/features/onboarding/presentation/onboarding_screen.dart';
import 'package:hecwa/features/splash/presentation/splash_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SQLite LocalDbMobile & Seeded Pakistani Clinical Datasets', () {
    late LocalDbMobile db;

    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    setUp(() async {
      db = LocalDbMobile(
        customDbPath: inMemoryDatabasePath,
        assetLoader: (assetPath) => File(assetPath).readAsString(),
      );
      await db.init();
    });

    tearDown(() async {
      await db.close();
    });

    test('seeds 85 Pakistani medicines and 20 curated interaction pairs', () async {
      expect(await db.getMedicineCount(), 85);
      expect(await db.getInteractionCount(), 20);
    });

    test('supports offline profile/medication/vital CRUD, sync queue, and cascade delete', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final ammi = FamilyProfile(
        id: 'p_ammi',
        name: 'Ammi',
        relation: 'Mother',
        age: 62,
        gender: 'Female',
        preferredLanguage: 'ur',
        allergies: const ['Penicillin'],
        conditions: const ['Type 2 Diabetes'],
        updatedAt: now,
        isSynced: false,
      );
      await db.upsertProfile(ammi);

      final med = MedicationRecord(
        id: 'm_1',
        profileId: ammi.id,
        brand: 'Glucophage',
        salt: 'Metformin',
        strength: '500mg',
        form: 'Tablet',
        doseCode: '1+0+1',
        times: const ['08:00', '20:00'],
        withFood: 'after_food',
        startDate: now,
        stock: 20,
        active: true,
        updatedAt: now,
        isSynced: false,
      );
      await db.upsertMedication(med);

      expect(await db.getUnsyncedCount(), 2);

      await db.markRecordSynced('profiles', ammi.id);
      expect(await db.getUnsyncedCount(), 1);

      await db.deleteProfile(ammi.id);
      expect(await db.getProfiles(), isEmpty);
      expect(await db.getMedications(ammi.id), isEmpty);
    });
  });

  group('Firestore Security Rules Schema Alignment & Localization', () {
    test('models serialize ISO-8601 timestamps and strict Firestore types', () {
      final now = DateTime.utc(2026, 11, 28, 18, 0).millisecondsSinceEpoch;
      final med = MedicationRecord(
        id: 'med_1',
        profileId: 'prof_1',
        brand: 'Norvasc',
        salt: 'Amlodipine',
        strength: '5mg',
        form: 'Tablet',
        doseCode: 'OD',
        times: const ['08:00'],
        withFood: 'after_food',
        startDate: now,
        updatedAt: now,
      );
      final fsMap = med.toFirestore();
      expect(fsMap['withFood'], isA<bool>());
      expect(fsMap['startDate'], isA<String>());
      expect(fsMap['updatedAt'], isA<String>());
      expect(fsMap.containsKey('estimatedPkrSavings'), isFalse);

      final restored = MedicationRecord.fromFirestore('med_1', 'prof_1', fsMap);
      expect(restored.brand, 'Norvasc');
      expect(restored.withFood, 'after_food');
    });

    test('supports RTL for Urdu & Pashto and language-specific actions', () {
      expect(HecwaLanguage.urdu.isRtl, isTrue);
      expect(HecwaLanguage.pashto.isRtl, isTrue);
      expect(HecwaLanguage.english.isRtl, isFalse);
      expect(HecwaLanguage.hindi.isRtl, isFalse);
      expect(HecwaLanguage.romanUrdu.isRtl, isFalse);

      for (final lang in HecwaLanguage.values) {
        final l10n = HecwaL10n(lang);
        expect(l10n.t('try_demo'), isNotEmpty);
      }
    });
  });

  group('Phase 1 Animated Screens, RTL & Bara Text Accessibility Widgets', () {
    testWidgets('SplashScreen renders Hecwa branding cleanly', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const SplashScreen(),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Hecwa'), findsOneWidget);
      expect(find.text('Health care with AI'), findsOneWidget);
    });

    testWidgets(
      'OnboardingScreen advances only by button through the responsive care story without overflow on 360px screen',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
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
                  home: const OnboardingScreen(),
                );
              },
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Hecwa'), findsNothing);
        expect(find.text('Read your\nreport.', findRichText: true), findsOneWidget);
        // Finger drag does not scroll pages (button-only circular reveal advancement)
        await tester.drag(find.byType(OnboardingScreen), const Offset(-260, 0));
        await tester.pumpAndSettle();
        expect(find.text('Read your\nreport.', findRichText: true), findsOneWidget);
        await tester.tap(find.text('Next'));
        // Mid-expansion check (~480ms into 840ms circle expand): Slide 2 is already emerging!
        await tester.pump(const Duration(milliseconds: 480));
        expect(find.text('Spot a medicine\noverlap.', findRichText: true), findsOneWidget);
        await tester.pumpAndSettle();
        expect(find.text('Spot a medicine\noverlap.', findRichText: true), findsOneWidget);
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(find.text('Talk live\nwith AI.', findRichText: true), findsOneWidget);
        expect(find.text('Get Started'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Splash-to-Onboarding expands circle after delay, reveals mid-expansion, and dissolves on Get Started & Skip',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        // 1. Verify Splash intro -> delay -> Circle #1 mid-expansion -> Next -> Get Started dissolve
        final container1 = ProviderContainer(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        );
        addTearDown(container1.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container1,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const OnboardingScreen(showSplashIntro: true),
            ),
          ),
        );

        // During Splash hold (~500ms): splash branding visible, Slide 1 not yet shown
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Hecwa'), findsOneWidget);
        expect(find.text('Read your\nreport.'), findsNothing);

        // After splash hold (1120ms) + mid-expansion (~500ms into 840ms circle):
        // Slide 1 emerges DURING circle expansion!
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Read your\nreport.'), findsOneWidget);

        await tester.pumpAndSettle();
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();

        // Tap Get Started -> dissolves out before marking onboarding finished
        await tester.tap(find.text('Get Started'));
        await tester.pump(const Duration(milliseconds: 220));
        expect(container1.read(onboardingFinishedThisLaunchProvider), isFalse);
        await tester.pumpAndSettle();
        expect(container1.read(onboardingFinishedThisLaunchProvider), isTrue);

        final returningContainer = ProviderContainer(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        );
        addTearDown(returningContainer.dispose);
        expect(returningContainer.read(onboardingFinishedThisLaunchProvider), isTrue);

        // 2. Verify Skip also plays the dissolve animation before finishing
        await tester.pumpWidget(const SizedBox.shrink());
        SharedPreferences.setMockInitialValues({});
        final freshPrefs = await SharedPreferences.getInstance();
        final container2 = ProviderContainer(
          overrides: [sharedPrefsProvider.overrideWithValue(freshPrefs)],
        );
        addTearDown(container2.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container2,
            child: MaterialApp(
              theme: AppTheme.dark(),
              home: const OnboardingScreen(
                key: ValueKey('skip_dissolve_test'),
                showSplashIntro: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Skip'));
        await tester.pump(const Duration(milliseconds: 220));
        expect(container2.read(onboardingFinishedThisLaunchProvider), isFalse);
        await tester.pumpAndSettle();
        expect(container2.read(onboardingFinishedThisLaunchProvider), isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Auth welcome offers accounts and demo without a guidance footer', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const AuthScreen(),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Try demo'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Create account'), findsOneWidget);
      expect(find.text('Continue with Google'), findsNothing);
      expect(find.text('Continue as Guest'), findsNothing);
      expect(
        find.text(
          'This information is for guidance only — always consult a qualified doctor or pharmacist.',
        ),
        findsNothing,
      );
    });

    testWidgets('Sign in and Sign up screens omit Google Sign-In, use Family Name on Sign Up, and include Try demo', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      for (final page in [AuthPage.signIn, AuthPage.signUp]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: AuthScreen(page: page),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Continue with Google'), findsNothing);
        expect(find.text('Try demo'), findsOneWidget);
        if (page == AuthPage.signUp) {
          expect(find.text('Family Name'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      }
    });
  });
}
