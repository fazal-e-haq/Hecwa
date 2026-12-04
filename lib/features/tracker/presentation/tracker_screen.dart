import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/hecwa_models.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/reminder_time.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/tracker_and_vital_analytics.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/reminder_time_picker.dart';
import '../../../core/widgets/hecwa_illustration.dart';
import 'assistant_tracker_flow.dart';
import 'tracker_date_wheel.dart';

/// Health-item tracker with an interactive calendar strip,
/// adherence ring & streak, Subah/Dopahar/Raat dose logging, exact Android test
/// alarm trigger, and clean Edit / Refill Stock bottom sheets.
class TrackerScreen extends ConsumerStatefulWidget {
  const TrackerScreen({super.key});

  @override
  ConsumerState<TrackerScreen> createState() => _TrackerScreenState();
}

class _TrackerScreenState extends ConsumerState<TrackerScreen> {
  int _selectedDayOffset = 0;

  Future<void> _openAddItem(FamilyProfile profile) async {
    final saved = await AssistantTrackerFlow.open(
      context,
      profile: profile,
      request: const AssistantTrackerRequest(),
    );
    if (!mounted ||
        !saved ||
        ref.read(activeProfileProvider)?.id != profile.id) {
      return;
    }
    AppSnackBar.show(
      context,
      'Item added to Tracker.',
      tone: AppSnackBarTone.success,
    );
  }

  Future<void> _setDoseStatus(
    ScheduledDoseSlot slot,
    DateTime date,
    String nextStatus,
  ) async {
    await ref
        .read(syncServiceProvider)
        .logDoseAction(
          medication: slot.medication,
          date: date,
          slotTime: slot.time,
          nextStatus: nextStatus,
          previousStatus: slot.status,
        );
    ref.invalidate(activeProfileDoseLogsProvider);
    ref.invalidate(activeProfileMedicationsProvider);
    ref.invalidate(unsyncedCountProvider);
  }

  Future<void> _fireTestAlarm(
    List<MedicationRecord> meds,
    FamilyProfile? profile,
  ) async {
    final active = meds.where((m) => m.active).firstOrNull;
    if (active == null) return;
    final fired = await ref
        .read(notificationServiceProvider)
        .showInstantTestReminder(active, profileName: profile?.name);
    if (!mounted) return;
    AppSnackBar.show(
      context,
      fired
          ? 'Test reminder sent.'
          : 'Check your reminder time and notification permissions.',
      tone: fired ? AppSnackBarTone.success : AppSnackBarTone.warning,
    );
  }

