import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ai/local_intent_router.dart' show allowsAssistantAction;
import '../../../core/models/hecwa_models.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/widgets/reminder_time_picker.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/utils/hecwa_id.dart';

class AssistantTrackerRequest {
  const AssistantTrackerRequest({this.suggestedLabel});

  /// Only copied from a user's own explicit medicine name, never from an AI
  /// answer, search result, voice guess, or an extracted prescription.
  final String? suggestedLabel;
}

class AssistantTrackerFlow {
  static AssistantTrackerRequest? requestFor(
    String message, {
    Iterable<String> previousUserMessages = const [],
  }) {
    // A polite request can open a review form. Saving still requires the
    // user's explicit confirmation of the medicine and time.
    final input = message
        .trim()
        .replaceFirst(
          RegExp(r'^(?:can|could|would) you\s+', caseSensitive: false),
          '',
        )
        .replaceFirst(RegExp(r'\?$'), '');
    if (!allowsAssistantAction(input)) return null;
    final command = RegExp(
      r'^(?:ok(?:ay)?[ ,]+|please\s+)?(?:add|save|set|put|track|schedule)\s+(?:the\s+)?(.{1,100}?)\s+(?:to|in|into|on)\s+(?:my\s+|the\s+)?(?:medicine\s+)?(?:tracker|reminders?|schedule)[.!]?\s*$',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(input);
    final reminder = RegExp(
      r'^(?:please\s+)?remind\s+me\s+to\s+take\s+(.{1,100})$',
      caseSensitive: false,
    ).firstMatch(input);
    final localized = RegExp(
      r'^(?:اسے|یہ دوا)\s+(?:میرے\s+)?(?:ٹریکَر|ٹریکر)\s+میں\s+(?:شامل|ایڈ)\s+(?:کریں|کرو)[۔!]?\s*$|^(?:is(?:e|ay|\s*ko)|yeh dawa)\s+tracker\s+(?:mein|me)\s+(?:add|save)\s+(?:kar do|karo|karein)[.!]?\s*$',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(input);
    if (command == null && reminder == null && !localized) return null;

    final subject = command?.group(1)?.trim();
    if (subject != null &&
        RegExp(
          r'\b(food|fruit|diet|allergy|condition)\b',
          caseSensitive: false,
        ).hasMatch(subject)) {
      return null;
    }
    final exact = subject == null
        ? null
        : (_explicitLabel(subject) ?? _namedSubject(subject));
    if (exact != null) return AssistantTrackerRequest(suggestedLabel: exact);
    // No recency guess: if the user named multiple distinct products, require
    // their choice instead of assuming "it" means the last result.
    final fromHistory = previousUserMessages
        .toList()
        .reversed
        .take(6)
        .map(_explicitLabel)
        .whereType<String>()
        .toSet();
    return AssistantTrackerRequest(
      suggestedLabel: fromHistory.length == 1 ? fromHistory.single : null,
    );
  }

  /// A single product-like word in an explicit add command is review text,
  /// not product verification. Reject pronouns, general nouns and dose syntax.
  static String? _namedSubject(String text) {
    final match = RegExp(
      r'^(?:(?:medicine|syrup|tablet)\s+)?([\p{L}][\p{L}\p{M}\p{Nd}\-]{2,35})$',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(text);
    final label = match?.group(1);
    if (label == null ||
        const {
          'this',
          'that',
          'these',
          'those',
          'them',
          'medicine',
          'medication',
          'tablet',
          'syrup',
          'dose',
          'dawa',
          'yeh',
          'woh',
        }.contains(label.toLowerCase())) {
      return null;
    }
    return label;
  }

  static String? _explicitLabel(String text) {
    final match = RegExp(
      r'^\s*(?:medicine name|label(?: name)?|brand)\s*:\s*([\p{L}\p{M}\p{N}][\p{L}\p{M}\p{N} .+\-]{1,59})\s*$',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(text);
    if (match != null) return match.group(1)!.trim();
    // Candidate text can be reviewed only when it was given as the topic of an
    // exact, separately phrased public lookup, not as symptoms or dosing.
    final lookup = RegExp(
      r'^\s*(?:please\s+)?(?:search(?:\s+for)?|look up)\s+(?:the\s+)?(?:medicine|syrup|tablet)\s+([A-Za-z][A-Za-z0-9.+\-]*(?:\s+[A-Za-z][A-Za-z0-9.+\-]*){0,2}?)(?:\s+in\s+Pakistan)?[.!?]?\s*$',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(text);
    final label = lookup?.group(1)?.trim();
    if (label == null ||
        RegExp(
          r'\b(?:for|my|this|that|dosage|dose|to|in)\b',
          caseSensitive: false,
        ).hasMatch(label)) {
      return null;
    }
    return label;
  }

  /// Opens a review surface only. A write occurs solely from its final button.
  /// Returns true after the tracker record is saved, false on cancellation.
  static Future<bool> open(
    BuildContext context, {
    required FamilyProfile profile,
    required AssistantTrackerRequest request,
  }) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _TrackerReview(profile: profile, request: request),
      ) ??
      false;
}

class _TrackerReview extends ConsumerStatefulWidget {
  const _TrackerReview({required this.profile, required this.request});

  final FamilyProfile profile;
  final AssistantTrackerRequest request;

  @override
  ConsumerState<_TrackerReview> createState() => _TrackerReviewState();
}

class _TrackerReviewState extends ConsumerState<_TrackerReview> {
  final _form = GlobalKey<FormState>();
  late final _label = TextEditingController(
    text: widget.request.suggestedLabel,
  );
  final _strength = TextEditingController();
  final _formulation = TextEditingController();
  final _dose = TextEditingController();
  final _stock = TextEditingController();
  final _id = HecwaId.prefixed('med_chat');
  final _times = <TimeOfDay>[];
  String? _food;
  String? _error;
  bool _ongoing = false;
  bool _review = false;
  bool _saving = false;

  @override
  void dispose() {
    for (final field in [_label, _strength, _formulation, _dose, _stock]) {
      field.dispose();
    }
    super.dispose();
  }

  String _time(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  static const _foodLabels = {
    'before_food': 'Before food',
    'after_food': 'After food',
    'anytime': 'No meal timing required',
  };

  Widget _field(
    TextEditingController controller,
    String label, {
    int? maxNumber,
    int maxCharacters = 80,
    bool optional = false,
  }) => TextFormField(
    controller: controller,
    decoration: InputDecoration(labelText: label),
    keyboardType: maxNumber == null ? TextInputType.text : TextInputType.number,
    maxLength: maxNumber == null ? maxCharacters : 4,
    validator: (value) {
      final text = value?.trim() ?? '';
      if (text.isEmpty) {
        return optional ? null : 'Enter this from the label or directions';
      }
      if (text.length > maxCharacters) {
        return 'Use at most $maxCharacters characters';
      }
      if (maxNumber != null) {
        final number = int.tryParse(text);
        if (number == null ||
            number < (optional ? 0 : 1) ||
            number > maxNumber) {
          return 'Enter ${optional ? 0 : 1} to $maxNumber';
        }
      }
      return null;
    },
  );

  Future<void> _addTime() async {
    final time = await pickReminderTime(
      context: context,
      initialTime: TimeOfDay.now(),
    );
    if (time == null || !mounted || _times.contains(time)) return;
    setState(() {
      _times.add(time);
      _times.sort((a, b) => _time(a).compareTo(_time(b)));
      _error = null;
    });
  }

  void _showReview() {
    if (!_form.currentState!.validate()) return;
    if (_times.isEmpty || _food == null || !_ongoing) {
      setState(
        () => _error = 'Choose a time and meal instruction, and confirm these daily reminders are ongoing.',
      );
      return;
    }
    setState(() {
      _error = null;
      _review = true;
    });
  }

  Future<void> _confirm() async {
    if (!_review || _saving) return;
    final current = ref.read(activeProfileProvider);
    if (current?.id != widget.profile.id) {
      setState(
        () => _error = 'The active family member changed. Close this review and try again.',
      );
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      final sync = ref.read(syncServiceProvider);
      final notifications = ref.read(notificationServiceProvider);
      await notifications.requestPermissionsIfNeeded();
      if (!mounted) return;
      if (ref.read(activeProfileProvider)?.id != widget.profile.id) {
        setState(
          () => _error =
              'The active family member changed. No medicine was saved.',
        );
        return;
      }
      final now = DateTime.now();
      await sync.saveMedication(
        MedicationRecord(
          id: _id,
          profileId: widget.profile.id,
          brand: _label.text.trim(),
          salt: '',
          strength: _strength.text.trim(),
          form: _formulation.text.trim(),
          doseCode: _dose.text.trim(),
          times: _times.map(_time).toList(growable: false),
          withFood: _food!,
          startDate: now.millisecondsSinceEpoch,
          stock: int.tryParse(_stock.text.trim()) ?? 0,
          updatedAt: now.millisecondsSinceEpoch,
        ),
        profileName: widget.profile.name,
        scheduleReminders: true,
      );
      if (!mounted) return;
      ref.invalidate(activeProfileMedicationsProvider);
      ref.invalidate(unsyncedCountProvider);
      Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save this medicine. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(
        _review ? 'Confirm tracker entry' : 'Add medicine to Tracker',
      ),
      content: SingleChildScrollView(
        child: _review
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Family member: ${widget.profile.name} (${widget.profile.relation})',
                  ),
                  Text(
                    'Medicine: ${_label.text.trim()} · ${_strength.text.trim()} · ${_formulation.text.trim()}',
                  ),
                  Text('Dose: ${_dose.text.trim()}'),
                  Text('Daily reminders: ${_times.map(_time).join(", ")}'),
                  Text('Meal instruction: ${_foodLabels[_food]}'),
                  if (_stock.text.trim().isNotEmpty)
                    Text('Stock: ${_stock.text.trim()}'),
                  const SizedBox(height: 12),
                  const Text(
                    'Reminders repeat daily until stopped in Tracker. Confirm only if this matches the directions you were given.',
                  ),
                  if (_error != null) Text(_error!),
                ],
              )
            : Form(
                key: _form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('For ${widget.profile.name}'),
                    const Text(
                      'Copy the exact details from the label and your directions. Nothing is added yet.',
                    ),
                    _field(_label, 'Exact medicine name'),
                    _field(
                      _strength,
                      'Strength or concentration',
                      maxCharacters: 60,
                    ),
                    _field(
                      _formulation,
                      'Form (tablet, syrup, etc.)',
                      maxCharacters: 40,
                    ),
                    _field(
                      _dose,
                      'Amount per dose as directed',
                      maxCharacters: 40,
                    ),
                    _field(
                      _stock,
                      'Stock on hand (optional)',
                      maxNumber: 9999,
                      optional: true,
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: _food,
                      decoration: const InputDecoration(
                        labelText: 'Meal instruction',
                      ),
                      items: _foodLabels.entries
                          .map(
                            (entry) => DropdownMenuItem(
                              value: entry.key,
                              child: Text(entry.value),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => setState(() => _food = value),
                    ),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final time in _times)
                          InputChip(
                            label: Text(_time(time)),
                            onDeleted: () =>
                                setState(() => _times.remove(time)),
                          ),
                        if (_times.length < 6)
                          TextButton(
                            onPressed: _addTime,
                            child: const Text('Add time'),
                          ),
                      ],
                    ),
                    CheckboxListTile(
                      value: _ongoing,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('These are ongoing daily reminders'),
                      subtitle: const Text(
                        'Do not use this flow for a medicine with a scheduled stop date.',
                      ),
                      onChanged: (value) =>
                          setState(() => _ongoing = value ?? false),
                    ),
                    if (_error != null) Text(_error!),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        if (_review)
          TextButton(
            onPressed: _saving
                ? null
                : () => setState(() {
                    _review = false;
                    _error = null;
                  }),
            child: const Text('Edit'),
          ),
        FilledButton(
          onPressed: _saving ? null : (_review ? _confirm : _showReview),
          child: Text(
            _saving
                ? 'Saving…'
                : _review
                ? 'Confirm & save'
                : 'Review schedule',
          ),
        ),
      ],
    ),
  );
}
