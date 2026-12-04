import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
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
}
