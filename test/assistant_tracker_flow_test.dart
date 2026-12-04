import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/services/hecwa_sync_service.dart';
import 'package:hecwa/core/services/notification_service.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/features/tracker/presentation/tracker_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hecwa/features/tracker/presentation/assistant_tracker_flow.dart';

void main() {
  test('tracker action only carries an explicit user-supplied label', () {
    final request = AssistantTrackerFlow.requestFor(
      'Okay, set it to the tracker',
      previousUserMessages: ['Search for syrup Samplebrand in Pakistan'],
    );
    expect(request?.suggestedLabel, 'Samplebrand');
    expect(
      AssistantTrackerFlow.requestFor(
        'Add medicine name: Samplebrand to my tracker',
      )?.suggestedLabel,
      'Samplebrand',
    );
    expect(
      AssistantTrackerFlow.requestFor('Add Samplebrand to my tracker')
          ?.suggestedLabel,
      'Samplebrand',
    );
    expect(
      AssistantTrackerFlow.requestFor('ise tracker mein add karo'),
      isNotNull,
    );
    expect(AssistantTrackerFlow.requestFor('Add fruit to tracker'), isNull);
    expect(
      AssistantTrackerFlow.requestFor('Add serum Samplebrand to health Tracker')
          ?.suggestedLabel,
      'Samplebrand',
    );
    expect(
      AssistantTrackerFlow.requestFor(
        'Set it to Tracker',
        previousUserMessages: ['Search for serum Samplebrand in Pakistan'],
      )?.suggestedLabel,
      'Samplebrand',
    );
    expect(
      AssistantTrackerFlow.requestFor('How do I use the tracker?'),
      isNull,
    );
  });

  test('ambiguous product context cannot prefill a medication', () {
    final request = AssistantTrackerFlow.requestFor(
      'Set it to my tracker',
      previousUserMessages: ['Medicine name: Samplebrand', 'Label: Otherbrand'],
    );
    expect(request, isNotNull);
    expect(request?.suggestedLabel, isNull);
    final unknown = AssistantTrackerFlow.requestFor('Set it to my tracker');
    expect(unknown, isNotNull);
    expect(unknown?.suggestedLabel, isNull);
    final newUnclear = AssistantTrackerFlow.requestFor(
      'Add something different with my other medication to Tracker',
      previousUserMessages: ['Medicine name: Samplebrand'],
    );
    expect(newUnclear?.suggestedLabel, isNull);
    expect(
      AssistantTrackerFlow.requestFor('Add serum Samplebrand to Tracker')
          ?.suggestedForm,
      'serum',
    );
  });

  testWidgets(
    'review does not allow saving with missing fields, and cancellation makes no write',
    (tester) async {
      const profile = FamilyProfile(
        id: 'test_a',
        name: 'Test Family Member',
        relation: 'Self',
        age: 30,
        gender: '',
        preferredLanguage: 'en',
        updatedAt: 1,
      );
      bool? saved;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    saved = await AssistantTrackerFlow.open(
                      context,
                      profile: profile,
                      request: const AssistantTrackerRequest(
                        suggestedLabel: 'Samplebrand',
                      ),
                    );
                  },
                  child: const Text('Open review'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open review'));
      await tester.pumpAndSettle();
      expect(find.text('For Test Family Member'), findsOneWidget);
      expect(find.text('Samplebrand'), findsOneWidget);
      await tester.tap(find.text('Review schedule'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm & save'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(saved, isFalse);
    },
  );

  testWidgets(
    'confirmed serum keeps the supplied form without inventing a dose',
    (tester) async {
      const profile = FamilyProfile(
        id: 'test_a',
        name: 'Test Family Member',
        relation: 'Self',
        age: 30,
        gender: '',
        preferredLanguage: 'en',
        updatedAt: 1,
      );
      final sync = _RecordingSync();
      final notifications = _RecordingNotifications();
      bool? saved;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeProfileProvider.overrideWith((ref) => profile),
            syncServiceProvider.overrideWithValue(sync),
            notificationServiceProvider.overrideWithValue(notifications),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    saved = await AssistantTrackerFlow.open(
                      context,
                      profile: profile,
                      request: const AssistantTrackerRequest(
                        suggestedLabel: 'Sample Serum',
                        suggestedForm: 'serum',
                      ),
                    );
                  },
                  child: const Text('Open review'),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> tapVisible(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tapVisible(find.text('Open review'));
      expect(find.text('Sample Serum'), findsOneWidget);
      expect(find.text('Serum'), findsOneWidget);
      await tapVisible(find.text('Meal instruction'));
      await tapVisible(find.text('No instruction / not applicable').last);
      await tapVisible(find.text('Add time'));
      await tapVisible(find.text('OK'));
      await tapVisible(find.text('These are ongoing daily reminders'));
      await tapVisible(find.text('Review schedule'));
      expect(find.textContaining('Item: Sample Serum'), findsOneWidget);
      expect(sync.saved, isEmpty);
      expect(notifications.requests, 0);
      await tapVisible(find.text('Confirm & save'));
      expect(saved, isTrue);
      expect(sync.saved.single.profileId, profile.id);
      expect(sync.saved.single.form, 'serum');
      expect(sync.saved.single.doseCode, isEmpty);
      expect(sync.saved.single.strength, isEmpty);
      expect(sync.saved.single.times, hasLength(1));
      expect(notifications.requests, 1);
    },
  );
  testWidgets('Tracker empty state opens the shared add-item editor', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'hecwa_lang': 'en'});
    final preferences = await SharedPreferences.getInstance();
    const profile = FamilyProfile(
      id: 'test_a',
      name: 'Test Family Member',
      relation: 'Self',
      age: 30,
      gender: '',
      preferredLanguage: 'en',
      updatedAt: 1,
    );
    final sync = _RecordingSync();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(preferences),
          activeProfileProvider.overrideWith((ref) => profile),
          activeProfileMedicationsProvider.overrideWith((ref) async => []),
          activeProfileDoseLogsProvider.overrideWith((ref) async => []),
          syncServiceProvider.overrideWithValue(sync),
          notificationServiceProvider.overrideWithValue(
            _RecordingNotifications(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const TrackerScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add item'));
    await tester.pumpAndSettle();
    expect(find.text('Add to Tracker'), findsOneWidget);
    expect(find.text('Item form'), findsOneWidget);
    expect(sync.saved, isEmpty);
  });
}

class _RecordingSync implements HecwaSyncService {
  final saved = <MedicationRecord>[];

  @override
  Future<void> saveMedication(
    MedicationRecord med, {
    String? profileName,
    bool scheduleReminders = true,
  }) async => saved.add(med);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingNotifications implements HecwaNotificationService {
  var requests = 0;

  @override
  bool get isSupportedPlatform => false;

  @override
  Future<void> requestPermissionsIfNeeded() async {
    requests++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
