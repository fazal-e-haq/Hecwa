import 'dart:async';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/ai_agent_router.dart';
import 'package:hecwa/core/ai/assistant_models.dart';
import 'package:hecwa/core/ai/live_health_session.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/services/voice_service.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/core/widgets/hecwa_ai_orb.dart';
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
  FamilyProfile? lastProfile;
  List<AssistantMessage>? lastHistory;
  @override
  Future<AssistantMessage> sendMessage({
    required String message,
    required FamilyProfile profile,
    required String languageCode,
    required List<AssistantMessage> history,
    required bool isOnline,
    String cityFallback = 'Islamabad Pakistan',
  }) {
    sent.add(message);
    lastProfile = profile;
    lastHistory = history;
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
  final greetings = <bool>[];
  @override
  void Function(String state)? onState;
  @override
  Future<Map<String, Object?>> Function(
    String toolName,
    Map<String, Object?> args,
  )?
  onToolCall;
  @override
  Future<void> start(
    String language, {
    String? patientContext,
    bool greetOnConnect = false,
    String openingGreeting = 'Hello, how are you?',
  }) {
    starts++;
    greetings.add(greetOnConnect);
    return connected.future;
  }

  @override
  Future<void> close() async {
    closes++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Live Talk public search sends only a general topic and shows sources',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final call = _Call();
      final search = _Chat();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            familyProfilesProvider.overrideWith(_Profiles.new),
            connectivityOnlineProvider.overrideWith(
              (ref) => Stream.value(true),
            ),
            aiAgentRouterProvider.overrideWithValue(search),
            liveHealthSessionFactoryProvider.overrideWithValue(
              ({required onCaption, required onEnded, required onLevel}) =>
                  call,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const LiveTalkScreen(),
          ),
        ),
      );
      await tester.pump();
      expect(call.starts, 1);
      expect(call.greetings, [true]);
      expect(find.text('Ready to talk'), findsNothing);
      call.connected.complete();
      await tester.pump();
      expect(find.text('No web search'), findsNothing);

      final response = call.onToolCall!(livePublicHealthSearchTool, {
        'query': 'WHO dengue prevention',
      });
      await tester.pump();
      expect(find.text('I’m searching…'), findsOneWidget);
      expect(search.sent, ['search WHO dengue prevention']);
      expect(search.lastProfile?.id, AiAgentRouter.generalChat.id);
      expect(search.lastHistory, isEmpty);
      search.reply.complete(
        AssistantMessage(
          id: 'source',
          role: 'model',
          text: 'Remove standing water.',
          timestamp: 1,
          searchStatus: AssistantSearchStatus.grounded,
          searchSources: AssistantSource.parseList([
            {
              'title': 'WHO dengue guidance',
              'url': 'https://www.who.int/news-room/fact-sheets/detail/dengue-and-severe-dengue',
            },
          ]),
        ),
      );
      expect((await response)['ok'], isTrue);
      await tester.pump();
      expect(find.text('WHO dengue guidance'), findsOneWidget);
      expect(find.text('I found trusted sources'), findsOneWidget);
    },
  );

  testWidgets('spoken AI captions stay on one line and follow the latest word', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final call = _Call();
    late void Function(String, bool, bool) caption;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          familyProfilesProvider.overrideWith(_Profiles.new),
          connectivityOnlineProvider.overrideWith((ref) => Stream.value(true)),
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
    call.connected.complete();
    await tester.pump();
    call.onState?.call('Hecwa is speaking…');
    caption('The heart pumps', false, true);
    await tester.pump();
    final rich = tester.widget<RichText>(
      find.byKey(const Key('live-ai-caption')),
    );
    expect(rich.maxLines, 1);
    final lastWord = (rich.text as TextSpan).children!.last as TextSpan;
    expect(lastWord.text, 'pumps');
    expect(lastWord.style?.fontWeight, FontWeight.w700);
    caption(
      ' blood through the body and supplies oxygen to every organ. '
      'Each beat moves blood through vessels so cells receive what they need.',
      false,
      false,
    );
    await tester.pump();
    await tester.pumpAndSettle();
    final scroll = tester.widget<SingleChildScrollView>(
      find.byKey(const Key('live-ai-caption-scroll')),
    );
    expect(scroll.controller?.position.maxScrollExtent, greaterThan(0));
    expect(scroll.controller?.offset, greaterThan(0));
  });

  testWidgets('chat labels a requested web lookup only after routing it', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final chat = _Chat();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          familyProfilesProvider.overrideWith(_Profiles.new),
          connectivityOnlineProvider.overrideWith((ref) => Stream.value(true)),
          aiAgentRouterProvider.overrideWithValue(chat),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AssistantScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'search dengue prevention');
    await tester.pump();
    await tester.tap(find.byIcon(LucideIcons.send));
    await tester.pump();
    expect(chat.sent, ['search dengue prevention']);
    expect(find.text('Searching public health sources…'), findsOneWidget);
    chat.reply.complete(
      AssistantMessage(
        id: 'lookup',
        role: 'model',
        text: 'Remove standing water.',
        timestamp: 1,
        searchStatus: AssistantSearchStatus.grounded,
        searchSources: AssistantSource.parseList([
          {
            'title': 'WHO dengue guidance',
            'url': 'https://www.who.int/news-room/fact-sheets/detail/dengue-and-severe-dengue',
          },
        ]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Web sources verified'), findsOneWidget);
    expect(find.text('No web search'), findsNothing);
  });

  test(
    'health vocabulary in several languages and explicit unrelated requests',
    () {
      for (final input in [
        'serum label',
        'ibuprofen tablets',
        'نسخہ',
        'रिपोर्ट',
        'روغتیا',
        'How do mitochondria make ATP?',
        'Explain the anatomy of a neuron',
        'What does a clinical microbiologist do?',
      ]) {
        expect(HealthTopicGuard.mentionsHealth(input), isTrue, reason: input);
        expect(
          HealthTopicGuard.isClearlyOffTopic(input),
          isFalse,
          reason: input,
        );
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

  test(
    'device speech reads the end of a long answer and returns to idle',
    () async {
      const channel = MethodChannel('flutter_tts');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final clips = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'speak') {
          final args = call.arguments;
          clips.add((args is Map ? args['text'] : args) as String);
        }
        return 1;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final text = '${'This is a sentence. ' * 100}Final instruction.';
      await container
          .read(voiceServiceProvider.notifier)
          .toggleSpeak(
            id: 'long',
            text: text,
            languageCode: 'en',
            preferOffline: true,
          );
      expect(clips.length, greaterThan(1));
      expect(clips.join(' '), text);
      expect(container.read(voiceServiceProvider).status, VoiceStatus.idle);
    },
  );

  testWidgets('hands-free uses final words once and the mic works again', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final chat = _Chat(), speech = _Dictation();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          activeProfileProvider.overrideWithValue(null),
          assistantDictationProvider.overrideWithValue(speech),
          aiAgentRouterProvider.overrideWithValue(chat),
          connectivityOnlineProvider.overrideWith((ref) => Stream.value(true)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AssistantScreen(autoListen: true),
        ),
      ),
    );
    await tester.pump();
    speech.words('What is a CB', ResultType.partial);
    speech.statusListenerFn!('notListening');
    await tester.pump();
    expect(chat.sent, isEmpty);
    speech.words('What is a CBC?', ResultType.finalResult);
    speech.words('late words', ResultType.finalResult);
    await tester.pump();
    expect(chat.sent, ['What is a CBC?']);
    final controller = tester
        .widget<TextField>(find.byType(TextField))
        .controller!;
    expect(controller.text, isEmpty);
    await tester.enterText(find.byType(TextField), 'What about');
    await tester.tap(find.byTooltip('Voice Input'));
    await tester.pump();
    speech.words('the results?', ResultType.finalResult);
    chat.reply.complete(
      const AssistantMessage(
        id: 'answer',
        role: 'model',
        text: 'Complete blood count.',
        timestamp: 1,
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.text, 'What about the results?');
    expect(find.text('Complete blood count.'), findsOneWidget);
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
        await tester.pump();
        expect(find.text('A complete blood count.'), findsNothing);
        await tester.pumpAndSettle();
        expect(controller.text, 'My next question');
        expect(find.text('A complete blood count.'), findsOneWidget);
        expect(find.text('No web search'), findsOneWidget);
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
        expect(call.starts, 1);
        expect(call.greetings, [true]);
        expect(find.byType(LiveCameraView), findsNothing);
        expect(find.byType(HecwaLivePillOrb), findsNothing);
        expect(find.byType(HecwaPixelOrb), findsOneWidget);
        expect(find.bySemanticsLabel('Start conversation'), findsNothing);
        // A system permission sheet changes focus without hiding the app.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        expect(call.closes, 0);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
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
        expect(find.bySemanticsLabel('Start conversation'), findsOneWidget);
      },
    );
  }
}
