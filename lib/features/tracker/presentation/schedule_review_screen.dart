import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ai/cloud_agent_service.dart';
import '../../../core/ai/scan_analysis_models.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/reminder_time.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/utils/hecwa_id.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/reminder_time_picker.dart';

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
    final picked = await pickReminderTime(context: context, initialTime: initial);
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
      AppSnackBar.warning(context, 'Select at least one medicine to confirm.');
      return;
    }

    setState(() => _saving = true);
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      // Request Android 13+ notification & exact alarm permissions right when user confirms.
      await ref.read(notificationServiceProvider).requestPermissionsIfNeeded();

      final now = DateTime.now().millisecondsSinceEpoch;
      final sync = ref.read(syncServiceProvider);

      String? firstId;
      for (final item in selected) {
        final med = MedicationRecord(
          id: HecwaId.prefixed('med'),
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
        firstId ??= med.id;
        await sync.saveMedication(
          med,
          profileName: profile.name,
          scheduleReminders: true,
        );
      }

      ref.invalidate(activeProfileMedicationsProvider);
      ref.invalidate(totalEstimatedPkrSavingsProvider);
      ref.invalidate(unsyncedCountProvider);

      // Refresh personalized food & fruit guide in background so newly added
      // medicines (e.g. statins, metformin, antibiotics) refine food-drug notes.
      final cloud = ref.read(cloudAgentServiceProvider);
      final langCode = ref.read(appSettingsProvider).language.code;
      final isOnline = ref.read(connectivityOnlineProvider).valueOrNull ?? true;
      final latestScan = ref.read(latestScanResultProvider);
      unawaited(() async {
        try {
          await cloud.refreshDietGuide(
            profile: profile,
            languageCode: langCode,
            latestScan: latestScan,
            isOnline: isOnline,
          );
          container.invalidate(familyProfilesProvider);
        } catch (_) {}
      }());

      if (mounted) {
        final router = GoRouter.of(context);
        AppSnackBar.show(
          context,
          'Medicine schedule saved.',
          tone: AppSnackBarTone.success,
          actionLabel: 'Practice',
          onAction: () => router.push(
            Uri(
              path: '/assistant/teach-back',
              queryParameters: {'medicine': firstId!, 'profile': profile.id},
            ).toString(),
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
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return HecwaResponsiveLayout(
      title: 'Review Schedule',
      showNavigation: false,
      scrollable: _drafts.isNotEmpty,
      bottomBar: _drafts.isEmpty
          ? null
          : AppButton.primary(
              onPressed: _saving ? null : _confirmAndSave,
              isLoading: _saving,
              label: 'Confirm & Set Reminders',
              expand: true,
            ),
      body: _drafts.isEmpty
          ? Center(
              child: AppButton.primary(
                onPressed: () => context.go('/scan'),
                label: 'Scan a report',
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const AppText(
                  'Uncheck any flagged medicine or tap times, duration, and stock below. Nothing saves until you tap Confirm.',
                  variant: AppTextVariant.bodyMedium,
                ),
                const SizedBox(height: 18),
                ..._drafts.map((draft) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: AppCard(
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
                                onChanged: (v) =>
                                    setState(() => draft.included = v ?? true),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    AppText(
                                      '${draft.brand} ${draft.strength}',
                                      variant: AppTextVariant.titleMedium,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    AppText(
                                      '${draft.salt} · ${draft.doseCode} · ${draft.form}',
                                      variant: AppTextVariant.bodyMedium,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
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
                                    final period =
                                        NotificationScheduleCalculator.periodLabelForTime(
                                          e.value,
                                        );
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
                                            AppText(
                                              '${formatDoseTime(e.value)} · $period',
                                              variant:
                                                  AppTextVariant.labelMedium,
                                              color: colors.primary,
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
                                      child: AppText(
                                        draft.withFood == 'before_food'
                                            ? 'Before Meal'
                                            : 'After Meal',
                                        variant: AppTextVariant.labelMedium,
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
          AppText(label, variant: AppTextVariant.labelSmall),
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
            child: AppText(
              '$value',
              variant: AppTextVariant.labelLarge,
              fontWeight: FontWeight.w700,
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