  Future<void> _openEditMedicationSheet(
    MedicationRecord med,
    FamilyProfile? profile,
  ) async {
    final times = List<String>.from(med.times);
    var withFood = med.withFood;
    var stock = med.stock;

    await AppBottomSheet.show<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final colors = ctx.colors;
          final tokens = ctx.hecwaColors;
          return AppBottomSheet(
            title: '${med.brand} ${med.strength}',
            subtitle: [
              med.form,
              med.salt,
              med.doseCode,
            ].where((value) => value.trim().isNotEmpty).join(' · '),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AppText(
                    'Reminder Times',
                    variant: AppTextVariant.labelLarge,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ...times.asMap().entries.map((entry) {
                        return BouncyTap(
                          onTap: () async {
                            final parts = entry.value.split(':');
                            final picked = await pickReminderTime(
                              context: ctx,
                              initialTime: TimeOfDay(
                                hour: int.tryParse(parts[0]) ?? 8,
                                minute: parts.length > 1
                                    ? (int.tryParse(parts[1]) ?? 0)
                                    : 0,
                              ),
                            );
                            if (picked != null) {
                              setModalState(() {
                                times[entry.key] =
                                    '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                              });
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.primarySoftTint,
                              borderRadius: BorderRadius.circular(999),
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
                                  formatDoseTime(entry.value),
                                  variant: AppTextVariant.labelMedium,
                                  color: colors.primary,
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                      BouncyTap(
                        onTap: () => setModalState(
                          () => withFood = switch (withFood) {
                            'before_food' => 'after_food',
                            'after_food' => 'anytime',
                            _ => 'before_food',
                          },
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.canvas,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: AppText(switch (withFood) {
                            'before_food' => 'Before Meal',
                            'after_food' => 'After Meal',
                            _ => 'No meal instruction',
                          }, variant: AppTextVariant.labelMedium),
                        ),
                      ),
                    ],
                  ),
                  if (trackerUsesDoseUnitStock(med.form)) ...[
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const AppText(
                                'Remaining Stock',
                                variant: AppTextVariant.labelLarge,
                              ),
                              AppText(
                                '$stock units remaining',
                                variant: AppTextVariant.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                        AppButton.outlined(
                          compact: true,
                          onPressed: () => setModalState(() => stock += 30),
                          icon: LucideIcons.plus,
                          label: 'Refill +30',
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 22),
                  AppButton.primary(
                    expand: true,
                    onPressed: () async {
                      times.sort();
                      await ref
                          .read(syncServiceProvider)
                          .saveMedication(
                            med.copyWith(
                              times: times,
                              withFood: withFood,
                              stock: stock,
                            ),
                            profileName: profile?.name,
                            scheduleReminders: true,
                          );
                      ref.invalidate(activeProfileMedicationsProvider);
                      ref.invalidate(unsyncedCountProvider);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    label: 'Save & Update Reminders',
                  ),
                  const SizedBox(height: 8),
                  AppButton.text(
                    foregroundColor: tokens.dangerForeground,
                    onPressed: () async {
                      await ref
                          .read(syncServiceProvider)
                          .deleteMedication(med.profileId, med.id);
                      ref.invalidate(activeProfileMedicationsProvider);
                      ref.invalidate(totalEstimatedPkrSavingsProvider);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    label: 'Remove Item',
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDoseSlotRow(
    BuildContext context,
    ScheduledDoseSlot slot,
    DateTime selectedDate,
    ColorScheme colors,
    HecwaColors tokens, {
    required bool canLogDose,
  }) {
    final form = slot.medication.form.trim();
    final instruction = slot.medication.withFood == 'anytime'
        ? ''
        : slot.medication.withFood.replaceAll('_', ' ');
    final detail = [
      if (slot.isSkipped) 'Skipped',
      if (form.isNotEmpty) form,
      if (instruction.isNotEmpty) instruction,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          SizedBox(
            width: 74,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(
                  formatDoseTime(slot.time),
                  variant: AppTextVariant.titleSmall,
                  color: slot.isTaken ? tokens.textMuted : colors.primary,
                  fontWeight: FontWeight.w700,
                ),
                AppText(slot.periodLabel, variant: AppTextVariant.labelSmall),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(
                  '${slot.medication.brand} ${slot.medication.strength}',
                  variant: AppTextVariant.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  fontWeight: FontWeight.w700,
                  decoration: slot.isTaken ? TextDecoration.lineThrough : null,
                  color: slot.isTaken ? tokens.textMuted : tokens.textPrimary,
                ),
                const SizedBox(height: 2),
                AppText(
                  detail,
                  variant: AppTextVariant.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  color: slot.isSkipped
                      ? tokens.cautionForeground
                      : tokens.textSecondary,
                ),
              ],
            ),
          ),
          if (canLogDose) ...[
            const SizedBox(width: 4),
            AppIconButton(
              tooltip: slot.isSkipped ? 'Mark Pending' : 'Skip',
              compact: true,
              onPressed: () => _setDoseStatus(
                slot,
                selectedDate,
                slot.isSkipped ? 'pending' : 'skipped',
              ),
              icon: LucideIcons.x,
              iconSize: 16,
              color: slot.isSkipped
                  ? tokens.cautionForeground
                  : tokens.textMuted,
            ),
            BouncyTap(
              scale: 0.88,
              onTap: () => _setDoseStatus(
                slot,
                selectedDate,
                slot.isTaken ? 'pending' : 'taken',
              ),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: slot.isTaken ? colors.primary : tokens.slotBackground,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  LucideIcons.check,
                  size: 17,
                  color: slot.isTaken ? Colors.white : tokens.textMuted,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMedicineRow(
    BuildContext context,
    MedicationRecord med,
    FamilyProfile? activeProfile,
    ColorScheme colors,
    HecwaColors tokens,
  ) {
    final lowStock = med.stock <= 7;
    return InkWell(
      onTap: () => _openEditMedicationSheet(med, activeProfile),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: med.active
                    ? tokens.primarySoftTint
                    : tokens.slotBackground,
                shape: BoxShape.circle,
              ),
              child: Icon(
                med.form.trim().toLowerCase() == 'serum'
                    ? LucideIcons.droplet
                    : LucideIcons.pill,
                size: 18,
                color: med.active ? colors.primary : tokens.textMuted,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppText(
                    '${med.brand} ${med.strength}',
                    variant: AppTextVariant.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    fontWeight: FontWeight.w700,
                  ),
                  const SizedBox(height: 2),
                  AppText(
                    [
                      if (med.form.trim().isNotEmpty) med.form,
                      if (med.salt.trim().isNotEmpty) med.salt,
                      if (med.times.isNotEmpty)
                        med.times.map(formatDoseTime).join(', '),
                    ].join(' · '),
                    variant: AppTextVariant.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    color: tokens.textSecondary,
                  ),
                  const SizedBox(height: 3),
                  if (trackerUsesDoseUnitStock(med.form))
                    AppText(
                      lowStock
                          ? 'Refill soon · ${med.stock} left'
                          : '${med.stock} units left${med.estimatedPkrSavings > 0 ? ' · Save Rs. ${med.estimatedPkrSavings}' : ''}',
                      variant: AppTextVariant.labelSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      color: lowStock
                          ? tokens.cautionForeground
                          : tokens.safeForeground,
                      fontWeight: FontWeight.w600,
                    ),
                ],
              ),
            ),
            AppSwitch(
              value: med.active,
              onChanged: (val) async {
                await ref
                    .read(syncServiceProvider)
                    .saveMedication(
                      med.copyWith(active: val),
                      profileName: activeProfile?.name,
                      scheduleReminders: true,
                    );
                ref.invalidate(activeProfileMedicationsProvider);
                ref.invalidate(totalEstimatedPkrSavingsProvider);
                ref.invalidate(unsyncedCountProvider);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final activeProfile = ref.watch(activeProfileProvider);
    final medsAsync = ref.watch(activeProfileMedicationsProvider);
    final logs =
        ref.watch(activeProfileDoseLogsProvider).valueOrNull ?? const [];
    final colors = context.colors;
    final tokens = context.hecwaColors;
    final today = DateTime.now();
    final selectedDate = trackerDateAt(today, _selectedDayOffset);

    return HecwaResponsiveLayout(
      title: activeProfile != null
          ? '${activeProfile.name.split(' ').first}\'s Schedule'
          : l10n.t('nav_tracker'),
      selectedNavIndex: 1,
      scrollable: medsAsync.hasValue,
      actions: [
        if (activeProfile != null &&
            (medsAsync.valueOrNull?.isNotEmpty ?? false))
          AppIconButton(
            tooltip: 'Add item',
            onPressed: () => _openAddItem(activeProfile),
            icon: LucideIcons.plus,
            color: colors.primary,
          ),
        if (ref.watch(notificationServiceProvider).isSupportedPlatform &&
            (medsAsync.valueOrNull?.any((m) => m.active) ?? false))
          AppIconButton(
            tooltip: 'Test Dose Reminder',
            onPressed: () => _fireTestAlarm(
              medsAsync.valueOrNull ?? const [],
              activeProfile,
            ),
            icon: LucideIcons.bellRing,
            color: colors.primary,
          ),
      ],
      body: medsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: AppText('Unable to load schedule: $e')),
        data: (meds) {
          final summary = TrackerAnalytics.computeSummary(
            medications: meds,
            logs: logs,
            referenceDate: today,
          );
          final selectedSlots = TrackerAnalytics.buildSlotsForDate(
            medications: meds
                .where((item) => trackerItemScheduledOn(item, selectedDate))
                .toList(growable: false),
            logs: logs,
            date: selectedDate,
          );
          final takenOnSelected = selectedSlots.where((s) => s.isTaken).length;
          final lowStockCount = summary.lowStockMeds
              .where((item) => trackerUsesDoseUnitStock(item.form))
              .length;

          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: HecwaBreakpoints.contentMaxWidth(context),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. 3D Horizontal Scroll-Wheel Date Picker (bounded cleanly on big tablets)
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: TrackerDateWheel(
                        today: today,
                        selectedOffset: _selectedDayOffset,
                        onOffsetChanged: (offset) {
                          if (offset != _selectedDayOffset) {
                            setState(() => _selectedDayOffset = offset);
                          }
                        },
                      ),
                    ),
                  ),

                  const SizedBox(height: 18),

                  if (meds.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Column(
                        children: [
                          const HecwaIllustration(
                            artwork: HecwaArtwork.scan,
                            height: 150,
                          ),
                          const SizedBox(height: 16),
                          const AppText(
                            'Nothing scheduled yet',
                            variant: AppTextVariant.titleLarge,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 6),
                          const AppText(
                            'Add a medicine, serum, or other care item, or scan a prescription.',
                            variant: AppTextVariant.bodyMedium,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 18),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              if (activeProfile != null)
                                AppButton.primary(
                                  onPressed: () => _openAddItem(activeProfile),
                                  icon: LucideIcons.plus,
                                  label: 'Add item',
                                ),
                              AppButton.outlined(
                                onPressed: () => context.go('/scan'),
                                icon: LucideIcons.scanLine,
                                label: 'Scan report',
                              ),
                            ],
                          ),
                        ],
                      ),
                    )
                  else ...[
                    // 2. Calm Inline Adherence Bar directly on canvas (no redundant extra card)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 48,
                            height: 48,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                CircularProgressIndicator(
                                  value: summary.completionRatio,
                                  strokeWidth: 4.5,
                                  backgroundColor: tokens.primarySoftTint,
                                  color: colors.primary,
                                ),
                                AppText(
                                  '${summary.completionPercent}%',
                                  variant: AppTextVariant.labelSmall,
                                  color: colors.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                AppText(
                                  '${summary.takenCount} of ${summary.totalCount} doses today',
                                  variant: AppTextVariant.titleMedium,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  fontWeight: FontWeight.w700,
                                ),
                                const SizedBox(height: 3),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 4,
                                  children: [
                                    InlineStatusDot(
                                      label: summary.streakDays > 0
                                          ? '${summary.streakDays}-day streak'
                                          : 'Start streak today',
                                      color: colors.primary,
                                    ),
                                    if (lowStockCount > 0)
                                      InlineStatusDot(
                                        label: '$lowStockCount refill soon',
                                        color: tokens.cautionForeground,
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // 3 & 4. Responsive Single-Column (Mobile/Small Tablet) or
                    //        2-Column Split (Big Tablet/Desktop) with ONE grouped surface per section
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final timelineSection = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: AppText(
                                    _selectedDayOffset == 0
                                        ? 'Today\'s Timeline'
                                        : DateFormat('EEEE, d MMM')
                                              .format(selectedDate),
                                    variant: AppTextVariant.titleMedium,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                AppText(
                                  '$takenOnSelected/${selectedSlots.length} taken',
                                  variant: AppTextVariant.labelMedium,
                                  color: colors.primary,
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            if (selectedSlots.isEmpty)
                              const AppCard(
                                radius: 22,
                                child: AppText(
                                  'No reminders are scheduled for this day.',
                                  variant: AppTextVariant.bodyMedium,
                                ),
                              )
                            else
                              AppCard(
                                radius: 22,
                                padding: EdgeInsets.zero,
                                child: Column(
                                  children: [
                                    for (
                                      var i = 0;
                                      i < selectedSlots.length;
                                      i++
                                    ) ...[
                                      if (i > 0)
                                        const AppDivider(
                                          indent: 16,
                                          endIndent: 16,
                                        ),
                                      _buildDoseSlotRow(
                                        context,
                                        selectedSlots[i],
                                        selectedDate,
                                        colors,
                                        tokens,
                                        canLogDose: _selectedDayOffset <= 0,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                          ],
                        );

                        final medicinesSection = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AppText(
                              'Tracked items (${meds.length})',
                              variant: AppTextVariant.titleMedium,
                              fontWeight: FontWeight.w700,
                            ),
                            const SizedBox(height: 10),
                            AppCard(
                              radius: 22,
                              padding: EdgeInsets.zero,
                              child: Column(
                                children: [
                                  for (var i = 0; i < meds.length; i++) ...[
                                    if (i > 0)
                                      const AppDivider(
                                        indent: 70,
                                        endIndent: 16,
                                      ),
                                    _buildMedicineRow(
                                      context,
                                      meds[i],
                                      activeProfile,
                                      colors,
                                      tokens,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        );

                        if (constraints.maxWidth >= 760) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 5, child: timelineSection),
                              const SizedBox(width: 24),
                              Expanded(flex: 5, child: medicinesSection),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            timelineSection,
                            const SizedBox(height: 24),
                            medicinesSection,
                          ],
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
