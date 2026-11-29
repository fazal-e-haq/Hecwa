import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/ai/scan_analysis_models.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 5 — Clean Human-in-the-Loop Schedule Review & Confirm Screen (Tool 5 Gate).
/// Nothing writes to SQLite, Firestore, or Android AlarmManager until the user
/// reviews, customizes times/food/duration/stock, and taps "Confirm & Set Reminders".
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
      durationDays = src.durationDays.clamp(1, 180),
      stock = (src.durationDays * src.times.length).clamp(1, 360),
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
  int stock;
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
      // Request Android 13+ notification & exact alarm permissions right when user confirms.
      await ref.read(notificationServiceProvider).requestPermissionsIfNeeded();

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
          stock: item.stock,
          active: true,
          estimatedPkrSavings: item.estimatedPkrSavings,
          updatedAt: now,
        );
        await sync.saveMedication(
          med,
          profileName: profile.name,
          scheduleReminders: true,
        );
      }

      ref.invalidate(activeProfileMedicationsProvider);
      ref.invalidate(totalEstimatedPkrSavingsProvider);
      ref.invalidate(unsyncedCountProvider);

      if (mounted) {
        final isAndroid =
            ref.read(notificationServiceProvider).isSupportedPlatform;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isAndroid
                  ? 'Confirmed ${selected.length} schedules & armed exact Android dose alarms.'
                  : 'Confirmed ${selected.length} schedules — synced in real time to your devices.',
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
                  'Uncheck any flagged medicine or tap times, duration, and stock below. Nothing saves until you tap Confirm.',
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
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.textStyles.titleMedium,
                                    ),
                                    Text(
                                      '${draft.salt} · ${draft.doseCode} · ${draft.form}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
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
                                    final period = NotificationScheduleCalculator
                                        .periodLabelForTime(e.value);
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
                                              '${e.value} · $period',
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
                            const SizedBox(height: 14),
                            Padding(
                              padding: const EdgeInsets.only(left: 10),
                              child: Wrap(
                                spacing: 14,
                                runSpacing: 8,
                                children: [
                                  _InlineStepper(
                                    label: 'Days',
                                    value: draft.durationDays,
                                    onDecrement: () => setState(() {
                                      if (draft.durationDays > 1) {
                                        draft.durationDays--;
                                      }
                                    }),
                                    onIncrement: () => setState(() {
                                      if (draft.durationDays < 180) {
                                        draft.durationDays++;
                                      }
                                    }),
                                  ),
                                  _InlineStepper(
                                    label: 'Stock',
                                    value: draft.stock,
                                    onDecrement: () => setState(() {
                                      if (draft.stock > 1) draft.stock--;
                                    }),
                                    onIncrement: () => setState(() {
                                      if (draft.stock < 360) draft.stock++;
                                    }),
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

class _InlineStepper extends StatelessWidget {
  const _InlineStepper({
    required this.label,
    required this.value,
    required this.onDecrement,
    required this.onIncrement,
  });

  final String label;
  final int value;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: tokens.canvas,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: context.textStyles.labelSmall),
          const SizedBox(width: 8),
          InkWell(
            onTap: onDecrement,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                LucideIcons.minus,
                size: 14,
                color: tokens.textSecondary,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              '$value',
              style: context.textStyles.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          InkWell(
            onTap: onIncrement,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                LucideIcons.plus,
                size: 14,
                color: context.colors.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
