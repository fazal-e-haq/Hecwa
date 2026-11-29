import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/tracker_and_vital_analytics.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 6 — Complete Medicine Tracker with 7-day interactive calendar strip,
/// adherence ring & streak, Subah/Dopahar/Raat dose logging, exact Android test
/// alarm trigger, and clean Edit / Refill Stock bottom sheets.
class TrackerScreen extends ConsumerStatefulWidget {
  const TrackerScreen({super.key});

  @override
  ConsumerState<TrackerScreen> createState() => _TrackerScreenState();
}

class _TrackerScreenState extends ConsumerState<TrackerScreen> {
  int _selectedDayOffset = 0;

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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          fired
              ? 'Sent interactive Android reminder for ${active.brand} — try Taken, Snooze 15m, or Skip!'
              : 'Interactive alarm notifications run natively on Android; Web stays synced in real time.',
        ),
      ),
    );
  }

  Future<void> _openEditMedicationSheet(
    MedicationRecord med,
    FamilyProfile? profile,
  ) async {
    final times = List<String>.from(med.times);
    var withFood = med.withFood;
    var stock = med.stock;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final colors = ctx.colors;
          final tokens = ctx.hecwaColors;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              14,
              24,
              MediaQuery.of(ctx).viewInsets.bottom + 28,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SheetHandle(),
                  Text(
                    '${med.brand} ${med.strength}',
                    style: ctx.textStyles.headlineSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${med.salt} · ${med.doseCode}',
                    style: ctx.textStyles.bodyMedium,
                  ),
                  const SizedBox(height: 18),
                  Text('Reminder Times', style: ctx.textStyles.labelLarge),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ...times.asMap().entries.map((entry) {
                        return BouncyTap(
                          onTap: () async {
                            final parts = entry.value.split(':');
                            final picked = await showTimePicker(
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
                                Text(
                                  entry.value,
                                  style: ctx.textStyles.labelMedium?.copyWith(
                                    color: colors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                      BouncyTap(
                        onTap: () => setModalState(
                          () => withFood = withFood == 'before_food'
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
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            withFood == 'before_food'
                                ? 'Before Meal'
                                : 'After Meal',
                            style: ctx.textStyles.labelMedium,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Remaining Stock',
                              style: ctx.textStyles.labelLarge,
                            ),
                            Text(
                              '$stock units remaining',
                              style: ctx.textStyles.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => setModalState(() => stock += 30),
                        icon: const Icon(LucideIcons.plus, size: 16),
                        label: const Text('Refill +30'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  FilledButton(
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
                    child: const Text('Save & Update Reminders'),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () async {
                      await ref
                          .read(syncServiceProvider)
                          .deleteMedication(med.profileId, med.id);
                      ref.invalidate(activeProfileMedicationsProvider);
                      ref.invalidate(totalEstimatedPkrSavingsProvider);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    child: Text(
                      'Remove Medication',
                      style: TextStyle(color: tokens.dangerForeground),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final activeProfile = ref.watch(activeProfileProvider);
    final medsAsync = ref.watch(activeProfileMedicationsProvider);
    final logs = ref.watch(activeProfileDoseLogsProvider).valueOrNull ?? const [];
    final colors = context.colors;
    final tokens = context.hecwaColors;
    final today = DateTime.now();
    final selectedDate = today.add(Duration(days: _selectedDayOffset));

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        title: Text(
          activeProfile != null
              ? '${activeProfile.name.split(' ').first}\'s Schedule'
              : l10n.t('nav_tracker'),
        ),
        actions: [
          if (!kIsWeb &&
              (medsAsync.valueOrNull?.any((m) => m.active) ?? false))
            IconButton(
              tooltip: 'Test Dose Reminder',
              onPressed: () =>
                  _fireTestAlarm(medsAsync.valueOrNull ?? const [], activeProfile),
              icon: Icon(LucideIcons.bellRing, size: 20, color: colors.primary),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: medsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Unable to load schedule: $e')),
        data: (meds) {
          final summary = TrackerAnalytics.computeSummary(
            medications: meds,
            logs: logs,
            referenceDate: today,
          );
          final selectedSlots = TrackerAnalytics.buildSlotsForDate(
            medications: meds,
            logs: logs,
            date: selectedDate,
          );
          final takenOnSelected = selectedSlots.where((s) => s.isTaken).length;

          return ListView(
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 120),
            children: [
              // 1. Dribbble 7-Day Horizontal Calendar Strip
              SizedBox(
                height: 76,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: 7,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (_, i) {
                    final offset = i - 2;
                    final date = today.add(Duration(days: offset));
                    final selected = offset == _selectedDayOffset;
                    return BouncyTap(
                      scale: 0.94,
                      onTap: () => setState(() => _selectedDayOffset = offset),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        width: 54,
                        decoration: BoxDecoration(
                          color: selected
                              ? colors.primary
                              : tokens.surfaceElevated,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: selected
                                  ? colors.primary.withValues(alpha: 0.25)
                                  : tokens.shadowAmbient,
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              DateFormat('E').format(date).substring(0, 3),
                              style: context.textStyles.labelSmall?.copyWith(
                                color: selected
                                    ? Colors.white.withValues(alpha: 0.85)
                                    : tokens.textMuted,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${date.day}',
                              style: context.textStyles.titleMedium?.copyWith(
                                color: selected
                                    ? Colors.white
                                    : tokens.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 20),

              if (meds.isEmpty)
                HecwaSurface(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      const HecwaAssetSlot(
                        assetPath: 'assets/illustrations/empty_records.png',
                        label: 'No Active Reminders Yet',
                        dimensionsHint: '400×300',
                        width: 220,
                        height: 150,
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'No medications scheduled yet',
                        style: context.textStyles.titleLarge,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Scan a prescription to review and confirm Subah, Dopahar & Raat reminders.',
                        textAlign: TextAlign.center,
                        style: context.textStyles.bodyMedium,
                      ),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: () => context.go('/scan'),
                        icon: const Icon(LucideIcons.scanLine, size: 18),
                        label: const Text('Scan Parchi'),
                      ),
                    ],
                  ),
                )
              else ...[
                // 2. Serene Adherence & Streak Summary Surface (Single Flat White Card)
                FadeSlideIn(
                  child: HecwaSurface(
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 52,
                          height: 52,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              CircularProgressIndicator(
                                value: summary.completionRatio,
                                strokeWidth: 5,
                                backgroundColor: tokens.primarySoftTint,
                                color: colors.primary,
                              ),
                              Text(
                                '${summary.completionPercent}%',
                                style: context.textStyles.labelSmall?.copyWith(
                                  color: colors.primary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${summary.takenCount} of ${summary.totalCount} doses today',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.textStyles.titleMedium,
                              ),
                              const SizedBox(height: 4),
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
                                  if (summary.lowStockMeds.isNotEmpty)
                                    InlineStatusDot(
                                      label:
                                          '${summary.lowStockMeds.length} refill soon',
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
                ),

                const SizedBox(height: 24),

                // 3. Selected Day's Subah / Dopahar / Raat Timeline
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _selectedDayOffset == 0
                            ? 'Today\'s Timeline'
                            : DateFormat('EEEE, d MMM').format(selectedDate),
                        style: context.textStyles.titleLarge,
                      ),
                    ),
                    Text(
                      '$takenOnSelected/${selectedSlots.length} taken',
                      style: context.textStyles.labelMedium?.copyWith(
                        color: colors.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (selectedSlots.isEmpty)
                  HecwaSurface(
                    child: Text(
                      'All schedules are currently paused. Turn on a medicine below to resume alarms.',
                      style: context.textStyles.bodyMedium,
                    ),
                  )
                else
                  ...selectedSlots.map((slot) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: HecwaSurface(
                        radius: 22,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 15,
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 56,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    slot.time,
                                    style: context.textStyles.titleMedium
                                        ?.copyWith(
                                          color: slot.isTaken
                                              ? tokens.textMuted
                                              : colors.primary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                  Text(
                                    slot.periodLabel,
                                    style: context.textStyles.labelSmall,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${slot.medication.brand} ${slot.medication.strength}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textStyles.titleMedium
                                        ?.copyWith(
                                          decoration: slot.isTaken
                                              ? TextDecoration.lineThrough
                                              : null,
                                          color: slot.isTaken
                                              ? tokens.textMuted
                                              : tokens.textPrimary,
                                        ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    slot.isSkipped
                                        ? 'Skipped · ${slot.medication.salt}'
                                        : '${slot.medication.salt} · ${slot.medication.withFood.replaceAll('_', ' ')}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textStyles.bodyMedium
                                        ?.copyWith(
                                          color: slot.isSkipped
                                              ? tokens.cautionForeground
                                              : tokens.textSecondary,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Tooltip(
                              message: slot.isSkipped ? 'Mark Pending' : 'Skip',
                              child: IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () => _setDoseStatus(
                                  slot,
                                  selectedDate,
                                  slot.isSkipped ? 'pending' : 'skipped',
                                ),
                                icon: Icon(
                                  LucideIcons.x,
                                  size: 17,
                                  color: slot.isSkipped
                                      ? tokens.cautionForeground
                                      : tokens.textMuted,
                                ),
                              ),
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
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: slot.isTaken
                                      ? colors.primary
                                      : tokens.canvas,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  LucideIcons.check,
                                  size: 18,
                                  color: slot.isTaken
                                      ? Colors.white
                                      : tokens.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),

                const SizedBox(height: 22),

                // 4. Active Medicines & Refill Management
                Text(
                  'Active Medicines (${meds.length})',
                  style: context.textStyles.titleLarge,
                ),
                const SizedBox(height: 12),

                ...meds.asMap().entries.map((entry) {
                  final med = entry.value;
                  final lowStock = med.stock <= 7;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: FadeSlideIn(
                      delay: Duration(milliseconds: entry.key * 45),
                      child: HecwaSurface(
                        radius: 22,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 16,
                        ),
                        onTap: () => _openEditMedicationSheet(med, activeProfile),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: med.active
                                    ? tokens.primarySoftTint
                                    : tokens.canvas,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                LucideIcons.pill,
                                size: 20,
                                color: med.active
                                    ? colors.primary
                                    : tokens.textMuted,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${med.brand} ${med.strength}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textStyles.titleMedium,
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${med.salt} · ${med.times.join(', ')}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textStyles.bodyMedium,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    lowStock
                                        ? 'Refill soon · ${med.stock} left'
                                        : '${med.stock} units left${med.estimatedPkrSavings > 0 ? ' · Save Rs. ${med.estimatedPkrSavings}' : ''}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.textStyles.labelSmall
                                        ?.copyWith(
                                          color: lowStock
                                              ? tokens.cautionForeground
                                              : tokens.safeForeground,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              activeThumbColor: colors.primary,
                              value: med.active,
                              onChanged: (val) async {
                                await ref
                                    .read(syncServiceProvider)
                                    .saveMedication(
                                      med.copyWith(active: val),
                                      profileName: activeProfile?.name,
                                      scheduleReminders: true,
                                    );
                                ref.invalidate(
                                  activeProfileMedicationsProvider,
                                );
                                ref.invalidate(
                                  totalEstimatedPkrSavingsProvider,
                                );
                                ref.invalidate(unsyncedCountProvider);
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],

              const SizedBox(height: 16),
              SubtleDisclaimerText(text: l10n.t('disclaimer')),
            ],
          );
        },
      ),
    );
  }
}
