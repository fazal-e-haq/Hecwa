import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/ai_agent_router.dart';
import 'package:hecwa/core/ai/assistant_models.dart';
import 'package:hecwa/core/ai/chat_history_repository.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/features/assistant/presentation/assistant_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestProfiles extends FamilyProfilesNotifier {
  @override
  Future<List<FamilyProfile>> build() async => const [
    FamilyProfile(
      id: 'p_ammi',
      name: 'Ammi',
      relation: 'Mother',
      age: 58,
      gender: 'Female',
      preferredLanguage: 'en',
      conditions: ['Diabetes'],
      updatedAt: 1,
    ),
  ];
}

class _FakeRouter extends Fake implements AiAgentRouter {
  int callCount = 0;

  @override
  Future<AssistantMessage> sendMessage({
    required String message,
    required FamilyProfile profile,
    required String languageCode,
    required List<AssistantMessage> history,
    required bool isOnline,
    bool preferOffline = false,
    String cityFallback = 'Islamabad Pakistan',
  }) async {
    callCount++;
    return AssistantMessage(
      id: 'ai_$callCount',
      role: 'model',
      text: 'Reply $callCount for: $message',
      timestamp: DateTime.now().millisecondsSinceEpoch + callCount,
      engineMode: 'cloud_gemini',
    );
  }
}

