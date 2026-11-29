import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/ai_agent_router.dart';
import 'package:hecwa/core/ai/assistant_models.dart';
import 'package:hecwa/core/ai/scan_analysis_models.dart';
import 'package:hecwa/core/database/local_db_mobile.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/services/hecwa_sync_service.dart';
import 'package:hecwa/core/services/places_service.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/features/assistant/presentation/assistant_screen.dart';
import 'package:hecwa/features/profile/presentation/profile_settings_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Phase4TestProfilesNotifier extends FamilyProfilesNotifier {
  @override
  Future<List<FamilyProfile>> build() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    return [
      FamilyProfile(
        id: 'ammi_p4',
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

  group('Phase 4 Emergency 1122 Gate, Health Topic Guard & Places Fallback', () {
    test('triggers 1122 red-flag gate across English, Urdu, Roman Urdu & Pashto with zero false positives', () {
      expect(EmergencyRedFlagGate.isEmergency('Severe chest pain right now'), isTrue);
      expect(EmergencyRedFlagGate.isEmergency("Ammi can't breathe properly"), isTrue);
      expect(EmergencyRedFlagGate.isEmergency('سینے میں درد ہو رہا ہے'), isTrue);
      expect(EmergencyRedFlagGate.isEmergency('seene mein dard aur behosh ho gaye'), isTrue);
      expect(EmergencyRedFlagGate.isEmergency('د سینې درد دی'), isTrue);

      // Must NOT false-positive on routine health questions
      expect(EmergencyRedFlagGate.isEmergency('Back pain for 3 days'), isFalse);
      expect(EmergencyRedFlagGate.isEmergency("When is Ammi's next dose?"), isFalse);
      expect(EmergencyRedFlagGate.isEmergency('My sugar is 195 today'), isFalse);

      expect(EmergencyRedFlagGate.localizedEmergencyReply('ur'), contains('1122'));
      expect(EmergencyRedFlagGate.localizedEmergencyReply('ps'), contains('1122'));
      expect(EmergencyRedFlagGate.localizedEmergencyReply('en'), contains('1122'));
    });

    test('politely guards against off-topic prompts while permitting health queries', () {
      expect(HealthTopicGuard.isClearlyOffTopic('Who won yesterday cricket match?'), isTrue);
      expect(HealthTopicGuard.isClearlyOffTopic('Write python code to sort a list'), isTrue);
      expect(HealthTopicGuard.isClearlyOffTopic('Latest Netflix movie review'), isTrue);

      expect(HealthTopicGuard.isClearlyOffTopic('My fasting sugar jumped to 195'), isFalse);
      expect(HealthTopicGuard.isClearlyOffTopic('Back pain for 3 days — which clinic?'), isFalse);
      expect(HealthTopicGuard.isClearlyOffTopic('When is Ammi next medicine dose?'), isFalse);
    });

    test('builds valid Google Maps fallback URLs with coordinates or city', () {
      final gpsFallback = PlacesService.buildMapsFallback(
        facilityType: 'Emergency Hospital',
        specialistKeyword: 'Emergency Room',
        lat: 33.6844,
        lng: 73.0479,
      );
      expect(gpsFallback.places.first.mapsUrl, contains('google.com/maps/search'));
      expect(gpsFallback.places.first.mapsUrl, contains('33.6844,73.0479'));

      final cityFallback = PlacesService.buildMapsFallback(
        facilityType: 'clinic',
        specialistKeyword: 'Orthopedic',
        city: 'Lahore Pakistan',
      );
      expect(cityFallback.places.first.mapsUrl, contains('Lahore'));
    });
  });

  group('Phase 4 Hybrid AiAgentRouter (Offline SQLite + Mocked On-Device Gemma 3)', () {
    late LocalDbMobile db;
    late HecwaSyncService sync;
    late FamilyProfile ammi;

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

      final now = DateTime.now().millisecondsSinceEpoch;
      ammi = FamilyProfile(
        id: 'ammi_router',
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
          stock: 20,
          active: true,
          updatedAt: now,
        ),
      );
      await db.upsertVital(
        VitalRecord(
          id: 'v_base',
          profileId: ammi.id,
          type: 'sugar',
          value: 142,
          unit: 'mg/dL',
          source: 'lab',
          takenAt: now - 86400000,
          updatedAt: now,
        ),
      );
    });

    tearDown(() async => db.close());

    test('routes offline emergency, off-topic guard, dose lookup, vital logging & Gemma 3 context injection', () async {
      final routerWithoutGemma = AiAgentRouter(
        localDb: db,
        syncService: sync,
        placesService: PlacesService(),
      );

      // 1. Offline 1122 Emergency
      final emg = await routerWithoutGemma.sendMessage(
        message: 'seene mein dard ho raha hai',
        profile: ammi,
        languageCode: 'ur',
        history: const [],
        isOnline: false,
      );
      expect(emg.isEmergency, isTrue);
      expect(emg.callNumber, '1122');
      expect(emg.emergencyPlaces, isNotEmpty);

      // 2. Offline Health Topic Guard
      final offTopic = await routerWithoutGemma.sendMessage(
        message: 'Who won the PSL cricket match?',
        profile: ammi,
        languageCode: 'ur',
        history: const [],
        isOnline: false,
      );
      expect(offTopic.offTopicDeclined, isTrue);
      expect(offTopic.text, contains('ہیکوا'));

      // 3. Offline SQLite Next Dose Lookup
      final doseReply = await routerWithoutGemma.sendMessage(
        message: "When is Ammi's next dose?",
        profile: ammi,
        languageCode: 'en',
        history: const [],
        isOnline: false,
      );
      expect(doseReply.text, contains('Glucophage 500mg'));
      expect(doseReply.text, contains('08:00'));

      // 4. Offline Conversational Vital Update + Baseline Delta
      final vitalReply = await routerWithoutGemma.sendMessage(
        message: 'My fasting sugar jumped from 142 to 195 today',
        profile: ammi,
        languageCode: 'en',
        history: const [],
        isOnline: false,
      );
      expect(vitalReply.vitalLogged, isNotNull);
      expect(vitalReply.vitalLogged!.value, 195);
      expect(vitalReply.vitalLogged!.isConcerning, isTrue);
      expect((await db.getVitals(ammi.id, type: 'sugar')).length, 2);

      // 5. On-Device Offline Gemma 3 LiteRT-LM Context Injection Path
      String? capturedSystemContext;
      final routerWithGemma = AiAgentRouter(
        localDb: db,
        syncService: sync,
        placesService: PlacesService(),
        localGemmaRunner: ({required systemInstruction, required userPrompt}) async {
          capturedSystemContext = systemInstruction;
          return 'Ammi has Glucophage 500mg scheduled at 08:00 and 20:00. Please confirm with your doctor or pharmacist.';
        },
      );

      final gemmaMsg = await routerWithGemma.sendMessage(
        message: 'Tell me about Ammi evening schedule',
        profile: ammi,
        languageCode: 'en',
        history: const [],
        isOnline: false,
      );
      expect(gemmaMsg.engineMode, 'offline_gemma');
      expect(capturedSystemContext, contains('Glucophage 500mg'));
      expect(capturedSystemContext, contains('Penicillin'));
      expect(
        gemmaMsg.trace.any((t) => t.toolName == 'local_gemma_litertlm'),
        isTrue,
      );
    });
  });

  group('Phase 4 Widget Tests (Sehat Assistant Care Cards, 1122 Banner & Offline Gemma Manager)', () {
    testWidgets(
      'AssistantScreen renders Emergency 1122 Banner, Care Navigation Card, Copy Note & Agent Trace cleanly in 360px Urdu RTL + Bara Text',
      (tester) async {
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
              connectivityOnlineProvider.overrideWith((ref) => Stream.value(false)),
              familyProfilesProvider.overrideWith(_Phase4TestProfilesNotifier.new),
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
                  home: AssistantScreen(
                    initialMessagesOverride: [
                      AssistantMessage(
                        id: 'emg_1',
                        role: 'model',
                        text: EmergencyRedFlagGate.localizedEmergencyReply('en'),
                        timestamp: now,
                        isEmergency: true,
                        callNumber: '1122',
                        emergencyPlaces: const [
                          NearbyPlaceItem(
                            name: 'PIMS Emergency Room',
                            address: 'G-8/3 Islamabad',
                            mapsUrl: 'https://maps.google.com/?q=PIMS',
                          ),
                        ],
                        trace: const [
                          AgentTraceEntry(
                            toolName: 'emergency_red_flag_gate',
                            title: 'Emergency Red-Flag Gate Triggered',
                            inputSummary: 'chest pain',
                            outputSummary: 'Immediate 1122 escalation',
                            durationMs: 1,
                            status: 'warning',
                          ),
                        ],
                      ),
                      AssistantMessage(
                        id: 'care_1',
                        role: 'model',
                        text: 'Consider consulting an Orthopedic Specialist.',
                        timestamp: now + 1,
                        engineMode: 'offline_gemma',
                        careNavigation: const CareNavigationData(
                          specialistType: 'Orthopedic Specialist',
                          discussionLabs: ['Vitamin D', 'CBC'],
                          doctorHandoverEn: 'Patient: Ammi (62y). Back pain 3 days.',
                          nearbyPlaces: [
                            NearbyPlaceItem(
                              name: 'Shifa International Hospital',
                              address: 'H-8/4 Islamabad',
                              rating: 4.5,
                              mapsUrl: 'https://maps.google.com/?q=Shifa',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Call Rescue 1122 Now'), findsOneWidget);
        expect(find.text('Nearest Emergency Room'), findsOneWidget);

        // Scroll down to verify Care Navigation Card + Copy Note without overflow
        await tester.scrollUntilVisible(
          find.text('Copy Note'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Suggested Specialist: Orthopedic Specialist'), findsOneWidget);
        expect(find.text('Shifa International Hospital'), findsOneWidget);
        expect(find.text('Copy Note'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ProfileSettingsScreen opens Offline Edge AI (Gemma 3) model manager sheet cleanly',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              familyProfilesProvider.overrideWith(_Phase4TestProfilesNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const ProfileSettingsScreen(),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 400));
        await tester.scrollUntilVisible(
          find.text('Offline Edge AI (Gemma 3)'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Offline Edge AI (Gemma 3)'));
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('Gemma 3 270M (Q8) · ~304 MB'), findsOneWidget);
        expect(find.text('Gemma 3 1B (INT4) · ~555 MB'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
