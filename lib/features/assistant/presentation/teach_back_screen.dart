import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../../core/services/voice_service.dart' show speechLocale;
import '../../../core/ai/teach_back.dart';
import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_widgets.dart';
import 'assistant_screen.dart' show assistantDictationProvider;

class TeachBackScreen extends ConsumerWidget {
  const TeachBackScreen({super.key, this.medicineId, this.profileId});
  final String? medicineId;
  final String? profileId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(activeProfileProvider);
    final userId = ref.watch(authStateProvider).valueOrNull?.uid;
    final medicines = ref.watch(activeProfileMedicationsProvider);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
    final scope = userId == null || profile == null
        ? null
        : 'hecwa_pharmacist_questions_${jsonEncode([userId, profile.id])}';
    return Scaffold(
      appBar: const AppAppBar(
        title: 'Check my understanding',
        showBackButton: true,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: medicines.when(
              skipLoadingOnRefresh: false,
              data: (rows) => _MedicinePicker(
                key: ValueKey((
                  userId,
                  profile?.id,
                  profile?.preferredLanguage,
                )),
                medicines: rows
                    .where(
                      (m) =>
                          m.profileId == profile?.id &&
                          m.active &&
                          (m.endDate == null || m.endDate! >= today),
                    )
                    .toList(),
                language: HecwaLanguage.fromCode(profile?.preferredLanguage),
                scope: scope,
                initialMedicineId: profileId == profile?.id ? medicineId : null,
              ),
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const AppText('Couldn’t load your medicines.'),
                  AppButton.text(
                    onPressed: () =>
                        ref.invalidate(activeProfileMedicationsProvider),
                    label: 'Try again',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MedicinePicker extends ConsumerStatefulWidget {
  const _MedicinePicker({
    super.key,
    required this.medicines,
    required this.language,
    required this.scope,
    required this.initialMedicineId,
  });
  final List<MedicationRecord> medicines;
  final HecwaLanguage language;
  final String? scope;
  final String? initialMedicineId;
  @override
  ConsumerState<_MedicinePicker> createState() => _MedicinePickerState();
}

class _MedicinePickerState extends ConsumerState<_MedicinePicker> {
  late String? _selected = widget.initialMedicineId;
  bool _writing = false;

  Future<void> _saveQuestion(String question, {bool remove = false}) async {
    final key = widget.scope;
    if (key == null || _writing) return;
    final prefs = ref.read(sharedPrefsProvider);
    setState(() => _writing = true);
    try {
      final notes = [...?prefs.getStringList(key)];
      if (remove) {
        notes.remove(question);
      } else if (!notes.contains(question)) {
        notes.insert(0, question);
      }
      if (!await prefs.setStringList(key, notes)) {
        throw StateError('Write failed');
      }
      if (mounted && !remove) {
        AppSnackBar.success(context, 'Question saved for your pharmacist.');
      }
    } catch (_) {
      if (mounted) {
        AppSnackBar.error(
          context,
          'Couldn’t update this question. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final medicines = widget.medicines;
    final med = _selected == null
        ? medicines.firstOrNull
        : medicines.where((m) => m.id == _selected).firstOrNull;
    final notes = widget.scope == null
        ? const <String>[]
        : ref.watch(sharedPrefsProvider).getStringList(widget.scope!) ??
              const <String>[];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey(med?.id),
          initialValue: med?.id ?? '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Medicine'),
          items: [
            for (final item in medicines)
              DropdownMenuItem(
                value: item.id,
                child: AppText(
                  '${item.brand} ${item.strength}'.trim(),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            const DropdownMenuItem(
              value: '',
              child: AppText('Practice example'),
            ),
          ],
          onChanged: (id) => setState(() => _selected = id),
        ),
        const SizedBox(height: 20),
        _Exercise(
          key: ValueKey((
            med?.id,
            med?.doseCode,
            med?.withFood,
            med?.strength,
            med?.brand,
          )),
          med: med,
          language: widget.language,
          onSave: widget.scope == null || med == null || _writing
              ? null
              : _saveQuestion,
        ),
        if (notes.isNotEmpty) ...[
          const AppDivider(height: 36),
          const AppText(
            'Questions for my pharmacist',
            variant: AppTextVariant.titleMedium,
          ),
          const AppText('Saved on this device', variant: AppTextVariant.bodySmall),
          for (final note in notes)
            AppListTile(
              title: note,
              dense: true,
              trailing: AppIconButton(
                tooltip: 'Remove question',
                compact: true,
                icon: LucideIcons.trash2,
                iconSize: 18,
                onPressed: _writing
                    ? null
                    : () => _saveQuestion(note, remove: true),
              ),
            ),
        ],
      ],
    );
  }
}

class _Exercise extends ConsumerStatefulWidget {
  const _Exercise({
    super.key,
    required this.med,
    required this.language,
    required this.onSave,
  });
  final MedicationRecord? med;
  final HecwaLanguage language;
  final ValueChanged<String>? onSave;
  @override
  ConsumerState<_Exercise> createState() => _ExerciseState();
}

class _ExerciseState extends ConsumerState<_Exercise>
    with WidgetsBindingObserver {
  late final _source = TextEditingController(text: _initialSource());
  final _answer = TextEditingController();
  final _tts = FlutterTts();
  late final _speech = ref.read(assistantDictationProvider);
  bool _started = false, _readAloud = false, _listening = false;
  bool _usingTts = false;
  int _audioId = 0;
  TeachBackResult? _result;
  String? _voiceNotice;

  TeachBackPrompts get _copy => TeachBackPrompts(widget.language);
  TeachBackPrompts get _spoken => widget.language == HecwaLanguage.romanUrdu
      ? TeachBackPrompts(HecwaLanguage.urdu)
      : _copy;
  TimingCheck? get _timing => timingIn(_source.text);
  String _initialSource() {
    final m = widget.med;
    if (m == null) return _copy.example;
    if (timingIn(m.doseCode) != null) return m.doseCode;
    return switch (m.withFood) {
      'before_food' => 'Before food',
      'after_food' => 'After food',
      'with_food' => 'With food',
      _ => '',
    };
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      unawaited(_stopAudio());
    }
  }

  Future<void> _stopAudio() async {
    _audioId++;
    final listening = _listening, talking = _usingTts;
    _listening = false;
    _usingTts = false;
    if (mounted && listening) setState(() {});
    try {
      await Future.wait([
        if (listening) _speech.cancel(),
        if (talking) _tts.stop(),
      ]);
    } catch (_) {
      // Some platforms already release their audio service on backgrounding.
    }
  }

  bool _current(int id) => mounted && id == _audioId;

  Future<void> _speak(String text) async {
    final stopping = _stopAudio();
    final id = _audioId;
    await stopping;
    if (!_current(id)) return;
    _usingTts = true;
    try {
      final locale = speechLocale(widget.language.code);
      final voices = await _tts.getLanguages;
      if (!_current(id)) return;
      final available = voices is List
          ? voices.whereType<String>()
          : const <String>[];
      String standard(String value) => value.replaceAll('_', '-').toLowerCase();
      final language =
          available.where((v) => standard(v) == standard(locale)).firstOrNull ??
          available
              .where(
                (v) =>
                    standard(v).split('-').first ==
                    standard(locale).split('-').first,
              )
              .firstOrNull;
      if (language == null) throw StateError('No voice');
      await _tts.setLanguage(language);
      if (!_current(id)) return;
      final result = await _tts.speak(text);
      if (_current(id) && result == 0) throw StateError('Voice unavailable');
    } catch (_) {
      if (_current(id)) {
        setState(
          () => _voiceNotice = 'Audio is unavailable in this language. You can read the text below.',
        );
      }
    }
  }

  Future<void> _dictate() async {
    if (_listening) {
      await _stopAudio();
      return;
    }
    final stopping = _stopAudio();
    final id = _audioId;
    await stopping;
    if (!_current(id)) return;
    final prefix = _answer.text.trim();
    setState(() {
      _listening = true;
      _readAloud = true;
      _voiceNotice = null;
    });
    try {
      final ready = await _speech.initialize(
        options: [SpeechToText.androidNoBluetooth],
      );
      if (!_current(id)) return;
      if (!ready) throw StateError('Microphone unavailable');
      _speech.statusListener = (status) {
        if (_current(id) && (status == 'done' || status == 'notListening')) {
          setState(() => _listening = false);
        }
      };
      _speech.errorListener = (_) {
        if (_current(id)) {
          setState(() {
            _listening = false;
            _voiceNotice = 'Couldn’t hear that. Try again or type your answer.';
          });
        }
      };
      await _speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: speechLocale(widget.language.code),
          listenMode: ListenMode.dictation,
          partialResults: true,
        ),
        onResult: (result) {
          if (!_current(id)) return;
          final words = [
            if (prefix.isNotEmpty) prefix,
            result.recognizedWords,
          ].join(' ');
          _answer.value = TextEditingValue(
            text: words,
            selection: TextSelection.collapsed(offset: words.length),
          );
          setState(() {
            if (result.finalResult) _listening = false;
          });
        },
      );
    } catch (_) {
      if (_current(id)) {
        setState(() {
          _listening = false;
          _voiceNotice = 'Microphone or speech recognition unavailable. You can type your answer.';
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _audioId++;
    if (_listening) unawaited(_speech.cancel().catchError((_) {}));
    if (_usingTts) unawaited(_tts.stop().catchError((_) => 0));
    _answer.dispose();
    _source.dispose();
    super.dispose();
  }

  String _line(TeachBackPrompts copy) {
    final check = _timing;
    if (check == null) return copy.unsupported;
    return _result == null
        ? copy.question(check)
        : copy.feedback(check, _result!);
  }

  String get _spokenLine {
    if (_timing == null || _result == TeachBackResult.unclear) {
      return _line(_spoken);
    }
    final wording = widget.med == null ? _spoken.example : _source.text.trim();
    return '$wording. ${_line(_spoken)}';
  }

  void _begin() {
    if (_source.text.trim().isEmpty) return;
    setState(() {
      _started = true;
      _result = null;
      _answer.clear();
      _voiceNotice = null;
    });
    if (_readAloud) {
      unawaited(_speak(_spokenLine));
    } else {
      unawaited(_stopAudio());
    }
  }

  void _check() {
    if (_answer.text.trim().isEmpty || _timing == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _result = compareTiming(_timing!, _answer.text));
    if (_readAloud) {
      unawaited(_speak(_spokenLine));
    } else {
      unawaited(_stopAudio());
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final demo = widget.med == null;
    final result = _result;
    final direction = widget.language.textDirection;
    final med = widget.med;
    final medicineLabel = med == null
        ? ''
        : '${med.brand} ${med.strength}'.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_started) ...[
          AppText(
            demo ? 'Try a sample instruction' : 'Check one timing instruction',
            variant: AppTextVariant.titleLarge,
          ),
          const SizedBox(height: 8),
          AppText(
            demo
                ? 'Practice with a fictional prescription.'
                : 'Check the wording with your pharmacist or their written instructions. Edit the timing phrase below to match.',
          ),
          const SizedBox(height: 14),
          AppTextField(
            controller: _source,
            readOnly: demo,
            maxLength: demo ? null : 220,
            minLines: 1,
            maxLines: 3,
            onChanged: (_) => setState(() {}),
            labelText: demo ? 'Example instruction' : 'Exact timing wording',
            hintText: 'For example, every other morning',
          ),
          AppListTile.toggle(
            title: 'Read aloud',
            subtitle: widget.language.nativeName,
            toggleValue: _readAloud,
            onToggleChanged: (value) => setState(() => _readAloud = value),
          ),
          AppButton.primary(
            expand: true,
            onPressed: _source.text.trim().isEmpty ? null : _begin,
            label: demo ? 'Start practice' : 'I checked the wording · Start',
          ),
        ] else ...[
          AppText(
            demo ? 'Example instruction' : 'Your confirmed wording',
            variant: AppTextVariant.labelLarge,
          ),
          const SizedBox(height: 4),
          SelectableText(
            _source.text.trim(),
            style: theme.textTheme.titleLarge?.copyWith(
              fontFamily: AppTheme.fontFamily,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 20),
          Semantics(
            liveRegion: true,
            child: AppText(
              _line(_copy),
              variant: AppTextVariant.titleMedium,
              textDirection: direction,
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppButton.text(
              compact: true,
              onPressed: () {
                setState(() {
                  _readAloud = true;
                  _voiceNotice = null;
                });
                unawaited(_speak(_spokenLine));
              },
              icon: LucideIcons.volume2,
              label: 'Listen',
            ),
          ),
          if (_timing != null && result == null) ...[
            AppTextField(
              controller: _answer,
              minLines: 1,
              maxLines: 3,
              textDirection: direction,
              onChanged: (_) => setState(() {}),
              labelText: 'Your answer',
              suffixIcon: AppIconButton(
                tooltip: _listening ? 'Stop dictation' : 'Speak your answer',
                compact: true,
                onPressed: _dictate,
                icon: _listening ? LucideIcons.mic : LucideIcons.micOff,
              ),
            ),
            if (_listening) const AppText('Listening…'),
            const SizedBox(height: 10),
            AppButton.primary(
              expand: true,
              onPressed: _answer.text.trim().isEmpty ? null : _check,
              label: 'Check answer',
            ),
          ],
          if (result != null) ...[
            const AppText('Your answer', variant: AppTextVariant.labelMedium),
            AppText(_answer.text, textDirection: direction),
            const SizedBox(height: 10),
            AppButton.outlined(
              expand: true,
              onPressed: _begin,
              label: 'Try again',
            ),
          ],
          if (med != null &&
              (result != TeachBackResult.matches) &&
              (result != null || _timing == null))
            AppButton.text(
              onPressed: widget.onSave == null
                  ? null
                  : () => widget.onSave!(
                      '$medicineLabel\n“${_source.text.trim()}”\n${_copy.pharmacist}',
                    ),
              icon: LucideIcons.bookmarkPlus,
              label: 'Save question for pharmacist',
            ),
          AppButton.text(
            onPressed: () {
              unawaited(_stopAudio());
              setState(() {
                _started = false;
                _result = null;
                _answer.clear();
                _voiceNotice = null;
              });
            },
            label: demo ? 'Back to example' : 'Review wording',
          ),
        ],
        if (_voiceNotice != null)
          Semantics(liveRegion: true, child: AppText(_voiceNotice!)),
      ],
    );
  }
}
