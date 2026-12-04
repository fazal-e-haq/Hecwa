import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/live_health_session.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/features/assistant/presentation/live_caption_direction.dart';

void main() {
  test('live allows selected-profile overview and public search, not model writes', () {
    expect(canExecuteLiveHealthTool(liveHealthOverviewTool), isTrue);
    expect(canExecuteLiveHealthTool(livePublicHealthSearchTool), isTrue);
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
    expect(prompt, contains('Never invent web results'));
    expect(prompt, contains('call $livePublicHealthSearchTool'));
    expect(prompt, contains('For Roman Urdu speak natural Urdu'));
    expect(prompt, contains('Call $liveHealthOverviewTool'));
  });

  test('live overview preserves dated readings for the selected member', () {
    final date = DateTime(2026, 6, 1, 14, 30);
    VitalRecord bp(String member, DateTime taken, double value) => VitalRecord(
      id: '$member-$value',
      profileId: member,
      type: 'bp',
      value: value,
      secondaryValue: 78,
      unit: 'mmHg',
      source: 'manual',
      takenAt: taken.millisecondsSinceEpoch,
      updatedAt: 0,
    );

    expect(
      latestLiveVitals([
        bp('self', date, 118),
        bp('self', date.subtract(const Duration(days: 1)), 120),
        bp('other', date.add(const Duration(days: 1)), 130),
      ], 'self'),
      {
        'bp': {
          'value': 118,
          'secondaryValue': 78,
          'unit': 'mmHg',
          'localDateTime': date.toIso8601String(),
        },
      },
    );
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
