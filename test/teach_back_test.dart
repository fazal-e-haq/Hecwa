import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hecwa/core/ai/teach_back.dart';
import 'package:hecwa/core/localization/hecwa_l10n.dart';
import 'package:hecwa/core/models/hecwa_models.dart';
import 'package:hecwa/core/state/app_providers.dart';
import 'package:hecwa/core/theme/app_theme.dart';
import 'package:hecwa/features/assistant/presentation/assistant_screen.dart';
import 'package:hecwa/features/assistant/presentation/teach_back_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

class _Account extends Fake implements User {
  _Account(this.uid);
  @override
  final String uid;
}

class _Dictation extends Fake implements SpeechToText {
  SpeechResultListener? onWords;
  String? locale;
  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #initialize) return Future.value(true);
    if (call.memberName == #listen) {
      onWords = call.namedArguments[#onResult] as SpeechResultListener;
      locale =
          (call.namedArguments[#listenOptions] as SpeechListenOptions).localeId;
      return Future<void>.value();
    }
    if (call.memberName == #cancel || call.memberName == #stop) {
      return Future<void>.value();
    }
    if (call.isSetter) return null;
    return super.noSuchMethod(call);
  }
}

const _med = MedicationRecord(
  id: 'm1',
  profileId: 'p1',
  brand: 'Sample A',
  salt: '',
  strength: '',
  form: '',
  doseCode: 'OD',
  times: ['08:00'],
  withFood: 'anytime',
  startDate: 0,
  updatedAt: 0,
);
const _other = MedicationRecord(
  id: 'm2',
  profileId: 'p1',
  brand: 'Sample B',
  salt: '',
  strength: '',
  form: '',
  doseCode: 'BD',
  times: ['08:00', '20:00'],
  withFood: 'after_food',
  startDate: 0,
  updatedAt: 0,
);

Future<void> _show(
  WidgetTester tester,
  SharedPreferences prefs, {
  List<MedicationRecord> medicines = const [],
  String language = 'en',
  String account = 'alice',
  String profile = 'p1',
  String? medicineId,
  _Dictation? dictation,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        authStateProvider.overrideWith(
          (ref) => Stream.value(_Account(account)),
        ),
        sharedPrefsProvider.overrideWithValue(prefs),
        activeProfileProvider.overrideWithValue(
          FamilyProfile(
            id: profile,
            name: 'A',
            relation: 'Self',
            age: 26,
            gender: '',
            preferredLanguage: language,
            updatedAt: 0,
          ),
        ),
        activeProfileMedicationsProvider.overrideWith((ref) async => medicines),
        if (dictation != null)
          assistantDictationProvider.overrideWithValue(dictation),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: TeachBackScreen(profileId: profile, medicineId: medicineId),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('grades the requested day across all five profile languages and accepts natural answers', () {
    for (final lang in HecwaLanguage.values) {
      expect(
        timingIn(TeachBackPrompts(lang).example),
        TimingCheck.alternateDays,
        reason: lang.name,
      );
    }
    for (final reply in [
      "I'd take it on Wednesday morning.",
      'میں بدھ کو لوں گی',
      'budh ko',
      'बुधवार को',
      'د چهارشنبې په ورځ',
    ]) {
      expect(
        compareTiming(TimingCheck.alternateDays, reply),
        TeachBackResult.matches,
        reason: reply,
      );
    }
    expect(
      compareTiming(TimingCheck.alternateDays, 'منگل'),
      TeachBackResult.differs,
    );
    expect(
      compareTiming(TimingCheck.daily, 'Tuesday'),
      TeachBackResult.matches,
    );
    expect(
      compareTiming(TimingCheck.afterFood, 'I take it after I eat.'),
      TeachBackResult.matches,
    );
    expect(
      compareTiming(TimingCheck.withFood, 'before meals'),
      TeachBackResult.differs,
    );
  });
  test('separates times per day from quantity per dose', () {
    expect(timingIn('twice a day'), TimingCheck.twiceDaily);
    expect(
      compareTiming(TimingCheck.twiceDaily, 'two'),
      TeachBackResult.matches,
    );
    expect(
      compareTiming(TimingCheck.threeTimesDaily, 'دن میں دو بار'),
      TeachBackResult.differs,
    );
    expect(
      compareTiming(TimingCheck.twiceDaily, 'two tablets'),
      TeachBackResult.unclear,
    );
    expect(
      compareTiming(TimingCheck.afterFood, 'twice daily'),
      TeachBackResult.unclear,
    );
    expect(
      compareTiming(TimingCheck.afterFood, 'میں کھانے کے بعد لوں گی'),
      TeachBackResult.matches,
    );
    for (final lang in HecwaLanguage.values) {
      for (final timing in TimingCheck.values) {
        expect(
          TeachBackPrompts(lang).feedback(timing, TeachBackResult.differs),
          isNotEmpty,
        );
      }
    }
  });

  test('never approves ambiguity, guesses, other doses or complicated instructions', () {
    for (final phrase in [
      'PRN',
      'OD',
      'every other morning except Wednesday',
      'after food if needed',
      'every other day?',
    ]) {
      expect(timingIn(phrase), isNull, reason: phrase);
    }
    for (final reply in [
      'Not Wednesday',
      'Tuesday or Wednesday',
      'Wednesday?',
      'Wednesday and two pills',
      'take one tablet every other morning',
      'after eating',
    ]) {
      expect(
        compareTiming(TimingCheck.alternateDays, reply),
        TeachBackResult.unclear,
        reason: reply,
      );
    }
  });

  testWidgets(
    'Urdu practice reads the prompt, accepts dictation, explains a mix-up and supports retry',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final spoken = <String>[];
      final speech = _Dictation();
      const channel = MethodChannel('flutter_tts');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getLanguages') return ['ur-PK'];
        if (call.method == 'speak') {
          final args = call.arguments;
          spoken.add(args is String ? args : args['text'] as String);
        }
        return 1;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await _show(tester, prefs, language: 'ur', dictation: speech);
      await tester.tap(find.byType(Switch));
      await tester.tap(find.text('Start practice'));
      await tester.pumpAndSettle();
      expect(spoken.single, contains('ہر دوسری صبح'));
      expect(spoken.single, contains('پیر'));
      await tester.tap(find.byTooltip('Speak your answer'));
      await tester.pumpAndSettle();
      expect(speech.locale, 'ur-PK');
      speech.onWords!(
        SpeechRecognitionResult([
          const SpeechRecognitionWords('منگل', null, 1),
        ], ResultType.finalResult.value),
      );
      await tester.pump();
      await tester.tap(find.text('Check answer'));
      await tester.pumpAndSettle();
      expect(spoken.last, contains('بدھ'));
      expect(find.textContaining('منگل چھوڑ دیں'), findsOneWidget);
      expect(find.text('Save question for pharmacist'), findsNothing);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'بدھ');
      await tester.pump();
      await tester.tap(find.text('Check answer'));
      await tester.pumpAndSettle();
      expect(find.textContaining('آپ نے وقت صحیح سمجھا ہے'), findsOneWidget);
      expect(prefs.getKeys(), isEmpty);
    },
  );

  testWidgets(
    'confirmed wording from the selected medicine can be saved as a private pharmacist question',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await _show(tester, prefs, medicines: [_med, _other], medicineId: 'm2');
      expect(find.text('After food'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField),
        'Every other morning except on clinic days',
      );
      await tester.tap(find.text('I checked the wording · Start'));
      await tester.pumpAndSettle();
      expect(find.textContaining('can’t check this wording'), findsOneWidget);
      expect(find.text('Check answer'), findsNothing);
      await tester.tap(find.text('Save question for pharmacist'));
      await tester.pumpAndSettle();
      final key = prefs.getKeys().single;
      final note = prefs.getStringList(key)!.single;
      expect(note, contains('Sample B'));
      expect(note, contains('except on clinic days'));
      await _show(tester, prefs, account: 'bob', medicines: [_med]);
      expect(find.text(note), findsNothing);
      await _show(tester, prefs, profile: 'p2', medicines: [_med]);
      expect(find.text(note), findsNothing);
      await _show(tester, prefs, medicines: [_med]);
      await tester.drag(find.byType(ListView), const Offset(0, -280));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove question'));
      await tester.pumpAndSettle();
      expect(prefs.getStringList(key), isEmpty);
    },
  );
}
