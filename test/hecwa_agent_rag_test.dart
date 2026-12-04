import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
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

    test(
      'a greeting is answered online without reading or sending a profile',
      () async {
        Map<String, dynamic>? sent;
        final router = AiAgentRouter(
          localDb: db,
          syncService: sync,
          placesService: PlacesService(),
          chatRequest: (payload) async {
            sent = payload;
            return {'reply': 'Response generated for this greeting.'};
          },
        );
        final result = await router.sendMessage(
          message: 'hi',
          profile: patient,
          languageCode: 'ur',
          history: const [],
          isOnline: true,
        );
        expect(sent, {'message': 'hi', 'language': 'ur'});
        expect(result.text, 'Response generated for this greeting.');
      },
    );

    test('a Firebase 500 can fall back to a general answer without patient data or tools', () async {
      final calls = <(String, String)>[];
      final router = AiAgentRouter(
        localDb: db,
        syncService: sync,
        placesService: PlacesService(),
        chatRequest: (_) async => throw FirebaseFunctionsException(
          code: 'internal',
          message: 'Synthetic server error',
        ),
        generalAnswerRequest: (message, language) async {
          calls.add((message, language));
          return 'A generated general health answer.';
        },
      );
      final result = await router.sendMessage(
        message: 'How can I improve my sleep?',
        profile: patient,
        languageCode: 'en',
        history: const [
          AssistantMessage(
            id: 'old',
            role: 'user',
            text: 'private history',
            timestamp: 1,
          ),
        ],
        isOnline: true,
      );
      expect(calls, [('How can I improve my sleep?', 'en')]);
      expect(result.text, 'A generated general health answer.');
      expect(result.vitalLogged, isNull);
      expect(result.searchSources, isEmpty);
    });

    test('searches and saved-health questions never degrade to an unsourced answer', () async {
      var fallbackCalls = 0;
      final router = AiAgentRouter(
        localDb: db,
        syncService: sync,
        placesService: PlacesService(),
        chatRequest: (_) async => throw FirebaseFunctionsException(
          code: 'internal',
          message: 'Synthetic server error',
        ),
        generalAnswerRequest: (_, _) async {
          fallbackCalls++;
          return 'Unexpected fallback';
        },
      );
      final search = await router.sendMessage(
        message: 'Search for safe sleep habits',
        profile: patient,
        languageCode: 'en',
        history: const [],
        isOnline: true,
      );
      expect(search.searchStatus, AssistantSearchStatus.unverified);
      final saved = await router.sendMessage(
        message: 'What is my latest BP reading?',
        profile: patient,
        languageCode: 'en',
        history: const [],
        isOnline: true,
      );
      expect(saved.text, assistantUnavailable('en'));
      expect(fallbackCalls, 0);
    });

    test('a city hospital query returns sourced ratings, but does not cache the listing', () async {
      var chatCalls = 0;
      Map<String, Object?>? sent;
      final router = AiAgentRouter(
        localDb: db,
        syncService: sync,
        placesService: PlacesService(
          directoryRequest: (request) async {
            sent = request;
            return {
              'source': 'google_places_v1',
              'places': [
                {
                  'countryCode': 'PK',
                  'name': 'Example Hospital',
                  'address': 'Lahore, Pakistan',
                  'mapsUrl': 'https://www.google.com/maps/place/Example',
                  'rating': 4.2,
                  'userRatingCount': 83,
                  'phone': 'Example number',
                },
              ],
            };
          },
        ),
        chatRequest: (_) async {
          chatCalls++;
          return {};
        },
      );
      final reply = await router.sendMessage(
        message: 'show me hospitals in Lahore',
        profile: patient,
        languageCode: 'en',
        isOnline: true,
        history: const [
          AssistantMessage(
            id: 'old',
            role: 'user',
            text: 'private history',
            timestamp: 1,
          ),
        ],
      );
      expect(chatCalls, 0);
      expect(sent?['publicCity'], 'Lahore');
      expect(sent?.keys, isNot(contains('history')));
      expect(sent?.keys, isNot(contains('profileId')));
      expect(reply.careNavigation?.nearbyPlaces.single.rating, 4.2);
      expect(reply.careNavigation?.nearbyPlaces.single.userRatingCount, 83);
      final saved = AssistantMessage.fromStorageMap(reply.toStorageMap());
      expect(saved.careNavigation?.placesSource, 'maps_deep_link_fallback');
      expect(saved.careNavigation?.nearbyPlaces.single.rating, isNull);
      expect(saved.careNavigation?.nearbyPlaces.single.phone, isEmpty);
    });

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
      expect(suggestOutcome!.mutatedProfiles, isFalse);
      expect(
        suggestOutcome.reply,
        isNot(contains('No personalized food update')),
      );

      final refreshed = (await db.getProfiles()).firstWhere(
        (p) => p.id == patient.id,
      );
      final addOutcome = await localRouter.tryExecute(
        rawMessage: 'add banana to my recommended food',
        confirmChange: (_, _) async => true,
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
