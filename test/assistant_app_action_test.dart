import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/assistant_app_action.dart';
import 'package:hecwa/core/ai/assistant_models.dart';
import 'package:hecwa/core/ai/assistant_reading_review.dart';

void main() {
  test('model can only suggest declared in-app entry points', () {
    for (final value in [
      'https://example.invalid',
      '/profile/member/random',
      'deleteMember',
    ]) {
      expect(
        AssistantAppAction.fromModel({
          'kind': value,
        }, currentUserMessage: 'Open settings'),
        isNull,
      );
    }
    expect(
      AssistantAppAction.fromModel({
        'kind': 'settings',
        'route': 'https://example.invalid',
      }, currentUserMessage: 'Open settings')?.kind,
      AssistantAppActionKind.settings,
    );
  });

  test('tracker can prefill only a literal non-ambiguous label, not generated fields', () {
    const question = 'Add Vitamin C serum to my tracker';
    expect(
      AssistantAppAction.fromModel({
        'kind': 'addTrackerItem',
        'itemName': 'Vitamin C serum',
        'dose': '8 drops',
      }, currentUserMessage: question)?.itemName,
      'Vitamin C serum',
    );
    expect(
      AssistantAppAction.fromModel({
        'kind': 'addTrackerItem',
        'itemName': 'Insulin',
      }, currentUserMessage: question)?.itemName,
      isNull,
    );
    expect(
      AssistantAppAction.fromModel({
        'kind': 'addTrackerItem',
        'itemName': 'it',
      }, currentUserMessage: 'Add it')?.itemName,
      isNull,
    );
  });

  test('local navigation is literal and does not consume clinical or external requests', () {
    expect(
      AssistantAppAction.quickNavigation('Please open my tracker.')?.kind,
      AssistantAppActionKind.tracker,
    );
    expect(
      AssistantAppAction.quickNavigation('رپورٹس دکھاؤ')?.kind,
      AssistantAppActionKind.reports,
    );
    expect(
      AssistantAppAction.quickNavigation('Scan my report')?.kind,
      AssistantAppActionKind.importReport,
    );
    expect(
      AssistantAppAction.quickNavigation('Show me chest pain reports?'),
      isNull,
    );
    expect(
      AssistantAppAction.quickNavigation('Do not open my tracker'),
      isNull,
    );
    expect(AssistantAppAction.quickNavigation('Open a browser'), isNull);
  });
  test('an older backend cannot supply missing vitals or change history', () {
    const draft = VitalLoggedSummary(
      type: 'bp',
      value: 129,
      secondaryValue: 83,
      unit: 'mmHg',
      deltaNote: '',
      isConcerning: false,
    );
    expect(
      matchesExplicitAssistantReading('میرا بلڈ پریشر ۱۲۹/۸۳', draft),
      isTrue,
    );
    expect(matchesExplicitAssistantReading('My BP is 129', draft), isFalse);
    expect(
      matchesExplicitAssistantReading('My BP was 129/83 yesterday', draft),
      isFalse,
    );
    expect(
      matchesExplicitAssistantReading('Is BP 129/83 concerning?', draft),
      isFalse,
    );
  });
}
