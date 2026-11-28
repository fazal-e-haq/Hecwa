import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/ai/scan_analysis_models.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 5 — Clean Human-in-the-Loop Schedule Review & Confirm Screen.
/// Nothing persists until the user reviews, optionally edits, and taps Confirm.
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
        const SnackBar(content: Text('Select at least one medicine to confirm.')),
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
              'Confirmed ${selected.length} schedules & synced to tracker.',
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
      backgroundColor: tokens.canvas,
      appBar: AppBar(title: const Text('Review Schedule')),
      bottomNavigationBar: _drafts.isEmpty
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
                child: FilledButton(
                  onPressed: _saving ? null : _confirmAndSave,
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Confirm & Set Reminders'),
                ),
              ),
            ),
      body: _drafts.isEmpty
          ? Center(
              child: FilledButton(
                onPressed: () => context.go('/scan'),
                child: const Text('Scan a Parchi'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 32),
              children: [
                Text(
                  'Uncheck any flagged medicine or tap a time to adjust Subah, Dopahar & Raat before saving.',
                  style: context.textStyles.bodyMedium,
                ),
                const SizedBox(height: 18),
                ..._drafts.map((draft) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: HecwaSurface(
                      radius: 22,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Checkbox(
                                activeColor: colors.primary,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6),
                                ),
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
                                      '${draft.salt} · ${draft.doseCode} · ${draft.durationDays} days',
                                      style: context.textStyles.bodyMedium,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (draft.included) ...[
                            const SizedBox(height: 12),
                            Padding(
                              padding: const EdgeInsets.only(left: 10),
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  ...draft.times.asMap().entries.map((e) {
                                    return BouncyTap(
                                      onTap: () => _pickTime(draft, e.key),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.primarySoftTint,
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              LucideIcons.clock,
                                              size: 14,
                                              color: colors.primary,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              e.value,
                                              style: context
                                                  .textStyles
                                                  .labelMedium
                                                  ?.copyWith(
                                                    color: colors.primary,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }),
                                  BouncyTap(
                                    onTap: () => setState(
                                      () => draft.withFood =
                                          draft.withFood == 'before_food'
                                          ? 'after_food'
                                          : 'before_food',
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tokens.canvas,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Text(
                                        draft.withFood == 'before_food'
                                            ? 'Before Meal'
                                            : 'After Meal',
                                        style: context.textStyles.labelMedium,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 10),
                SubtleDisclaimerText(text: l10n.t('disclaimer')),
              ],
            ),
    );
  }
}
