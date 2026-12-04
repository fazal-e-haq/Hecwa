import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/live_health_session.dart';
import 'package:hecwa/features/assistant/presentation/live_caption_direction.dart';

void main() {
  test('live allows only selected-profile overview, not model writes', () {
    expect(canExecuteLiveHealthTool(liveHealthOverviewTool), isTrue);
    for (final tool in [
      'add_medication_reminder',
      'mark_dose_status',
      'log_vital_reading',
      'update_profile_health_info',
      'save_or_recall_health_memory',
      'delete_family_member',
      'suggest_foods_for_profile',
      'add_recommended_food',
      'check_and_suggest_otc',
      'public_health_search',
    ]) {
      expect(canExecuteLiveHealthTool(tool), isFalse, reason: tool);
    }
  });

  test('live prompt gives narrow camera and number clarification rules', () {
    final prompt = healthConversationInstructions('Roman Urdu');
    expect(prompt, contains('Punjabi (Shahmukhi), Sindhi'));
    expect(prompt, contains('never supply the missing value'));
    expect(prompt, contains('blurred or incomplete label'));
    expect(prompt, contains('do not claim to have searched'));
  });

  test(
    'captions respect actual script, including mixed brand names and units',
    () {
      for (final transcript in [
        'یہ شربت Panadol ہے',
        'دا د درملو نوم دی',
        'اِس بوتل تے کی لکھیا اے؟',
        'ھي دوا ڪھڙي آھي؟',
      ]) {
        expect(
          liveCaptionDirection(transcript, fallback: TextDirection.ltr),
          TextDirection.rtl,
          reason: transcript,
        );
      }
      expect(
        liveCaptionDirection(
          'Is par 500 mg likha hai',
          fallback: TextDirection.rtl,
        ),
        TextDirection.ltr,
      );
      expect(
        liveCaptionDirection('120/80', fallback: TextDirection.rtl),
        TextDirection.rtl,
      );
    },
  );
}
