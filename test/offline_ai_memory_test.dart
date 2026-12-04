import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/ai_agent_router.dart';
import 'package:hecwa/core/ai/assistant_models.dart';
import 'package:hecwa/core/ai/chat_history_repository.dart';
import 'package:hecwa/core/ai/health_memory_engine.dart';
import 'package:hecwa/core/ai/local_intent_router.dart';
import 'package:hecwa/core/database/local_db_mobile.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/services/hecwa_sync_service.dart';
import 'package:hecwa/core/services/places_service.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/features/assistant/presentation/assistant_screen.dart';
import 'package:hecwa/features/assistant/presentation/live_talk_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _TestProfileNotifier extends FamilyProfilesNotifier {
  _TestProfileNotifier(this._profile);
  final FamilyProfile _profile;

  @override
  Future<List<FamilyProfile>> build() async => [_profile];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Offline AI, Intelligent Health Memory, Agentic Actions & SQLite v3', () {
    late LocalDbMobile db;
    late HecwaSyncService sync;
    late FamilyProfile userProfile;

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
      userProfile = FamilyProfile(
        id: 'p_self',
        name: 'Bilal',
        relation: 'Self',
        age: 55,
        gender: 'Male',
        preferredLanguage: 'en',
        allergies: const [],
        conditions: const [],
        updatedAt: now,
      );
      await db.upsertProfile(userProfile);
      await db.upsertVital(
        VitalRecord(
          id: 'v_bp_1',
          profileId: userProfile.id,
          type: 'bp',
          value: 132,
          secondaryValue: 84,
          unit: 'mmHg',
          source: 'manual',
          note: 'Morning reading',
          takenAt: now - 86400000 * 2,
          updatedAt: now - 86400000 * 2,
        ),
      );
      await db.upsertVital(
        VitalRecord(
          id: 'v_bp_2',
          profileId: userProfile.id,
          type: 'bp',
          value: 142,
          secondaryValue: 90,
          unit: 'mmHg',
          source: 'manual',
          note: 'After work',
          takenAt: now - 86400000,
          updatedAt: now - 86400000,
        ),
      );
    });

    tearDown(() async => db.close());

    test('extracts age update, symptom change, filters casual/hypothetical chatter, and gates sensitive memories on consent', () {
      final now = DateTime(2026, 12, 2, 12, 0);

      // 1. Age update
      final ageRes = HealthMemoryEngine.extract(
        'My age was 55, but now I am 56.',
        profile: userProfile,
        now: now,
      );
      expect(ageRes.ageUpdate, isNotNull);
      expect(ageRes.ageUpdate!.previousAge, 55);
      expect(ageRes.ageUpdate!.newAge, 56);

      // 2. Symptom timeline & condition improvement
      final headacheRes = HealthMemoryEngine.extract(
        'Yesterday I had a headache, but today I feel better.',
        profile: userProfile,
        now: now,
      );
      expect(headacheRes.autoSaveMemories, hasLength(1));
      final mem = headacheRes.autoSaveMemories.single;
      expect(mem.category, 'symptom');
      expect(mem.topic, 'headache');
      expect(mem.status, 'improved');
      expect(mem.summary, contains('2026-12-01'));
      expect(mem.summary, contains('2026-12-02'));
      expect(mem.isSensitive, isFalse);
      expect(mem.userConfirmed, isTrue);

      // 3. Hypotheticals, examples, questions, uncertain statements MUST NOT be saved
      for (final noise in [
        'For example, if someone had a headache yesterday, what should they do?',
        'Maybe I might have a headache, not sure.',
        'What causes a headache?',
        'Suppose my age was 55 and now 56.',
        'Thanks, okay got it!',
      ]) {
        final ignored = HealthMemoryEngine.extract(
          noise,
          profile: userProfile,
          now: now,
        );
        expect(ignored.hasAnything, isFalse, reason: 'Should ignore: $noise');
      }

      // 4. Sensitive memory (allergy / diagnosis) requires explicit user consent
      final allergyRes = HealthMemoryEngine.extract(
        'I am allergic to Penicillin.',
        profile: userProfile,
        now: now,
      );
      expect(allergyRes.autoSaveMemories, isEmpty);
      expect(allergyRes.consentRequiredMemories, hasLength(1));
      expect(allergyRes.consentRequiredMemories.single.isSensitive, isTrue);
      expect(allergyRes.consentRequiredMemories.single.userConfirmed, isFalse);
      expect(allergyRes.consentRequiredMemories.single.category, 'allergy');
    });

    test('executes validated offline actions: dark theme, profile age update, previous BP readings & headache memory recall', () async {
      ThemeMode? appliedTheme;
      final localRouter = LocalIntentRouter(
        localDb: db,
        syncService: sync,
        pendingRemindersLoader: (_) async => const [],
      );

      // 1. Validated app action: "Change my app theme to dark."
      final themeOut = await localRouter.tryExecute(
        rawMessage: 'Change my app theme to dark.',
        activeProfile: userProfile,
        currentlyDark: false,
        onSetTheme: (m) async => appliedTheme = m,
      );
      expect(themeOut, isNotNull);
      expect(appliedTheme, ThemeMode.dark);

      // 2. Validated app action: "Show me my previous blood pressure readings."
      final bpHist = await localRouter.tryExecute(
        rawMessage: 'Show me my previous blood pressure readings.',
        activeProfile: userProfile,
        currentlyDark: true,
      );
      expect(bpHist, isNotNull);
      expect(bpHist!.reply, contains('142/90 mmHg'));
      expect(bpHist.reply, contains('132/84 mmHg'));

      // 3. Intelligent profile age update saved to SQLite & queued for sync
      final ageOut = await localRouter.tryExecute(
        rawMessage: 'My age was 55, but now I am 56.',
        confirmChange: (_, _) async => true,
        activeProfile: userProfile,
        currentlyDark: true,
      );
      expect(ageOut, isNotNull);
      expect(ageOut!.mutatedProfiles, isTrue);
      final updatedProfiles = await db.getProfiles();
      expect(updatedProfiles.single.age, 56);
      final memoriesAfterAge = await db.getHealthMemories(userProfile.id);
      expect(memoriesAfterAge.any((m) => m.topic == 'age'), isTrue);

      // 4. Save a headache memory from last week & verify smart offline recall
      final lastWeek = DateTime.now().subtract(const Duration(days: 6));
      await sync.saveHealthMemory(
        HealthMemoryRecord(
          id: 'mem_headache_1',
          profileId: userProfile.id,
          category: 'symptom',
          topic: 'headache',
          summary:
              'Headache reported after long screen hours; improved after rest.',
          status: 'improved',
          recordedDate: HealthMemoryEngine.formatIsoDate(lastWeek),
          createdAt: lastWeek.millisecondsSinceEpoch,
          updatedAt: lastWeek.millisecondsSinceEpoch,
        ),
      );

      final recallOut = await localRouter.tryExecute(
        rawMessage: 'What did I tell you about my headache last week?',
        activeProfile: updatedProfiles.single,
        currentlyDark: true,
      );
      expect(recallOut, isNotNull);
      expect(recallOut!.reply, contains('Headache reported'));
      expect(
        recallOut.reply,
        contains(HealthMemoryEngine.formatIsoDate(lastWeek)),
      );

      // 5. Instant offline profile identity lookup ("hello what's my name", "what is my age")
      final nameOut = await localRouter.tryExecute(
        rawMessage: "hello what's my name",
        activeProfile: updatedProfiles.single,
        currentlyDark: true,
      );
      expect(nameOut, isNotNull);
      expect(nameOut!.toolName, 'local_profile_identity');
      expect(nameOut.reply, contains('Bilal'));

      final ageLookup = await localRouter.tryExecute(
        rawMessage: 'What is my age?',
        activeProfile: updatedProfiles.single,
        currentlyDark: true,
      );
      expect(ageLookup, isNotNull);
      expect(ageLookup!.reply, contains('56'));
    });

    test('AiAgentRouter extracts & deduplicates health memories and gates sensitive allergies on consent', () async {
      final router = AiAgentRouter(
        localDb: db,
        syncService: sync,
        placesService: PlacesService(),
      );

      // Turn 1: report symptom change -> saved locally in SQLite
      final turn1 = await router.sendMessage(
        message: 'Yesterday I had a headache, but today I feel better.',
        confirmChange: (_, _) async => true,
        profile: userProfile,
        languageCode: 'en',
        history: const [],
        isOnline: false,
      );
      expect(turn1.engineMode, 'cloud_gemini');
      expect(turn1.memorySavedNotice, contains('headache'));

      // Duplicate report on same day deduplicates rather than inserting twice
      await router.sendMessage(
        message: 'Yesterday I had a headache, but today I feel better.',
        confirmChange: (_, _) async => true,
        profile: userProfile,
        languageCode: 'en',
        history: const [],
        isOnline: false,
      );
      final storedMems = await db.getHealthMemories(userProfile.id);
      expect(storedMems.where((m) => m.topic == 'headache').length, 1);

      // Turn 2: sensitive allergy prompts user consent and does NOT auto-save!
      final turn3 = await router.sendMessage(
        message: 'I am allergic to Sulfa drugs.',
        profile: userProfile,
        languageCode: 'en',
        history: const [],
        isOnline: false,
      );
      expect(turn3.pendingMemoryConsent, isNotNull);
      expect(turn3.pendingMemoryConsent!.category, 'allergy');
      expect(
        (await db.getHealthMemories(userProfile.id))
            .where((m) => m.category == 'allergy'),
        isEmpty,
      );
    });

    test('ChatHistoryRepository stores chat titles in local SQLite chat_threads table', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = ChatHistoryRepository(
        prefs: prefs,
        localDb: db,
        uidOverride: 'u_local',
        enableCloudSync: false,
      );
      addTearDown(repo.dispose);

      final thread = ChatThread(
        id: 'thr_sqlite_1',
        profileId: userProfile.id,
        title: 'Headache follow-up',
        createdAt: 1000,
        updatedAt: 1000,
      );
      await repo.appendMessage(
        profileId: userProfile.id,
        thread: thread,
        message: const AssistantMessage(
          id: 'm1',
          role: 'user',
          text: 'Yesterday I had a headache',
          timestamp: 1005,
        ),
      );

      final sqliteRows = await db.getChatThreads(userProfile.id);
      expect(sqliteRows, hasLength(1));
      expect(sqliteRows.single.title, 'Headache follow-up');

      await repo.deleteThread(userProfile.id, 'thr_sqlite_1');
      expect(await db.getChatThreads(userProfile.id), isEmpty);
    });
  });

  group('Redesigned Chat (+ 4 tools, no trace/avatar) & Live Voice Filter UI', () {
    const profile = FamilyProfile(
      id: 'p_ui',
      name: 'Ayesha',
      relation: 'Self',
      age: 34,
      gender: 'Female',
      preferredLanguage: 'en',
      updatedAt: 1,
    );

    testWidgets(
      'AssistantScreen shows 4-item + menu, hides step trace, and supports sensitive memory consent card',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              familyProfilesProvider.overrideWith(
                () => _TestProfileNotifier(profile),
              ),
              connectivityOnlineProvider.overrideWith(
                (ref) => Stream.value(false),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: AssistantScreen(
                initialMessagesOverride: [
                  AssistantMessage(
                    id: 'm_consent',
                    role: 'model',
                    text: 'Please confirm if you want me to remember your Penicillin allergy.',
                    timestamp: 1000,
                    engineMode: 'offline_sqlite',
                    pendingMemoryConsent: const HealthMemoryRecord(
                      id: 'mem_pen',
                      profileId: 'p_ui',
                      category: 'allergy',
                      topic: 'penicillin',
                      summary: 'Reported allergy to Penicillin.',
                      status: 'active',
                      recordedDate: '2026-12-02',
                      isSensitive: true,
                      userConfirmed: false,
                      createdAt: 1000,
                      updatedAt: 1000,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // No step trace, no "Check my understanding", no Chat history / New chat AppBar buttons
        expect(find.textContaining('steps'), findsNothing);
        expect(find.text('Check my understanding'), findsNothing);
        expect(find.byTooltip('Chat history'), findsNothing);
        expect(find.byTooltip('New chat'), findsNothing);

        // Sensitive memory consent card appears and dismisses cleanly on Ignore
        expect(find.text('Save sensitive health memory?'), findsOneWidget);
        await tester.tap(find.text('Ignore'));
        await tester.pumpAndSettle();
        expect(find.text('Save sensitive health memory?'), findsNothing);

        // Tap "+" button and verify all 3 online tools appear (and Offline AI is gone)
        await tester.tap(find.byTooltip('More tools'));
        await tester.pumpAndSettle();
        expect(find.text('Live Camera'), findsOneWidget);
        expect(find.text('Live Voice'), findsOneWidget);
        expect(find.text('Offline AI'), findsNothing);
        expect(find.text('Scan Report'), findsOneWidget);
      },
    );

    testWidgets(
      'LiveTalkScreen replaces top Mute Speaker & Voice Options with Filter sheet containing Language & Mute Speaker',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              familyProfilesProvider.overrideWith(
                () => _TestProfileNotifier(profile),
              ),
              connectivityOnlineProvider.overrideWith(
                (ref) => Stream.value(true),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const LiveTalkScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Separate top-bar Mute Speaker & Voice options buttons are removed
        expect(find.byTooltip('Mute speaker'), findsNothing);
        expect(find.byTooltip('Voice options'), findsNothing);

        // Unified Filter button opens sheet containing Language, Mute Speaker, Captions, Engine
        await tester.tap(find.byTooltip('Voice filters').first);
        await tester.pumpAndSettle();
        expect(find.text('Voice Filters & Options'), findsOneWidget);
        expect(find.text('Starting language'), findsOneWidget);
        expect(find.text('پنجابی'), findsOneWidget);
        expect(find.text('سنڌي'), findsOneWidget);
        expect(find.text('Mute Speaker'), findsOneWidget);
        expect(find.text('Show Live Captions'), findsOneWidget);
      },
    );
  });
}
