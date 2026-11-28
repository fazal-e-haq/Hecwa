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

    test('finds verified same-salt alternatives sorted ascending by PKR price', () async {
      final metformin = await db.findSameSaltAlternatives(
        salt: 'Metformin',
        strength: '500mg',
        form: 'Tablet',
      );
      expect(metformin.length, greaterThanOrEqualTo(3));
      expect(metformin.first.brand, 'Metfor');
      expect(metformin.first.officialPricePkr, 64);
      expect(
        metformin.first.officialPricePkr,
        lessThan(metformin.last.officialPricePkr),
      );

      final amlodipine = await db.findSameSaltAlternatives(
        salt: 'Amlodipine',
        strength: '5mg',
      );
      expect(amlodipine.first.brand, 'Amlod');
      expect(amlodipine.last.brand, 'Norvasc');
      expect(
        amlodipine.last.officialPricePkr - amlodipine.first.officialPricePkr,
        300,
      );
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

    test('supports RTL for Urdu & Pashto and disclaimers in all 5 languages', () {
      expect(HecwaLanguage.urdu.isRtl, isTrue);
      expect(HecwaLanguage.pashto.isRtl, isTrue);
      expect(HecwaLanguage.english.isRtl, isFalse);
      expect(HecwaLanguage.hindi.isRtl, isFalse);
      expect(HecwaLanguage.romanUrdu.isRtl, isFalse);

      for (final lang in HecwaLanguage.values) {
        final l10n = HecwaL10n(lang);
        expect(l10n.t('disclaimer'), isNotEmpty);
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
            home: const SplashScreen(autoNavigate: false),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Hecwa'), findsOneWidget);
      expect(find.text('Health care with AI'), findsOneWidget);
    });

    testWidgets(
      'OnboardingScreen switches live to Urdu RTL and Bara Text without overflow on 360px screen',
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
        expect(find.text('Choose Your Family Language'), findsOneWidget);

        // Tap Urdu language card to switch live to RTL Urdu
        await tester.tap(find.text('اردو'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('اپنے خاندان کی زبان منتخب کریں'), findsOneWidget);

        // Toggle Bara Text switch cleanly
        final switchFinder = find.byType(Switch);
        await tester.ensureVisible(switchFinder);
        await tester.tap(switchFinder);
        await tester.pump(const Duration(milliseconds: 400));

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('AuthScreen displays Zero-Login Try Demo, Google, Guest & Disclaimer', (tester) async {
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
      expect(find.text('Try Instant Demo (Ammi Profile)'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Continue as Guest'), findsOneWidget);
      expect(
        find.text(
          'This information is for guidance only — always consult a qualified doctor or pharmacist.',
        ),
        findsOneWidget,
      );
    });
  });
}
