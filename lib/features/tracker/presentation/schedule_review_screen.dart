import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/ai/scan_analysis_models.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 5 — Human-in-the-Loop Schedule Review & Confirm Screen.
/// Nothing is saved to SQLite/Firestore or alarms until the user reviews,
/// optionally edits times/food/duration, and taps "Confirm & Set Reminders".
class ScheduleReviewScreen extends ConsumerStatefulWidget {
  const ScheduleReviewScreen({super.key, this.overrideDrafts});

  final List<DraftScheduleEntry>? overrideDrafts;

  @override
  ConsumerState<ScheduleReviewScreen> createState() =>
      _ScheduleReviewScreenState();
}

class _EditableDraft {
  _EditableDraft(DraftScheduleEntry src)
    : brand = src.brand,
      salt = src.salt,
      strength = src.strength,
      form = src.form,
      doseCode = src.doseCode,
      times = List<String>.from(src.times),
      withFood = src.withFood,
      durationDays = src.durationDays,
      estimatedPkrSavings = src.estimatedPkrSavings,
      included = true;

  final String brand;
  final String salt;
  final String strength;
  final String form;
  final String doseCode;
  final List<String> times;
  String withFood;
  int durationDays;
  final int estimatedPkrSavings;
  bool included;
}

class _ScheduleReviewScreenState extends ConsumerState<ScheduleReviewScreen> {
  late List<_EditableDraft> _drafts;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final source =
        widget.overrideDrafts ??
        ref.read(latestScanResultProvider)?.draftSchedule ??
        const [];
    _drafts = source.map(_EditableDraft.new).toList();
  }

  Future<void> _pickTime(_EditableDraft draft, int index) async {
    final parts = draft.times[index].split(':');
    final initial = TimeOfDay(
      hour: int.tryParse(parts[0]) ?? 8,
      minute: parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0,
    );
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked != null) {
      final hh = picked.hour.toString().padLeft(2, '0');
      final mm = picked.minute.toString().padLeft(2, '0');
      setState(() => draft.times[index] = '$hh:$mm');
    }
  }

  Future<void> _confirmAndSave() async {
    final profile = ref.read(activeProfileProvider);
    if (profile == null) return;

    final selected = _drafts.where((d) => d.included).toList();
    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one medicine to schedule.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final sync = ref.read(syncServiceProvider);

      for (final item in selected) {
        final med = MedicationRecord(
          id: 'med_${const Uuid().v4().substring(0, 8)}',
          profileId: profile.id,
          brand: item.brand,
          salt: item.salt,
          strength: item.strength,
          form: item.form,
          doseCode: item.doseCode,
          times: List<String>.from(item.times)..sort(),
          withFood: item.withFood,
          startDate: now,
          endDate: now + Duration(days: item.durationDays).inMilliseconds,
          stock: item.durationDays * item.times.length,
          active: true,
          estimatedPkrSavings: item.estimatedPkrSavings,
          updatedAt: now,
        );
        await sync.saveMedication(med);
      }

      ref.invalidate(activeProfileMedicationsProvider);
      ref.invalidate(totalEstimatedPkrSavingsProvider);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Confirmed ${selected.length} medication schedules synced to Firestore & local tracker!',
            ),
          ),
        );
        context.go('/tracker');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(title: const Text('Review & Confirm Schedule')),
      body: _drafts.isEmpty
          ? Center(
              child: ClinicalCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('No draft schedule items available.'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => context.go('/scan'),
                      child: const Text('Scan a Parchi'),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                ClinicalCard(
                  backgroundColor: tokens.primarySoftTint.withValues(alpha: 0.4),
                  borderColor: colors.primary.withValues(alpha: 0.35),
                  child: Row(
                    children: [
                      Icon(Icons.fact_check_outlined, color: colors.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Human-in-the-loop Gate: Uncheck any flagged medicine or tap times below to adjust Subah, Dopahar, and Raat before confirming.',
                          style: context.textStyles.bodyMedium?.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                ..._drafts.map((draft) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: ClinicalCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Checkbox(
                                activeColor: colors.primary,
                                value: draft.included,
                                onChanged: (v) => setState(
                                  () => draft.included = v ?? true,
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${draft.brand} ${draft.strength}',
                                      style: context.textStyles.titleMedium,
                                    ),
                                    Text(
                                      '${draft.salt} · Code: ${draft.doseCode}',
                                      style: context.textStyles.bodyMedium,
                                    ),
                                  ],
                                ),
                              ),
                              StatusPillBadge(
                                label: '${draft.durationDays}d',
                                tone: ClinicalTone.primary,
                                compact: true,
                              ),
                            ],
                          ),
                          if (draft.included) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ...draft.times.asMap().entries.map((e) {
                                  return ActionChip(
                                    avatar: Icon(
                                      Icons.access_time_rounded,
                                      size: 16,
                                      color: colors.primary,
                                    ),
                                    label: Text(e.value),
                                    onPressed: () => _pickTime(draft, e.key),
                                  );
                                }),
                                ChoiceChip(
                                  label: const Text('Before Food'),
                                  selected: draft.withFood == 'before_food',
                                  onSelected: (_) => setState(
                                    () => draft.withFood = 'before_food',
                                  ),
                                ),
                                ChoiceChip(
                                  label: const Text('After Food'),
                                  selected: draft.withFood == 'after_food',
                                  onSelected: (_) => setState(
                                    () => draft.withFood = 'after_food',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _saving ? null : _confirmAndSave,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_circle_outline_rounded),
                  label: const Text('Confirm & Set Reminders'),
                ),
                const SizedBox(height: 14),
                MedicalDisclaimerBanner(text: l10n.t('disclaimer')),
              ],
            ),
    );
  }
}