void main() {
  group('ChatHistoryRepository unit tests', () {
    test('ChatThread.titleFromPrompt trims and caps cleanly', () {
      expect(ChatThread.titleFromPrompt('  What is HbA1c? '), 'What is HbA1c?');
      expect(ChatThread.titleFromPrompt('   '), 'Health chat');
      final longTitle = ChatThread.titleFromPrompt(
        'Explain Ammi morning fasting sugar reading and what food she should eat after breakfast today',
      );
      expect(longTitle.length, lessThanOrEqualTo(50));
      expect(longTitle.endsWith('…'), isTrue);
    });

    test('AssistantMessage round-trips rich vital & care data', () {
      final original = AssistantMessage(
        id: 'm_rich',
        role: 'model',
        text: 'Logged BP and found a clinic.',
        timestamp: 1700000005000,
        engineMode: 'cloud_gemini',
        vitalLogged: const VitalLoggedSummary(
          type: 'bp',
          value: 138,
          secondaryValue: 88,
          unit: 'mmHg',
          deltaNote: 'Slightly elevated',
          isConcerning: true,
        ),
        careNavigation: const CareNavigationData(
          specialistType: 'Cardiologist',
          discussionLabs: ['ECG', 'Lipid Panel'],
          nearbyQuery: 'cardiologist near me',
          doctorHandoverEn: 'BP 138/88 logged.',
          nearbyPlaces: [
            NearbyPlaceItem(
              name: 'City Heart Clinic',
              address: 'Main Blvd',
              mapsUrl: 'https://maps.google.com/?q=City+Heart+Clinic',
            ),
          ],
        ),
      );

      final restored = AssistantMessage.fromStorageMap(original.toStorageMap());
      expect(restored.id, 'm_rich');
      expect(restored.role, 'model');
      expect(restored.vitalLogged?.formattedReading, '138/88 mmHg');
      expect(restored.vitalLogged?.isConcerning, isTrue);
      expect(restored.careNavigation?.specialistType, 'Cardiologist');
      expect(restored.careNavigation?.nearbyPlaces.single.name, 'City Heart Clinic');
    });

    test(
      'appendMessage serializes concurrent writes, streams updates, deletes, and clears',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final repo = ChatHistoryRepository(
          prefs: prefs,
          uidOverride: 'uid_test',
          enableCloudSync: false,
        );
        addTearDown(repo.dispose);

        final thread = ChatThread(
          id: 'thread_01',
          profileId: 'p_ammi',
          title: 'Ammi sugar check',
          createdAt: 1000,
          updatedAt: 1000,
        );

        final userMsg = const AssistantMessage(
          id: 'u_1',
          role: 'user',
          text: 'Is 140 fasting sugar high?',
          timestamp: 1001,
        );
        final aiMsg = const AssistantMessage(
          id: 'm_1',
          role: 'model',
          text: 'Fasting sugar of 140 mg/dL is above normal target.',
          timestamp: 1002,
          engineMode: 'cloud_gemini',
        );

        final streamedCounts = <int>[];
        final sub = repo.watchThreads('p_ammi').listen((threads) {
          streamedCounts.add(threads.length);
        });
        addTearDown(sub.cancel);

        // Fire both writes concurrently like fast Tier-1 replies do.
        await Future.wait([
          repo.appendMessage(
            profileId: 'p_ammi',
            thread: thread,
            message: userMsg,
          ),
          repo.appendMessage(
            profileId: 'p_ammi',
            thread: thread,
            message: aiMsg,
          ),
        ]);

        final storedThreads = repo.getLocalThreads('p_ammi');
        expect(storedThreads, hasLength(1));
        expect(storedThreads.single.createdAt, 1000);
        expect(storedThreads.single.messageCount, 2);
        expect(
          storedThreads.single.preview,
          contains('Fasting sugar of 140 mg/dL'),
        );

        final storedMessages = repo.getLocalMessages('p_ammi', 'thread_01');
        expect(storedMessages.map((m) => m.id).toList(), ['u_1', 'm_1']);

        // Add second newer thread and confirm descending updatedAt sort.
        final thread2 = ChatThread(
          id: 'thread_02',
          profileId: 'p_ammi',
          title: 'BP check',
          createdAt: 2000,
          updatedAt: 2000,
        );
        await repo.appendMessage(
          profileId: 'p_ammi',
          thread: thread2,
          message: const AssistantMessage(
            id: 'u_2',
            role: 'user',
            text: 'What is normal blood pressure?',
            timestamp: 2005,
          ),
        );

        expect(
          repo.getLocalThreads('p_ammi').map((t) => t.id).toList(),
          ['thread_02', 'thread_01'],
        );

        // Delete one thread.
        await repo.deleteThread('p_ammi', 'thread_02');
        expect(repo.getLocalThreads('p_ammi').map((t) => t.id), ['thread_01']);
        expect(repo.getLocalMessages('p_ammi', 'thread_02'), isEmpty);

        // Clear all history.
        await repo.clearAllHistory(profileIds: ['p_ammi']);
        expect(repo.getLocalThreads('p_ammi'), isEmpty);
        expect(repo.getLocalMessages('p_ammi', 'thread_01'), isEmpty);
        expect(streamedCounts, contains(1));
      },
    );
  });

  group('AssistantScreen ChatGPT-style Drawer & 3-icon composer UI', () {
    testWidgets(
      'saves conversation, starts new chat, resumes old chat, and deletes from ChatGPT Drawer',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final router = _FakeRouter();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              familyProfilesProvider.overrideWith(_TestProfiles.new),
              aiAgentRouterProvider.overrideWithValue(router),
              connectivityOnlineProvider.overrideWith(
                (ref) => Stream.value(true),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const AssistantScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Verify clean 3-icon composer: hint is "Ask Hecwa", Voice shown before typing, no "Check my understanding"
        expect(find.text('Ask Hecwa'), findsOneWidget);
        expect(find.byTooltip('Go live'), findsOneWidget);
        expect(find.byIcon(LucideIcons.send), findsNothing);
        expect(find.text('Check my understanding'), findsNothing);

        // 1. Type a health question — Voice icon morphs dynamically into Send icon!
        await tester.enterText(
          find.byType(TextField),
          'Explain metformin timing',
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(LucideIcons.send), findsOneWidget);

        await tester.tap(find.byIcon(LucideIcons.send));
        await tester.pumpAndSettle();

        expect(
          find.text('Reply 1 for: Explain metformin timing'),
          findsOneWidget,
        );

        // 2. Open minimal titles-only Drawer and verify saved thread appears cleanly.
        await tester.tap(find.byTooltip('Chat menu'));
        await tester.pumpAndSettle();

        expect(find.text('Explain metformin timing'), findsWidgets);
        expect(find.textContaining('2 messages'), findsNothing);
        expect(find.text('AI Engine & Language'), findsNothing);

        // 3. Tap "New chat" inside drawer to return to empty home.
        await tester.tap(find.text('New chat'));
        await tester.pumpAndSettle();
        expect(
          find.text('Reply 1 for: Explain metformin timing'),
          findsNothing,
        );

        // 4. Re-open Drawer and tap the saved thread to resume it!
        await tester.tap(find.byTooltip('Chat menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Explain metformin timing').last);
        await tester.pumpAndSettle();

        expect(
          find.text('Reply 1 for: Explain metformin timing'),
          findsOneWidget,
        );

        // 5. Open Drawer and delete the saved thread.
        await tester.tap(find.byTooltip('Chat menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Delete chat'));
        await tester.pumpAndSettle();

        expect(find.text('No saved chats yet'), findsOneWidget);
      },
    );
  });
}
