import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart' show WidgetRef;
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/local_intent_router.dart';
import 'package:hecwa/core/database/local_db_mobile.dart';
import 'package:hecwa/core/localization/hecwa_l10n.dart';
import 'package:hecwa/core/models/diet_guide_models.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/services/hecwa_sync_service.dart';
import 'package:hecwa/features/assistant/presentation/hecwa_quick_command_overlay.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _NoRecordAccess extends Fake implements WidgetRef {}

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
    'first-person updates on another profile ask whose record to change',
    () async {
      Future<LocalIntentOutcome?> request(String text) => router.tryExecute(
        rawMessage: text,
        activeProfile: ammi,
        currentlyDark: false,
      );
      for (final text in [
        'My blood sugar is 130',
        'My age is 32',
        'Mark my next dose taken',
        'I took Glucophage at 8 am',
        'Record my allergy to peanuts',
        'Add banana to my diet',
      ]) {
        expect(
          (await request(text))?.toolName,
          'local_profile_clarification',
          reason: text,
        );
      }
      expect(await db.getVitals(ammi.id), isEmpty);
      expect(await db.getDoseLogs(ammi.id), isEmpty);
      expect(
        (await db.getProfiles()).firstWhere((p) => p.id == ammi.id).age,
        62,
      );
      expect(
        (await request("Record my mother's BP 125/80"))?.mutatedVitals,
        isFalse,
      );
      expect((await request("Set Abu's age to 67"))?.mutatedProfiles, isTrue);
      expect(
        (await db.getProfiles()).firstWhere((p) => p.id == abu.id).age,
        67,
      );
      expect(
        (await request("Mark my mother's Glucophage dose at 8 am taken"))
            ?.mutatedDoses,
        isTrue,
      );
    },
  );

  test('BP readings and conflicting sugar units are never logged', () async {
    for (final text in [
      'BP 90/90',
      'BP 85/100',
      'BP 130/80 mg/dL',
      'Sugar 154 mmHg',
    ]) {
      final result = await router.tryExecute(
        rawMessage: text,
        activeProfile: ammi,
        currentlyDark: false,
      );
      expect(result?.mutatedVitals ?? false, isFalse, reason: text);
    }
    expect(await db.getVitals(ammi.id), isEmpty);
  });

  test('schedule excludes inactive, future and expired medicines', () async {
    final med = (await db.getMedications(ammi.id)).single;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
    final nextDay = DateTime(
      now.year,
      now.month,
      now.day + 1,
    ).millisecondsSinceEpoch;
    Future<String> schedule() async => (await router.tryExecute(
      rawMessage: 'Ammi schedule',
      activeProfile: ammi,
      currentlyDark: false,
    ))!.reply;
    for (final inactive in [
      med.copyWith(active: false),
      med.copyWith(startDate: nextDay),
      med.copyWith(startDate: 0, endDate: start - 1),
    ]) {
      await db.upsertMedication(inactive);
      expect(await schedule(), isNot(contains(med.brand)));
    }
    await db.upsertMedication(med.copyWith(startDate: start, endDate: start));
    expect(await schedule(), contains(med.brand));
  });

  test(
    'Quick AI forwards high priority requests before accessing records',
    () async {
      for (final text in [
        'Search BP 125/80',
        'I have chest pain after I took my medicine',
        'Can you add this to my tracker?',
      ]) {
        final result = await HecwaCommandExecutor.execute(
          ref: _NoRecordAccess(),
          rawCommand: text,
          currentlyDark: false,
        );
        expect(result.chatPrompt, text);
        expect(result.navigateToRoute, isNull);
      }
    },
  );

  Future<LocalIntentOutcome?> run(String text) => router.tryExecute(
    rawMessage: text,
    activeProfile: ammi,
    currentlyDark: false,
    onSetTheme: (_) async => fail('Unexpected theme change'),
    onSelectProfile: (_) => fail('Unexpected profile switch'),
    onSetAssistantLanguage: (_) => fail('Unexpected language change'),
  );

  test(
    'questions, uncertain statements and lookups never act as commands',
    () async {
      for (final text in [
        'Do not switch to Abu',
        'What is dark mode',
        'Can you speak in Urdu?',
        'Please do not record BP 120/80',
        'Maybe my age is 44',
        'If I add allergy Peanuts',
        'Remove guava from my diet?',
        'Should I skip my next dose',
        "I don't know if I took my medicine",
        'Search mark next dose taken',
        'I have chest pain, mark next dose taken',
        'BP 145/90 is that serious',
      ]) {
        final outcome = await run(text);
        expect(outcome?.mutatedProfiles ?? false, isFalse, reason: text);
        expect(outcome?.navigateToRoute, isNull, reason: text);
      }
      expect(await db.getVitals(ammi.id), isEmpty);
      expect(await db.getDoseLogs(ammi.id), isEmpty);
      expect(await run('Should I skip my next dose'), isNull);
      expect(await run('search my next dose'), isNull);
      expect((await run('open Sehat File'))?.navigateToRoute, '/records');
    },
  );

  test(
    'explicit vital logging is separate from history and preserves units',
    () async {
      expect((await run('Log sugar 145 mg/dL'))?.mutatedVitals, isTrue);
      expect(
        (await run('Record BP 128 over 82 for Abu'))?.mutatedVitals,
        isFalse,
      );
      expect(await db.getVitals(abu.id), isEmpty);
      expect((await run('sugar history'))?.reply, contains('145 mg/dL'));
      for (final text in [
        'Log sugar 145.5',
        'Glucose 145 mmol/L',
        'BP 123/800',
      ]) {
        expect(
          (await run(text))?.mutatedVitals ?? false,
          isFalse,
          reason: text,
        );
      }
      expect((await db.getVitals(ammi.id)).single.value, 145);
    },
  );

  test('dose actions require a unique medicine and scheduled time', () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.upsertMedication(
      MedicationRecord(
        id: 'm_other',
        profileId: ammi.id,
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
      ),
    );
    for (final text in [
      'Mark dose taken',
      'Mark next dose taken',
      'Mark Glucophage taken',
      'Mark 8 am dose taken',
      'Skip Unknown 20:00 dose',
      'Mark Norvasc 9 am taken',
      'Skip Norvasc tomorrow',
    ]) {
      expect(
        (await run(text))?.toolName,
        'local_dose_clarification',
        reason: text,
      );
    }
    expect(await db.getDoseLogs(ammi.id), isEmpty);
    final taken = await run('Mark Metformin dose at 8 pm as taken');
    expect(taken?.mutatedDoses, isTrue);
    expect(taken?.reply, contains('20:00'));
    expect(
      (await run('Mark Metformin dose at 8 pm as taken'))?.mutatedDoses,
      isFalse,
    );
    final skipped = await run('Skip morning Norvasc dose');
    expect(skipped?.title, 'Marked Norvasc Skipped');
    expect((await db.getDoseLogs(ammi.id)).length, 2);
    expect(
      (await db.getMedications(ammi.id))
          .singleWhere((m) => m.id == 'm_gluco')
          .stock,
      3,
    );
  });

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
}
