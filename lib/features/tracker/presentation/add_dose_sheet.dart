import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/hecwa_models.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/reminder_time.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/utils/hecwa_id.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/reminder_time_picker.dart';

/// Manual treatment entry. Every value comes from the user's care directions.
class AddDoseSheet extends ConsumerStatefulWidget {
  const AddDoseSheet({super.key, required this.profile});

  final FamilyProfile profile;

  @override
  ConsumerState<AddDoseSheet> createState() => _AddDoseSheetState();
}

class _AddDoseSheetState extends ConsumerState<AddDoseSheet> {
  static const _forms = <String>[
    'Tablet',
    'Capsule',
    'Syrup',
    'Drops',
    'Injection',
    'IV drip',
    'Inhaler',
    'Cream',
    'Other',
  ];

  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _strength = TextEditingController();
  final _amount = TextEditingController();
  final _otherForm = TextEditingController();
  final _stock = TextEditingController();
  final _times = <TimeOfDay>[];
  String _type = 'Tablet';
  String _meal = 'anytime';
  DateTime _start = DateUtils.dateOnly(DateTime.now());
  DateTime? _end;
  bool _daily = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [_name, _strength, _amount, _otherForm, _stock]) {
      controller.dispose();
    }
    super.dispose();
  }

  String _hhmm(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  Future<void> _pickDate({bool end = false}) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: end ? (_end ?? _start) : _start,
      firstDate: end ? _start : today,
      lastDate: end
          ? _start.add(const Duration(days: 29))
          : today.add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (end) {
        _end = DateUtils.dateOnly(picked);
      } else {
        _start = DateUtils.dateOnly(picked);
        if (_end != null &&
            (_end!.isBefore(_start) ||
                _end!.isAfter(_start.add(const Duration(days: 29))))) {
          _end = null;
        }
      }
      _error = null;
    });
  }

  Future<void> _addTime() async {
    final picked = await pickReminderTime(
      context: context,
      initialTime: _times.isEmpty
          ? const TimeOfDay(hour: 8, minute: 0)
          : _times.last,
    );
    if (picked == null || !mounted) return;
    if (_times.any((time) => _hhmm(time) == _hhmm(picked))) return;
    setState(() {
      _times.add(picked);
      _times.sort((a, b) => _hhmm(a).compareTo(_hhmm(b)));
      _error = null;
    });
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    if (_times.isEmpty) {
      setState(() => _error = 'Add at least one reminder time.');
      return;
    }
    if (ref.read(activeProfileProvider)?.id != widget.profile.id) {
      setState(
        () => _error = 'The active family member changed. Reopen this form.',
      );
      return;
    }
    final now = DateTime.now();
    if (!_daily && !_start.isAfter(DateUtils.dateOnly(now))) {
      final futureTimes = _times.where(
        (time) => DateTime(
          now.year,
          now.month,
          now.day,
          time.hour,
          time.minute,
        ).isAfter(now),
      );
      if (futureTimes.length != _times.length) {
        setState(
          () => _error = 'Choose future times for a one-time dose today.',
        );
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(notificationServiceProvider).requestPermissionsIfNeeded();
      if (!mounted ||
          ref.read(activeProfileProvider)?.id != widget.profile.id) {
        return;
      }
      final form = _type == 'Other' ? _otherForm.text.trim() : _type;
      final startMs = _start.millisecondsSinceEpoch;
      final record = MedicationRecord(
        id: HecwaId.prefixed('med'),
        profileId: widget.profile.id,
        brand: _name.text.trim(),
        salt: '',
        strength: _strength.text.trim(),
        form: form,
        doseCode: _amount.text.trim(),
        times: _times.map(_hhmm).toList(growable: false),
        withFood: _meal,
        startDate: startMs,
        endDate: _daily ? _end?.millisecondsSinceEpoch : startMs,
        stock: int.tryParse(_stock.text.trim()) ?? 0,
        updatedAt: now.millisecondsSinceEpoch,
      );
      await ref
          .read(syncServiceProvider)
          .saveMedication(
            record,
            profileName: widget.profile.name,
            scheduleReminders: true,
          );
      if (!mounted) return;
      ref.invalidate(activeProfileMedicationsProvider);
      ref.invalidate(unsyncedCountProvider);
      Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save this dose. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final dateFormat = DateFormat('EEE, d MMM yyyy');
    return PopScope(
      canPop: !_saving,
      child: AppBottomSheet(
        title: 'Add a dose',
        subtitle:
            'For ${widget.profile.name} · Enter the directions you were given',
        maxHeightFactor: 0.92,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const AppText(
                  'Treatment type',
                  variant: AppTextVariant.labelLarge,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 7,
                  runSpacing: 4,
                  children: [
                    for (final form in _forms)
                      ChoiceChip(
                        label: Text(form),
                        selected: _type == form,
                        onSelected: (_) => setState(() {
                          _type = form;
                          if (form == 'IV drip' || form == 'Injection') {
                            _meal = 'anytime';
                          }
                        }),
                      ),
                  ],
                ),
                if (_type == 'Other') ...[
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _otherForm,
                    maxLength: 40,
                    decoration: const InputDecoration(
                      labelText: 'Type of treatment',
                    ),
                    validator: (value) => (value?.trim().isEmpty ?? true)
                        ? 'Enter the treatment type.'
                        : null,
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _name,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Medicine or treatment name',
                    hintText: 'As written on the label',
                  ),
                  validator: (value) =>
                      (value?.trim().isEmpty ?? true) ? 'Enter a name.' : null,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _strength,
                  maxLength: 40,
                  decoration: const InputDecoration(
                    labelText: 'Strength or concentration (optional)',
                    hintText: 'For example, 500 mg or 10 mg/mL',
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _amount,
                  maxLength: 60,
                  decoration: InputDecoration(
                    labelText: _type == 'IV drip'
                        ? 'Amount or rate as directed'
                        : 'Amount per dose as directed',
                    hintText: _type == 'IV drip'
                        ? 'For example, 100 mL over 1 hour'
                        : 'For example, 1 tablet or 5 mL',
                  ),
                  validator: (value) => (value?.trim().isEmpty ?? true)
                      ? 'Enter the amount from your directions.'
                      : null,
                ),
                const SizedBox(height: 10),
                const AppText('Repeat', variant: AppTextVariant.labelLarge),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Once'),
                      selected: !_daily,
                      onSelected: (_) => setState(() {
                        _daily = false;
                        _error = null;
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('Every day'),
                      selected: _daily,
                      onSelected: (_) => setState(() {
                        _daily = true;
                        _error = null;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                InkWell(
                  onTap: () => _pickDate(),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: tokens.subtleBorder),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        const Icon(LucideIcons.calendarDays, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${_daily ? 'Start' : 'Dose'} date · ${dateFormat.format(_start)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Icon(LucideIcons.chevronDown, size: 16),
                      ],
                    ),
                  ),
                ),
                if (_daily) ...[
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: AppText(
                          _end == null
                              ? 'Continues until you pause it'
                              : 'Ends ${dateFormat.format(_end!)}',
                          variant: AppTextVariant.bodySmall,
                          color: tokens.textSecondary,
                        ),
                      ),
                      TextButton(
                        onPressed: () => _end == null
                            ? _pickDate(end: true)
                            : setState(() => _end = null),
                        child: Text(
                          _end == null ? 'Set end date' : 'Remove end date',
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Expanded(
                      child: AppText(
                        'Reminder times',
                        variant: AppTextVariant.labelLarge,
                      ),
                    ),
                    if (_times.length < 6)
                      TextButton.icon(
                        onPressed: _addTime,
                        icon: const Icon(LucideIcons.plus, size: 16),
                        label: const Text('Add time'),
                      ),
                  ],
                ),
                if (_times.isEmpty)
                  AppText(
                    'Add up to 6 times in a day.',
                    variant: AppTextVariant.bodySmall,
                    color: tokens.textSecondary,
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final time in _times)
                        InputChip(
                          label: Text(formatDoseTime(_hhmm(time))),
                          onDeleted: () => setState(() => _times.remove(time)),
                        ),
                    ],
                  ),
                const SizedBox(height: 12),
                if (_type != 'IV drip' && _type != 'Injection')
                  DropdownButtonFormField<String>(
                    initialValue: _meal,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Meal instruction',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'anytime',
                        child: Text('No meal instruction'),
                      ),
                      DropdownMenuItem(
                        value: 'before_food',
                        child: Text('Before food'),
                      ),
                      DropdownMenuItem(
                        value: 'with_food',
                        child: Text('With food'),
                      ),
                      DropdownMenuItem(
                        value: 'after_food',
                        child: Text('After food'),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => _meal = value ?? 'anytime'),
                  ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _stock,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  decoration: const InputDecoration(
                    labelText: 'Units on hand (optional)',
                    hintText: 'Leave blank if not tracking stock',
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) return null;
                    final amount = int.tryParse(text);
                    return amount == null || amount < 1 || amount > 9999
                        ? 'Enter 1 to 9999 units.'
                        : null;
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  AppText(
                    _error!,
                    variant: AppTextVariant.bodySmall,
                    color: tokens.dangerForeground,
                  ),
                ],
                const SizedBox(height: 14),
                AppButton.primary(
                  expand: true,
                  onPressed: _saving ? null : _save,
                  icon: LucideIcons.check,
                  label: _saving ? 'Saving…' : 'Save dose and reminders',
                ),
                const SizedBox(height: 6),
                AppText(
                  'Only follow the dose and rate given by your clinician.',
                  variant: AppTextVariant.bodySmall,
                  color: tokens.textMuted,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
