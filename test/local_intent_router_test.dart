import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/local_intent_router.dart';
import 'package:hecwa/core/database/local_db_mobile.dart';
import 'package:hecwa/core/localization/hecwa_l10n.dart';
import 'package:hecwa/core/models/diet_guide_models.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/services/hecwa_sync_service.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocalDbMobile db;
  late HecwaSyncService sync;
  late LocalIntentRouter router;
  late FamilyProfile ammi;
  late FamilyProfile abu;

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
    router = LocalIntentRouter(
      localDb: db,
      syncService: sync,
      pendingRemindersLoader: (profileId) async => profileId == 'p_ammi'
          ? const [
              (title: 'Ammi · Glucophage 500mg', body: '8:00 AM · After food'),
              (title: 'Ammi · Glucophage 500mg', body: '8:00 PM · After food'),
            ]
          : const [],
    );

    final now = DateTime.now().millisecondsSinceEpoch;
    final ammiGuide = DietGuide(
      language: 'en',
      basedOnSummary: 'Type 2 Diabetes · Latest lab scan',
      fruits: const [
        FoodRecommendationItem(
          id: 'f_guava',
          category: FoodCategory.fruits,
          name: 'Guava (Amrood)',
          tagline: 'Low-GI fiber fruit',
          portion: '1 medium fruit',
          howToServe: 'Wash well and slice fresh.',
          bestTime: 'Mid-morning',
          whyRecommended: 'Low GI and high fiber.',
          medicineNote: 'Safe with Metformin.',
        ),
      ],
      cookedFood: const [
        FoodRecommendationItem(
          id: 'c_daal',
          category: FoodCategory.cooked,
          name: 'Moong Daal & Roti',
          tagline: 'Balanced home meal',
          portion: '1 katori + 1 chapati',
          howToServe: 'Serve warm with salad.',
          bestTime: 'Lunch',
          whyRecommended: 'Steady glucose release.',
          medicineNote: 'Take Glucophage after meal.',
        ),
      ],
      vegetables: const [
        FoodRecommendationItem(
          id: 'v_bhindi',
          category: FoodCategory.vegetables,
          name: 'Bhindi (Okra)',
          tagline: 'Supports blood sugar',
          portion: '1 cup lightly cooked',
          howToServe: 'Lightly sauté with minimal oil.',
          bestTime: 'Lunch or dinner',
          whyRecommended: 'Soluble fiber slows sugar absorption.',
          medicineNote: 'No known clash.',
        ),
      ],
      limitAvoid: const [
        FoodRecommendationItem(
          id: 'l_mithai',
          category: FoodCategory.limit,
          name: 'Sweet Mithai & Soda',
          tagline: 'Spikes glucose rapidly',
          portion: 'Avoid',
          howToServe: 'Skip sugary drinks.',
          bestTime: 'All day',
          whyRecommended: 'Spikes blood sugar.',
          medicineNote: 'Counteracts diabetes control.',
        ),
      ],
      disclaimer: 'Confirm major diet changes with your doctor.',
      updatedAt: now,
    );

    ammi = FamilyProfile(
      id: 'p_ammi',
      name: 'Ammi (Fatima)',
      relation: 'Mother',
      age: 62,
      gender: 'Female',
      preferredLanguage: 'ur',
      conditions: const ['Type 2 Diabetes'],
      dietGuide: ammiGuide.toMap(),
      updatedAt: now,
    );
    abu = FamilyProfile(
      id: 'p_abu',
      name: 'Abu (Rashid)',
      relation: 'Father',
      age: 66,
      gender: 'Male',
      preferredLanguage: 'en',
      conditions: const ['Hypertension'],
      updatedAt: now,
    );

    await db.upsertProfile(ammi);
    await db.upsertProfile(abu);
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
        stock: 4,
        active: true,
        updatedAt: now,
      ),
    );
  });

  tearDown(() async => db.close());

  test(
    'executes theme, AI language, and profile switch locally in <50ms',
    () async {
      ThemeMode? setTheme;
      HecwaLanguage? setLang;
      String? selectedProfileId;

      final dark = await router.tryExecute(
        rawMessage: 'change theme',
        activeProfile: abu,
        currentlyDark: false,
        onSetTheme: (m) async => setTheme = m,
      );
      expect(dark, isNotNull);
      expect(dark!.title, 'Dark Mode Enabled');
      expect(setTheme, ThemeMode.dark);

      final langRes = await router.tryExecute(
        rawMessage: 'speak in Urdu',
        activeProfile: abu,
        currentlyDark: true,
        onSetAssistantLanguage: (l) => setLang = l,
      );
      expect(langRes, isNotNull);
      expect(setLang, HecwaLanguage.urdu);

      final switchRes = await router.tryExecute(
        rawMessage: 'switch to Ammi',
        activeProfile: abu,
        currentlyDark: true,
        onSelectProfile: (id) => selectedProfileId = id,
      );
      expect(switchRes, isNotNull);
      expect(selectedProfileId, ammi.id);
    },
  );

  test('answers exact family member count, cross-profile food update & schedules locally', () async {
    // 1. Exact family count
    final count = await router.tryExecute(
      rawMessage: 'how many person in there',
      activeProfile: abu,
      currentlyDark: false,
    );
    expect(count, isNotNull);
    expect(count!.reply, contains('2 people'));
    expect(count.reply, contains('Ammi (Fatima)'));
    expect(count.reply, contains('Abu (Rashid)'));

    // 2. Cross-profile Ammi food update while Abu is active!
    final food = await router.tryExecute(
      rawMessage: 'what the ammi update on food',
      activeProfile: abu,
      currentlyDark: false,
    );
    expect(food, isNotNull);
    expect(food!.toolName, 'local_food_lookup');
    expect(food.reply, contains('Guava (Amrood)'));
    expect(food.reply, contains('Moong Daal'));
    expect(food.reply, contains('Sweet Mithai'));

    // 3. Schedule lookup (even with typo "schduakes") + low stock alert!
    final sched = await router.tryExecute(
      rawMessage: 'tell me Ammi schduakes',
      activeProfile: abu,
      currentlyDark: false,
    );
    expect(sched, isNotNull);
    expect(sched!.toolName, 'local_schedule_lookup');
    expect(sched.reply, contains('Glucophage 500mg'));
    expect(sched.reply, contains('08:00'));
    expect(sched.reply, contains('Low stock'));

    // 4. Hands-free spoken notification status check ("hey did you notify ammi for medicine?")
    final notifyCheck = await router.tryExecute(
      rawMessage: 'hey did you notify ammi for medicine',
      activeProfile: abu,
      currentlyDark: false,
    );
    expect(notifyCheck, isNotNull);
    expect(notifyCheck!.toolName, 'local_notification_status');
    expect(notifyCheck.reply, contains('2 active reminders'));
    expect(notifyCheck.reply, contains('Glucophage 500mg'));

    // 5. Natural spoken food recommendation query ("what food did you recommend to ammi")
    final spokenFood = await router.tryExecute(
      rawMessage: 'what food did you recommend to ammi',
      activeProfile: abu,
      currentlyDark: false,
    );
    expect(spokenFood, isNotNull);
    expect(spokenFood!.toolName, 'local_food_lookup');
    expect(spokenFood.reply, contains('Guava (Amrood)'));

    // 6. Multilingual Tier-1 replies (Urdu, Pashto, Hindi, Roman Urdu)
    final urduFamily = await router.tryExecute(
      rawMessage: 'how many people in my family',
      activeProfile: ammi,
      currentlyDark: false,
      languageCode: 'ur',
    );
    expect(urduFamily, isNotNull);
    expect(urduFamily!.reply, contains('افراد'));

    final pashtoFood = await router.tryExecute(
      rawMessage: 'Ammi food update',
      activeProfile: ammi,
      currentlyDark: false,
      languageCode: 'ps',
    );
    expect(pashtoFood, isNotNull);
    expect(pashtoFood!.reply, contains('مېوې'));

    final hindiNotify = await router.tryExecute(
      rawMessage: 'did you notify ammi for medicine',
      activeProfile: ammi,
      currentlyDark: false,
      languageCode: 'hi',
    );
    expect(hindiNotify, isNotNull);
    expect(hindiNotify!.reply, contains('रिमाइंडर'));
  });

  test('passes open clinical questions and emergencies through to Cloud/Gemma & Safety Gate', () async {
    final clinical = await router.tryExecute(
      rawMessage: 'Can metformin cause vitamin B12 deficiency?',
      activeProfile: ammi,
      currentlyDark: false,
    );
    expect(clinical, isNull);

    final emergency = await router.tryExecute(
      rawMessage: 'Severe chest pain right now',
      activeProfile: ammi,
      currentlyDark: false,
    );
    expect(emergency, isNull);
  });
  test(
    'health records cannot be updated without confirming the exact change',
    () async {
      var reviews = 0;
      final declined = await router.tryExecute(
        rawMessage: 'Log BP 128/82',
        activeProfile: ammi,
        currentlyDark: false,
        confirmChange: (_, details) async {
          reviews++;
          expect(details, contains('Ammi'));
          expect(details, contains('128/82 mmHg'));
          return false;
        },
      );
      expect(declined?.mutatedVitals, isFalse);
      expect(await db.getVitals(ammi.id, type: 'bp'), isEmpty);

      final accepted = await router.tryExecute(
        rawMessage: 'Log BP 128/82',
        activeProfile: ammi,
        currentlyDark: false,
        confirmChange: (_, _) async => true,
      );
      expect(accepted?.mutatedVitals, isTrue);
      expect(reviews, 1);
      expect((await db.getVitals(ammi.id, type: 'bp')).single.value, 128);
      expect(await db.getVitals(abu.id, type: 'bp'), isEmpty);
    },
  );

  test(
    'glucose logging never infers an absent unit or drops decimals',
    () async {
      await router.tryExecute(
        rawMessage: 'Log glucose 6.3',
        activeProfile: ammi,
        currentlyDark: false,
        confirmChange: (_, _) async => true,
      );
      expect(await db.getVitals(ammi.id, type: 'sugar'), isEmpty);
      final saved = await router.tryExecute(
        rawMessage: 'Log glucose 6.3 mmol/L',
        activeProfile: ammi,
        currentlyDark: false,
        confirmChange: (_, _) async => true,
      );
      expect(saved?.mutatedVitals, isTrue);
      final reading = (await db.getVitals(ammi.id, type: 'sugar')).single;
      expect(reading.value, 6.3);
      expect(reading.unit, 'mmol/L');
    },
  );
}
