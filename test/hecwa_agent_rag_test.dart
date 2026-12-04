import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/ai_agent_router.dart';
import 'package:hecwa/core/ai/assistant_models.dart';
import 'package:hecwa/core/ai/hecwa_agent_toolkit.dart';
import 'package:hecwa/core/ai/hecwa_health_rag.dart';
import 'package:hecwa/core/ai/local_intent_router.dart';
import 'package:hecwa/core/database/local_db_mobile.dart';
import 'package:hecwa/core/models/diet_guide_models.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/services/hecwa_sync_service.dart';
import 'package:hecwa/core/services/places_service.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/core/widgets/hecwa_ai_orb.dart';
import 'package:hecwa/features/assistant/presentation/voice_waveform.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocalDbMobile db;
  late HecwaSyncService sync;
  late HecwaHealthRagEngine rag;
  late HecwaAgentToolkit toolkit;
  late LocalIntentRouter localRouter;
  late AiAgentRouter aiRouter;
  late FamilyProfile patient;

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
    rag = HecwaHealthRagEngine(
      localDb: db,
      assetLoader: (p) => File(p).readAsString(),
    );
    toolkit = HecwaAgentToolkit(localDb: db, syncService: sync, ragEngine: rag);
    localRouter = LocalIntentRouter(
      localDb: db,
      syncService: sync,
      agentToolkit: toolkit,
    );
    aiRouter = AiAgentRouter(
      localDb: db,
      syncService: sync,
      placesService: PlacesService(),
    );

    final now = DateTime.now().millisecondsSinceEpoch;
    patient = FamilyProfile(
      id: 'p_ali',
      name: 'Ali Khan',
      relation: 'Self',
      age: 42,
      gender: 'Male',
      conditions: const ['Hypertension', 'Type 2 Diabetes'],
      allergies: const ['Penicillin'],
      preferredLanguage: 'en',
      updatedAt: now,
    );
    await db.upsertProfile(patient);

    await db.upsertMedication(
      MedicationRecord(
        id: 'med_met',
        profileId: patient.id,
        brand: 'Glucophage',
        salt: 'Metformin',
        strength: '500mg',
        form: 'tablet',
        doseCode: 'BD',
        times: const ['08:00', '20:00'],
        withFood: 'after_food',
        startDate: now,
        stock: 20,
        updatedAt: now,
      ),
    );

    await db.upsertVital(
      VitalRecord(
        id: 'v_bp',
        profileId: patient.id,
        type: 'bp',
        value: 146,
        secondaryValue: 92,
        unit: 'mmHg',
        source: 'manual',
        note: 'Morning BP',
        takenAt: now,
        updatedAt: now,
      ),
    );

    await db.upsertScan(
      ScanRecord(
        id: 'scan_lab_1',
        profileId: patient.id,
        type: 'lab',
        extracted: const {
          'clinicOrLabName': 'Chughtai Lab',
          'labTests': [
            {'testName': 'HbA1c', 'patientValue': '7.9%', 'status': 'High'},
          ],
        },
        summaryLocalized: 'HbA1c is elevated at 7.9%.',
        summaryEn: 'HbA1c is elevated at 7.9%.',
        safety: const {},
        createdAt: now,
        updatedAt: now,
      ),
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('HecwaHealthRagEngine — On-device Hybrid Health RAG', () {
    test('retrieves headache self-care + screens NSAIDs for hypertensive user even with typos', () async {
      final result = await rag.retrieve(
        query: 'my head do headec suggest me a medican',
        profile: patient,
      );

      expect(result.clinicalEntry, isNotNull);
      expect(result.clinicalEntry!.id, 'headache');
      expect(result.promptContext, contains('Paracetamol'));
      // Hypertensive profile triggers personal NSAID caution
      expect(
        result.promptContext.toLowerCase(),
        anyOf(
          contains('ibuprofen'),
          contains('nsaid'),
          contains('hypertension'),
        ),
      );
      expect(result.promptContext, contains('Chughtai Lab'));
      expect(result.promptContext, contains('HbA1c 7.9%'));

      final meds = await db.getMedications(patient.id);
      final vitals = await db.getVitals(patient.id);
      final directReply = rag.buildDirectClinicalReply(
        entry: result.clinicalEntry!,
        profile: patient,
        activeMeds: meds,
        vitals: vitals,
        languageCode: 'en',
        askedForMedicine: true,
      );
      expect(directReply, isNotNull);
      expect(directReply!, contains('Paracetamol'));
      expect(directReply, contains('doctor or pharmacist'));
      expect(directReply.toLowerCase(), isNot(contains('cannot provide')));
    });
  });

  group('HecwaAgentToolkit — 10-tool Unified Agent Actions', () {
    test('exposes Gemini Function Calling tools bundle cleanly', () {
      expect(HecwaAgentToolkit.geminiTools, hasLength(1));
    });

    test(
      'suggest_foods_for_profile generates and persists tailored foods to Home',
      () async {
        final res = await toolkit.executeTool(
          name: 'suggest_foods_for_profile',
          args: const {'saveToHome': true, 'goalOrFocus': 'blood sugar and BP'},
          activeProfile: patient,
        );

        expect(res.ok, isTrue);
        expect(res.mutatedProfiles, isTrue);

        final updated = (await db.getProfiles()).firstWhere(
          (p) => p.id == patient.id,
        );
        final guide = DietGuide.fromMap(updated.dietGuide);
        expect(guide.isEmpty, isFalse);
        expect(guide.fruits, isNotEmpty);
        expect(guide.cookedFood, isNotEmpty);
      },
    );

    test('add_recommended_food and remove_recommended_food mutate SQLite DietGuide live', () async {
      final addRes = await toolkit.executeTool(
        name: 'add_recommended_food',
        args: const {
          'foodName': 'Oats Porridge',
          'category': 'cooked',
          'bestTime': 'Breakfast',
        },
        activeProfile: patient,
      );

      expect(addRes.ok, isTrue);
      expect(addRes.mutatedProfiles, isTrue);

      var updated = (await db.getProfiles()).firstWhere(
        (p) => p.id == patient.id,
      );
      var guide = DietGuide.fromMap(updated.dietGuide);
      expect(
        guide.cookedFood.any(
          (f) => f.name.toLowerCase().contains('oats porridge'),
        ),
        isTrue,
      );

      final removeRes = await toolkit.executeTool(
        name: 'remove_recommended_food',
        args: const {'foodName': 'Oats Porridge'},
        activeProfile: patient,
      );
      expect(removeRes.ok, isTrue);
      expect(removeRes.mutatedProfiles, isTrue);

      updated = (await db.getProfiles()).firstWhere((p) => p.id == patient.id);
      guide = DietGuide.fromMap(updated.dietGuide);
      expect(
        guide.cookedFood.any(
          (f) => f.name.toLowerCase().contains('oats porridge'),
        ),
        isFalse,
      );
    });

    test(
      'add_medication_reminder requires review and does not mutate the tracker',
      () async {
        final res = await toolkit.executeTool(
          name: 'add_medication_reminder',
          args: const {
            'brand': 'Augmentin',
            'salt': 'Amoxicillin + Clavulanic Acid',
            'strength': '625mg',
            'doseCode': 'BD',
          },
          activeProfile: patient,
        );

        expect(res.ok, isFalse);
        expect(res.responseMap['requiresUserReview'], isTrue);
        expect(res.mutatedMedications, isFalse);
        final meds = await db.getMedications(patient.id);
        expect(meds.any((m) => m.brand == 'Augmentin'), isFalse);
      },
    );

    test(
      'update_profile_health_info persists new allergy and condition',
      () async {
        final res = await toolkit.executeTool(
          name: 'update_profile_health_info',
          args: const {
            'age': 43,
            'addAllergy': 'Sulfa',
            'addCondition': 'Migraine',
          },
          activeProfile: patient,
        );

        expect(res.ok, isTrue);
        expect(res.mutatedProfiles, isTrue);
        final updated = (await db.getProfiles()).firstWhere(
          (p) => p.id == patient.id,
        );
        expect(updated.age, 43);
        expect(updated.allergies, contains('Sulfa'));
        expect(updated.conditions, contains('Migraine'));
      },
    );
  });

  group('Firebase chat routing', () {
    test(
      'general chat keeps follow-ups private and ignores record writes',
      () async {
        Map<String, dynamic>? sent;
        final router = AiAgentRouter(
          localDb: db,
          syncService: sync,
          placesService: PlacesService(),
          chatRequest: (payload) async {
            sent = payload;
            return {
              'reply': 'Which reading do you mean?',
              'vitalLogged': {'type': 'sugar', 'value': 90, 'unit': 'mg/dL'},
            };
          },
        );
        final result = await router.sendMessage(
          message: 'What about the second number?',
          profile: AiAgentRouter.generalChat,
          languageCode: 'en',
          history: List.generate(
            8,
            (i) => AssistantMessage(
              id: '$i',
              role: i.isEven ? 'user' : 'model',
              text: 'Turn $i',
              timestamp: i,
              isEmergency: i == 7,
            ),
          ),
          isOnline: true,
        );
        expect(sent!['profileId'], AiAgentRouter.generalChat.id);
        expect(sent!.containsKey('fallbackProfileContext'), isFalse);
        final history = sent!['history'] as List;
        expect(history.length, 6);
        expect(history.last['text'], 'Turn 7');
        expect(result.vitalLogged, isNull);
        expect(result.pendingMemoryConsent, isNull);
        expect(result.text, 'Which reading do you mean?');
      },
    );

    test(
      'a public lookup sends no profile or history and returns safe sources',
      () async {
        Map<String, dynamic>? sent;
        final router = AiAgentRouter(
          localDb: db,
          syncService: sync,
          placesService: PlacesService(),
          chatRequest: (payload) async {
            sent = payload;
            return {
              'reply': 'A verified public reference.',
              'searchStatus': 'grounded',
              'sources': [
                {'title': 'DRAP', 'url': 'https://www.dra.gov.pk/reference'},
                {
                  'title': 'Spoof',
                  'url': 'https://dra.gov.pk.example.com/path',
                },
              ],
            };
          },
        );
        final result = await router.sendMessage(
          message: 'Search for oral rehydration salts in Pakistan',
          profile: patient,
          languageCode: 'en',
          history: const [
            AssistantMessage(
              id: 'old',
              role: 'user',
              text: 'private context',
              timestamp: 1,
            ),
          ],
          isOnline: true,
        );
        expect(sent!.keys, unorderedEquals(['message', 'language']));
        expect(result.searchStatus, AssistantSearchStatus.grounded);
        expect(result.searchSources.map((s) => s.title), ['DRAP']);
        final restored = AssistantMessage.fromStorageMap(result.toStorageMap());
        expect(restored.searchSources.single.url.host, 'www.dra.gov.pk');
      },
    );

    test(
      'an answer without trusted search citations is not presented',
      () async {
        final router = AiAgentRouter(
          localDb: db,
          syncService: sync,
          placesService: PlacesService(),
          chatRequest: (_) async => {
            'reply': 'Definitely in stock',
            'searchStatus': 'grounded',
            'sources': [
              {'title': 'Unsafe', 'url': 'http://www.dra.gov.pk'},
            ],
            'vitalLogged': {'type': 'sugar', 'value': 66, 'unit': 'mg/dL'},
          },
        );
        final result = await router.sendMessage(
          message: 'Search for cough syrup in Pakistan',
          profile: patient,
          languageCode: 'en',
          history: const [],
          isOnline: true,
        );
        expect(result.searchStatus, AssistantSearchStatus.unverified);
        expect(result.text, isNot(contains('in stock')));
        expect(result.vitalLogged, isNull);
      },
    );

    test('ordinary questions use Firebase and errors do not trigger a second model', () async {
      var calls = 0;
      final router = AiAgentRouter(
        localDb: db,
        syncService: sync,
        placesService: PlacesService(),
        chatRequest: (payload) async {
          calls++;
          expect(payload['profileId'], patient.id);
          expect(payload['language'], 'sd');
          throw StateError('mock service failure');
        },
      );
      final result = await router.sendMessage(
        message: 'How can I sleep better?',
        profile: patient,
        languageCode: 'sd',
        history: const [],
        isOnline: true,
      );
      expect(calls, 1);
      expect(result.text, assistantUnavailable('sd'));
    });
  });

  group('Offline Agent Routing & Anti-Robotic-Intro Persona', () {
    test('LocalIntentRouter suggests foods based on info and adds food to Recommended Food', () async {
      final suggestOutcome = await localRouter.tryExecute(
        rawMessage: 'suggest me food based on my information',
        activeProfile: patient,
        currentlyDark: false,
        languageCode: 'en',
      );
      expect(suggestOutcome, isNotNull);
      expect(suggestOutcome!.mutatedProfiles, isTrue);
      expect(
        suggestOutcome.reply,
        isNot(contains('No personalized food update')),
      );

      final refreshed = (await db.getProfiles()).firstWhere(
        (p) => p.id == patient.id,
      );
      final addOutcome = await localRouter.tryExecute(
        rawMessage: 'add banana to my recommended food',
        activeProfile: refreshed,
        currentlyDark: false,
        languageCode: 'en',
      );
      expect(addOutcome, isNotNull);
      expect(addOutcome!.toolName, 'add_recommended_food');
      expect(addOutcome.mutatedProfiles, isTrue);

      final afterAdd = (await db.getProfiles()).firstWhere(
        (p) => p.id == patient.id,
      );
      final guide = DietGuide.fromMap(afterAdd.dietGuide);
      expect(
        guide.fruits.any((f) => f.name.toLowerCase().contains('banana')),
        isTrue,
      );
    });

    test('AiAgentRouter requires internet cleanly when offline and never repeats self-intro on follow-ups', () async {
      final offlineReply = await aiRouter.sendMessage(
        message: 'my head do headec suggest me a medican',
        profile: patient,
        languageCode: 'en',
        history: const [],
        isOnline: false,
      );
      expect(offlineReply.offTopicDeclined, isFalse);
      expect(offlineReply.engineMode, 'cloud_gemini');
      expect(offlineReply.text.toLowerCase(), contains('internet'));

      // Follow-up greeting should NOT repeat full "I am Hecwa AI" self-intro
      final secondHi = await aiRouter.sendMessage(
        message: 'hi',
        profile: patient,
        languageCode: 'en',
        history: const [
          AssistantMessage(id: 'm1', role: 'user', text: 'hi', timestamp: 1),
          AssistantMessage(
            id: 'm2',
            role: 'model',
            text: 'Assalam-o-Alaikum Ali! I am Hecwa AI...',
            timestamp: 2,
          ),
        ],
        isOnline: true,
      );
      expect(secondHi.text.toLowerCase(), isNot(contains('i am hecwa ai')));
    });
  });

  group('HecwaPixelOrb — Animated Gradient Pixel-Sphere Widget', () {
    testWidgets('renders cleanly across all modes in light and dark themes', (
      tester,
    ) async {
      final levels = VoiceLevels()..add(0.75);
      addTearDown(levels.dispose);

      for (final mode in HecwaOrbMode.values) {
        for (final dark in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: dark ? AppTheme.dark() : AppTheme.light(),
              home: Scaffold(
                body: Center(
                  child: HecwaPixelOrb(
                    size: 168,
                    mode: mode,
                    levelListenable: levels,
                    readLevel: () => levels.samples.last,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(HecwaPixelOrb), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
    });
  });
}
