import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/hecwa_models.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/widgets/reminder_time_picker.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/utils/hecwa_id.dart';

/// Inventory decrements by one on a completed reminder. Only show inventory
/// when one tracked unit can reasonably mean one discrete dose, not a bottle,
/// tube, or multi-use applicator.
bool trackerUsesDoseUnitStock(String form) => const {
  'tablet',
  'tablets',
  'capsule',
  'capsules',
}.contains(form.trim().toLowerCase());

class AssistantTrackerRequest {
  const AssistantTrackerRequest({
    this.suggestedLabel,
    this.suggestedForm,
    this.suggestedUsage,
  });

  /// Only copied from a user's own explicit medicine name, never from an AI
  /// answer, search result, voice guess, or an extracted prescription.
  final String? suggestedLabel;
  final String? suggestedForm;
  final String? suggestedUsage;
}

class AssistantTrackerFlow {
  static AssistantTrackerRequest? requestFor(
    String message, {
    Iterable<String> previousUserMessages = const [],
  }) {
    final input = message.trim();
    final command = RegExp(
      r'^(?:ok(?:ay)?[ ,]+|please\s+)?(?:add|save|set|put|track|schedule)\s+(?:the\s+)?(.{1,100}?)\s+(?:to|in|into|on)\s+(?:my\s+|the\s+)?(?:(?:medicine|health)\s+)?(?:tracker|reminders?|schedule)[.!]?\s*$',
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

    final subject = (command?.group(1) ?? reminder?.group(1))?.trim();
    if (subject != null &&
        RegExp(
          r'\b(food|fruit|diet|allergy|condition|blood pressure|blood sugar|bp|glucose)\b',
          caseSensitive: false,
        ).hasMatch(subject)) {
      return null;
    }
    final exact = subject == null
        ? null
        : (_explicitLabel(subject) ?? _namedSubject(subject));
    if (exact != null) {
      return AssistantTrackerRequest(
        suggestedLabel: exact,
        suggestedForm: RegExp(
          r'^(tablet|capsule|syrup|serum|cream|gel|drops|spray|supplement)\s+',
          caseSensitive: false,
        ).firstMatch(subject!)?.group(1),
      );
    }
    // Do not substitute an older product if this turn named something new
    // that could not be parsed as a label.
    if (!localized &&
        (subject == null ||
            !RegExp(
              r'^(?:it|this|that)(?:\s+(?:item|product|medicine|tablet|syrup|serum|supplement))?$',
              caseSensitive: false,
            ).hasMatch(subject))) {
      return const AssistantTrackerRequest();
    }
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
      r'^(?:(?:medicine|syrup|tablet|capsule|serum|cream|gel|drops|spray|supplement)\s+)?([\p{L}][\p{L}\p{M}\p{Nd}\-]{2,35})$',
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
          'serum',
          'cream',
          'gel',
          'drops',
          'spray',
          'supplement',
          'capsule',
          'injection',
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
      r'^\s*(?:medicine name|item name|serum name|product name|label(?: name)?|brand)\s*:\s*([\p{L}\p{M}\p{N}][\p{L}\p{M}\p{N} .+\-]{1,59})\s*$',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(text);
    if (match != null) return match.group(1)!.trim();
    // Candidate text can be reviewed only when it was given as the topic of an
    // exact, separately phrased public lookup, not as symptoms or dosing.
    final lookup = RegExp(
      r'^\s*(?:please\s+)?(?:search(?:\s+for)?|look up)\s+(?:the\s+)?(?:medicine|syrup|tablet|capsule|serum|cream|gel|drops|spray|supplement)\s+([A-Za-z][A-Za-z0-9.+\-]*(?:\s+[A-Za-z][A-Za-z0-9.+\-]*){0,2}?)(?:\s+in\s+Pakistan)?[.!?]?\s*$',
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
    text: _seed(widget.request.suggestedLabel, 80),
  );
  final _strength = TextEditingController();
  late String? _selectedForm = _knownForm(widget.request.suggestedForm);
  late final _formulation = TextEditingController(
    text: _selectedForm == _other
        ? _seed(widget.request.suggestedForm, 40)
        : null,
  );
  late final _dose = TextEditingController(
    text: _seed(widget.request.suggestedUsage, 40),
  );
  final _stock = TextEditingController();
  final _id = HecwaId.prefixed('med');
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

  static const _other = 'other';
  static const _forms = <String, String>{
    'tablet': 'Tablet',
    'capsule': 'Capsule',
    'syrup': 'Syrup',
    'oral liquid': 'Other oral liquid',
    'serum': 'Serum',
    'cream': 'Cream',
    'gel': 'Gel',
    'ointment': 'Ointment',
    'drops': 'Drops',
    'spray': 'Spray',
    'inhaler': 'Inhaler',
    'patch': 'Patch',
    'injection': 'Injection',
    'supplement': 'Supplement',
    _other: 'Other',
  };

  static String? _seed(String? value, int limit) {
    final text = value?.trim() ?? '';
    return text.isEmpty ||
            text.length > limit ||
            RegExp(r'[\x00-\x1f\x7f]').hasMatch(text)
        ? null
        : text;
  }

  static String? _knownForm(String? form) {
    final literal = _seed(form, 40);
    if (literal == null) return null;
    final key = literal.toLowerCase();
    return _forms.containsKey(key) ? key : _other;
  }

  String get _itemForm =>
      _selectedForm == _other ? _formulation.text.trim() : _selectedForm ?? '';

  static const _foodLabels = {
    'before_food': 'Before food',
    'after_food': 'After food',
    'anytime': 'No instruction / not applicable',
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
      if (_seed(text, maxCharacters) == null) {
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
    FocusScope.of(context).unfocus();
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
          () => _error = 'The active family member changed. No item was saved.',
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
          form: _itemForm,
          doseCode: _dose.text.trim(),
          times: _times.map(_time).toList(growable: false),
          withFood: _food!,
          startDate: now.millisecondsSinceEpoch,
          stock: trackerUsesDoseUnitStock(_itemForm)
              ? (int.tryParse(_stock.text.trim()) ?? 0)
              : 0,
          updatedAt: now.millisecondsSinceEpoch,
        ),
        profileName: widget.profile.name,
        scheduleReminders: true,
      );
      if (!mounted) return;
      ref.invalidate(activeProfileMedicationsProvider);
      ref.invalidate(totalEstimatedPkrSavingsProvider);
      ref.invalidate(unsyncedCountProvider);
      Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save this item. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(_review ? 'Confirm tracker entry' : 'Add to Tracker'),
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
                    [
                      'Item: ${_label.text.trim()}',
                      if (_strength.text.trim().isNotEmpty)
                        _strength.text.trim(),
                      _itemForm,
                    ].join(' · '),
                  ),
                  if (_dose.text.trim().isNotEmpty)
                    Text('Directions: ${_dose.text.trim()}'),
                  Text('Daily reminders: ${_times.map(_time).join(", ")}'),
                  Text('Meal instruction: ${_foodLabels[_food]}'),
                  if (trackerUsesDoseUnitStock(_itemForm) &&
                      _stock.text.trim().isNotEmpty)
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
                      'Add medicine, serum, or another health item. Copy any directions from the label or your care team; do not guess. Nothing saves yet.',
                    ),
                    _field(_label, 'Exact item name'),
                    DropdownButtonFormField<String>(
                      key: const ValueKey('tracker-item-form'),
                      initialValue: _selectedForm,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Item form'),
                      items: _forms.entries
                          .map(
                            (form) => DropdownMenuItem(
                              value: form.key,
                              child: Text(form.value),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _selectedForm = value),
                      validator: (value) =>
                          value == null ? 'Select the form on the label' : null,
                    ),
                    if (_selectedForm == _other)
                      _field(
                        _formulation,
                        'Enter item form',
                        maxCharacters: 40,
                      ),
                    _field(
                      _strength,
                      'Strength or concentration (if applicable)',
                      maxCharacters: 60,
                      optional: true,
                    ),
                    _field(
                      _dose,
                      'Prescribed directions or amount (optional)',
                      maxCharacters: 40,
                      optional: true,
                    ),
                    if (trackerUsesDoseUnitStock(_itemForm))
                      _field(
                        _stock,
                        'Doses remaining (optional)',
                        maxNumber: 9999,
                        optional: true,
                      ),
                    DropdownButtonFormField<String>(
                      initialValue: _food,
                      isExpanded: true,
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
                        'Only use this for items without a scheduled stop date.',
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
