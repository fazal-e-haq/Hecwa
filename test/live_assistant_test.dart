import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/ai_agent_router.dart';
import 'package:hecwa/core/ai/assistant_models.dart';
import 'package:hecwa/core/ai/live_health_session.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/features/assistant/presentation/assistant_screen.dart';
import 'package:hecwa/features/assistant/presentation/live_camera_view.dart';
import 'package:hecwa/features/assistant/presentation/live_talk_screen.dart';
import 'package:hecwa/features/assistant/presentation/voice_waveform.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

const _profile = FamilyProfile(
  id: 'me',
  name: 'Sam',
  relation: 'Self',
  age: 30,
  gender: '',
  preferredLanguage: 'en',
  updatedAt: 0,
);

class _Profiles extends FamilyProfilesNotifier {
  @override
  Future<List<FamilyProfile>> build() async => [_profile];
}

class _Chat extends Fake implements AiAgentRouter {
  final reply = Completer<AssistantMessage>();
  final sent = <String>[];
  @override
  Future<AssistantMessage> sendMessage({
    required String message,
    required FamilyProfile profile,
    required String languageCode,
    required List<AssistantMessage> history,
    required bool isOnline,
    Future<bool> Function(String title, String details)? confirmChange,
    String cityFallback = 'Islamabad Pakistan',
  }) {
    sent.add(message);
    return reply.future;
  }
}

