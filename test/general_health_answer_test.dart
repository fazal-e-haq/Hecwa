import 'dart:async';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/general_health_answer.dart';

void main() {
  test('ordinary questions retry but actions and public listings do not', () {
    expect(isGeneralHealthFallbackAllowed('Hi!'), isTrue);
    expect(isGeneralHealthFallbackAllowed('What is sleep hygiene?'), isTrue);
    for (final text in [
      'Look up ORS in Pakistan',
      'Remove this family member',
      'Update my blood pressure',
      'Log my reading',
      'What clinics are open now?',
      'میرا ریکارڈ حذف کرو',
    ]) {
      expect(isGeneralHealthFallbackAllowed(text), isFalse, reason: text);
    }
  });

  test('failure categories never echo provider text', () {
    expect(
      generalHealthFailureCode(TimeoutException('private query')),
      'timeout',
    );
    expect(
      generalHealthFailureCode(ServerException('403 App Check token invalid')),
      'app_check_rejected',
    );
    expect(
      generalHealthFailureCode(ServerException('403 private')),
      'access_rejected',
    );
    expect(
      generalHealthFailureCode(ServiceApiNotEnabled('private-project')),
      'api_not_enabled',
    );
    expect(generalHealthFailureCode(QuotaExceeded('private limit')), 'quota');
    expect(generalHealthFailureCode(StateError('private payload')), 'unknown');
  });
}