class _Dictation extends Fake implements SpeechToText {
  SpeechResultListener? result;
  SpeechErrorListener? errorListenerFn;
  SpeechStatusListener? statusListenerFn;
  final listenOnDeviceCalls = <bool>[];
  bool cancelled = false;
  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #initialize) return Future.value(true);
    if (call.memberName == #listen) {
      result = call.namedArguments[#onResult] as SpeechResultListener?;
      final options =
          call.namedArguments[#listenOptions] as SpeechListenOptions?;
      listenOnDeviceCalls.add(options?.onDevice ?? false);
      return Future<void>.value();
    }
    if (call.memberName == #stop) return Future<void>.value();
    if (call.memberName == #cancel) {
      cancelled = true;
      return Future<void>.value();
    }
    if (call.memberName == const Symbol('errorListener=')) {
      errorListenerFn = call.positionalArguments.first as SpeechErrorListener?;
      return null;
    }
    if (call.memberName == const Symbol('statusListener=')) {
      statusListenerFn =
          call.positionalArguments.first as SpeechStatusListener?;
      return null;
    }
    if (call.isSetter) return null;
    return super.noSuchMethod(call);
  }

  void words(String words, ResultType type) => result!(
    SpeechRecognitionResult([
      SpeechRecognitionWords(words, null, 1),
    ], type.value),
  );

  void emitError(String errorMsg, {bool permanent = false}) =>
      errorListenerFn?.call(SpeechRecognitionError(errorMsg, permanent));
}

class _Call extends Fake implements LiveHealthSession {
  final connected = Completer<void>();
  int starts = 0, closes = 0;
  @override
  void Function(String state)? onState;
  @override
  Future<Map<String, Object?>> Function(
    String toolName,
    Map<String, Object?> args,
  )?
  onToolCall;
  @override
  Future<void> start(String language, {String? patientContext}) {
    starts++;
    return connected.future;
  }

  @override
  Future<void> close() async {
    closes++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'health vocabulary in several languages and explicit unrelated requests',
    () {
      for (final input in [
        'serum label',
        'ibuprofen tablets',
        'نسخہ',
        'रिपोर्ट',
        'روغتیا',
      ]) {
        expect(HealthTopicGuard.mentionsHealth(input), isTrue, reason: input);
      }
      expect(
        HealthTopicGuard.isClearlyOffTopic('Write a poem about my doctor'),
        isTrue,
      );
      expect(
        HealthTopicGuard.isClearlyOffTopic(
          'I injured my wrist playing cricket',
        ),
        isFalse,
      );
    },
  );

  test('LiveAudioEchoGate suppresses mic echo for full queued playback + tail, respects speaker mute, and auto-recovers if turnComplete is missed', () {
    final gate = LiveAudioEchoGate(
      releaseTailMs: 500,
      turnStallTimeoutMs: 2000,
    );

    // Initially open so user can speak right away.
    expect(gate.shouldSuppressMic(0), isFalse);

    // Server streams 2 seconds of 24kHz PCM16 audio (96,000 bytes) in 2 fast chunks
    // arriving within 200ms over the WebSocket.
    gate.onAiAudioChunk(48000, 1000); // 1000ms queued -> ends at 2000ms
    gate.onAiAudioChunk(48000, 1200); // +1000ms queued -> ends at 3000ms
    gate.onAiTurnComplete(1250);

    // Mic stays gated while speaker finishes playing (up to 3000 + 500 = 3500ms).
    expect(gate.shouldSuppressMic(1300), isTrue);
    expect(gate.shouldSuppressMic(2900), isTrue);
    expect(gate.shouldSuppressMic(3400), isTrue);

    // Muting the speaker immediately reopens the mic (zero echo possible).
    expect(gate.shouldSuppressMic(2000, speakerMuted: true), isFalse);

    // Once playback + acoustic tail completes, mic automatically reopens.
    expect(gate.shouldSuppressMic(3500), isFalse);

    // Watchdog: even if server drops `turnComplete`, mic reopens after stall timeout.
    gate.onAiAudioChunk(4800, 4000); // 100ms audio -> ends at 4100ms
    expect(gate.shouldSuppressMic(4800), isTrue);
    expect(gate.shouldSuppressMic(6000), isFalse);

    // Interruption/reset opens mic immediately.
    gate.onAiAudioChunk(48000, 7000);
    expect(gate.shouldSuppressMic(7100), isTrue);
    gate.reset();
    expect(gate.shouldSuppressMic(7100), isFalse);
  });

  for (final dictate in [false, true]) {
    testWidgets(
      'sending a ${dictate ? "dictated" : "typed"} question clears immediately and preserves the next draft',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final chat = _Chat(), speech = _Dictation();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              familyProfilesProvider.overrideWith(_Profiles.new),
              assistantDictationProvider.overrideWithValue(speech),
              aiAgentRouterProvider.overrideWithValue(chat),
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
        final field = find.byType(TextField);
        if (dictate) {
          await tester.tap(find.byTooltip('Voice Input'));
          await tester.pump();
          speech.words('What is a CBC?', ResultType.partial);
          await tester.pump();
          expect(find.byType(VoiceWaveform), findsOneWidget);
        } else {
          await tester.enterText(field, 'What is a CBC?');
          await tester.pump();
        }
        await tester.tap(find.byIcon(LucideIcons.send));
        await tester.pump(const Duration(milliseconds: 150));
        final controller = tester.widget<TextField>(field).controller!;
        expect(controller.text, isEmpty);
        expect(chat.sent, ['What is a CBC?']);
        if (dictate) {
          expect(speech.cancelled, isTrue);
          speech.words('late recognition', ResultType.finalResult);
          expect(controller.text, isEmpty);
          expect(find.byType(VoiceWaveform), findsNothing);
        }
        await tester.enterText(field, 'My next question');
        chat.reply.complete(
          AssistantMessage(
            id: 'reply',
            role: 'model',
            text: 'A complete blood count.',
            timestamp: 1,
          ),
        );
        await tester.pumpAndSettle();
        expect(controller.text, 'My next question');
        expect(find.text('A complete blood count.'), findsOneWidget);
      },
    );
  }

  for (final stopWhileConnecting in [false, true]) {
    testWidgets(
      'live conversation releases media on ${stopWhileConnecting ? "cancel during connection" : "backgrounding"}',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final call = _Call();
        late void Function(String, bool, bool) caption;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              familyProfilesProvider.overrideWith(_Profiles.new),
              connectivityOnlineProvider.overrideWith(
                (ref) => Stream.value(true),
              ),
              liveHealthSessionFactoryProvider.overrideWithValue(({
                required onCaption,
                required onEnded,
                required onLevel,
              }) {
                caption = onCaption;
                return call;
              }),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const LiveTalkScreen(),
            ),
          ),
        );
        await tester.pump();
        expect(call.starts, 0);
        expect(find.byType(LiveCameraView), findsNothing);
        final start = find.bySemanticsLabel('Start conversation');
        expect(find.text('Start conversation'), findsNothing);
        await tester.ensureVisible(start);
        await tester.tap(start);
        await tester.pump();
        expect(call.starts, 1);
        if (stopWhileConnecting) {
          await tester.tap(find.bySemanticsLabel('Cancel connection'));
          await tester.pump();
          call.connected.complete();
        } else {
          call.connected.complete();
          await tester.pump();
          caption('Read the', true, true);
          caption(' label', true, false);
          await tester.pump();
          expect(find.text('Read the label'), findsOneWidget);
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
          await tester.pump();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        }
        await tester.pumpAndSettle();
        expect(call.closes, 1);
        caption('stale', false, true);
        await tester.pump();
        expect(find.text('stale'), findsNothing);
        expect(start, findsOneWidget);
      },
    );
  }
}
