import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'add_dose_sheet.dart';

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

  Future<void> _openAddDose(FamilyProfile? profile) async {
    if (profile == null) {
      AppSnackBar.show(context, 'Add a family profile before scheduling a dose.');
      return;
    }
    await AppBottomSheet.show<bool>(
      context: context,
      builder: (_) => AddDoseSheet(profile: profile),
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
            subtitle: '${med.form} · ${med.doseCode}',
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
                          child: AppText(
                            withFood == 'before_food'
                                ? 'Before Meal'
                                : 'After Meal',
                            variant: AppTextVariant.labelMedium,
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
                    label: 'Remove Medication',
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
    HecwaColors tokens,
  ) {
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
                  slot.isSkipped
                      ? 'Skipped · ${slot.medication.doseCode}'
                      : [
                          slot.medication.doseCode,
                          if (slot.medication.withFood != 'anytime')
                            slot.medication.withFood.replaceAll('_', ' '),
                        ].join(' · '),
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
            color: slot.isSkipped ? tokens.cautionForeground : tokens.textMuted,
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
    final lowStock = med.stock > 0 && med.stock <= 7;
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
                med.form.toLowerCase().contains('drip')
                    ? LucideIcons.droplets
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
                    '${med.form} · ${med.times.map(formatDoseTime).join(', ')}',
                    variant: AppTextVariant.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    color: tokens.textSecondary,
                  ),
                  const SizedBox(height: 3),
                  AppText(
                    med.stock == 0
                        ? med.doseCode
                        : lowStock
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
    final selectedDate = today.add(Duration(days: _selectedDayOffset));

    return HecwaResponsiveLayout(
      title: activeProfile != null
          ? '${activeProfile.name.split(' ').first}\'s Schedule'
          : l10n.t('nav_tracker'),
      selectedNavIndex: 1,
      scrollable: medsAsync.hasValue,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      actions: [
        AppIconButton(
          tooltip: 'Add dose',
          onPressed: () => _openAddDose(activeProfile),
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
            medications: meds,
            logs: logs,
            date: selectedDate,
          );
          final takenOnSelected = selectedSlots.where((s) => s.isTaken).length;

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
                      child: _DateWheel3DPicker(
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
                            'No doses scheduled yet',
                            variant: AppTextVariant.titleLarge,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 6),
                          const AppText(
                            'Add a medicine, drip, or other treatment with its dose and reminder times.',
                            variant: AppTextVariant.bodyMedium,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 18),
                          AppButton.primary(
                            onPressed: () => _openAddDose(activeProfile),
                            icon: LucideIcons.plus,
                            label: 'Add a dose',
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
                                  'All schedules are currently paused. Turn on a medicine to resume alarms.',
                                  variant: AppTextVariant.bodyMedium,
                                ),
                              )
                            else
                              AppCard(
                                radius: 22,
                                padding: EdgeInsets.zero,
                                child: Column(
                                  children: [
                                    for (var i = 0; i < selectedSlots.length; i++) ...[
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
                              'Active Medicines (${meds.length})',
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

/// 3D horizontal scroll-wheel date strip.
/// Today's / selected date card sits larger and elevated in the center while
/// neighboring dates curve back in 3D perspective like a tactile wheel.
class _DateWheel3DPicker extends StatefulWidget {
  const _DateWheel3DPicker({
    required this.today,
    required this.selectedOffset,
    required this.onOffsetChanged,
  });

  final DateTime today;
  final int selectedOffset;
  final ValueChanged<int> onOffsetChanged;

  @override
  State<_DateWheel3DPicker> createState() => _DateWheel3DPickerState();
}

class _DateWheel3DPickerState extends State<_DateWheel3DPicker> {
  static const int _daysEachSide = 14;
  static const int _totalDays = _daysEachSide * 2 + 1;
  static const int _todayPage = _daysEachSide;

  PageController? _controller;
  double _viewportFraction = 0.24;
  double _currentPage = _todayPage.toDouble();

  PageController _ensureController(double fraction) {
    final rounded = (fraction * 100).round() / 100.0;
    if (_controller != null && (rounded - _viewportFraction).abs() < 0.02) {
      return _controller!;
    }
    final old = _controller;
    final targetPage = (_todayPage + widget.selectedOffset).clamp(
      0,
      _totalDays - 1,
    );
    _viewportFraction = rounded;
    _currentPage = targetPage.toDouble();
    final created = PageController(
      initialPage: targetPage,
      viewportFraction: _viewportFraction,
    );
    created.addListener(_onWheelScroll);
    _controller = created;
    if (old != null) {
      old.removeListener(_onWheelScroll);
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    return created;
  }

  void _onWheelScroll() {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.hasClients) return;
    final next = ctrl.page ?? _currentPage;
    if ((next - _currentPage).abs() > 0.002) {
      setState(() => _currentPage = next);
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onWheelScroll);
    _controller?.dispose();
    super.dispose();
  }

  void _jumpToPage(int pageIndex) {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.hasClients) return;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (reducedMotion) {
      ctrl.jumpToPage(pageIndex);
    } else {
      ctrl.animateToPage(
        pageIndex,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final colors = context.colors;
    final isDark = context.isDark;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final selectedDate = widget.today.add(
      Duration(days: widget.selectedOffset),
    );
    final wheelHeight = textScale > 1.12 ? 124.0 : 108.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Month header + quick "Today" return chip when scrolled away
        Row(
          children: [
            Expanded(
              child: AppText(
                DateFormat('MMMM yyyy').format(selectedDate),
                variant: AppTextVariant.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                color: tokens.textSecondary,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (widget.selectedOffset != 0)
              BouncyTap(
                scale: 0.94,
                onTap: () => _jumpToPage(_todayPage),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.primarySoftTint,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.rotateCcw,
                        size: 12,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 5),
                      AppText(
                        'Today',
                        variant: AppTextVariant.labelSmall,
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),

        // 3D Cylindrical Horizontal Scroll Wheel
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 360.0;
            final desiredCardWidth = textScale > 1.12 ? 84.0 : 76.0;
            final fraction = (desiredCardWidth / width).clamp(0.15, 0.27);
            final controller = _ensureController(fraction);

            return RepaintBoundary(
              child: SizedBox(
                height: wheelHeight,
                child: PageView.builder(
                  controller: controller,
                  itemCount: _totalDays,
                  physics: const BouncingScrollPhysics(),
                  onPageChanged: (pageIdx) {
                    HapticFeedback.selectionClick();
                    widget.onOffsetChanged(pageIdx - _todayPage);
                  },
                  itemBuilder: (context, pageIdx) {
                    final offset = pageIdx - _todayPage;
                    final date = widget.today.add(Duration(days: offset));
                    final isToday = offset == 0;
                    final delta = (_currentPage - pageIdx).clamp(-3.0, 3.0);
                    final absDelta = delta.abs();
                    final centerFocus = (1.0 - absDelta).clamp(0.0, 1.0);

                    // 3D wheel geometry: center card is significantly larger & flat,
                    // side cards scale down and rotate smoothly along a horizontal cylinder.
                    final scale = (0.72 + centerFocus * 0.32).clamp(0.68, 1.04);
                    final tiltY = (delta * 0.44).clamp(-0.95, 0.95);
                    final dropY = math.min(absDelta * absDelta * 4.2, 18.0);
                    final opacity = (1.0 - absDelta * 0.22).clamp(0.38, 1.0);
                    final isSelected = absDelta < 0.45;

                    return GestureDetector(
                      onTap: () => _jumpToPage(pageIdx),
                      child: Center(
                        child: Opacity(
                          opacity: opacity,
                          child: Transform.translate(
                            offset: Offset(0, dropY),
                            child: Transform(
                              alignment: Alignment.center,
                              transform: Matrix4.identity()
                                ..setEntry(3, 2, 0.0022)
                                ..rotateY(tiltY)
                                ..scaleByDouble(scale, scale, 1.0, 1.0),
                              child: Container(
                                width: desiredCardWidth - 6,
                                height: wheelHeight - 16,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(22),
                                  gradient: isSelected
                                      ? LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [
                                            colors.primary,
                                            tokens.primaryGradientEnd,
                                          ],
                                        )
                                      : null,
                                  color: isSelected
                                      ? null
                                      : tokens.surfaceElevated,
                                  border: Border.all(
                                    color: isSelected
                                        ? Colors.white.withValues(alpha: 0.35)
                                        : (isToday
                                              ? colors.primary.withValues(
                                                  alpha: 0.45,
                                                )
                                              : tokens.subtleBorder),
                                    width: isSelected || isToday ? 1.4 : 1.0,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: isSelected
                                          ? colors.primary.withValues(
                                              alpha: isDark ? 0.42 : 0.32,
                                            )
                                          : tokens.shadowAmbient,
                                      blurRadius: isSelected ? 18 : 10,
                                      offset: Offset(0, isSelected ? 8 : 4),
                                    ),
                                  ],
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        AppText(
                                          DateFormat('E')
                                              .format(date)
                                              .substring(0, 3),
                                          variant: AppTextVariant.labelSmall,
                                          color: isSelected
                                              ? Colors.white.withValues(
                                                  alpha: 0.88,
                                                )
                                              : tokens.textMuted,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        const SizedBox(height: 4),
                                        AppText(
                                          '${date.day}',
                                          variant: isSelected
                                              ? AppTextVariant.titleLarge
                                              : AppTextVariant.titleMedium,
                                          color: isSelected
                                              ? Colors.white
                                              : tokens.textPrimary,
                                          fontWeight: FontWeight.w800,
                                          height: 1.05,
                                        ),
                                        const SizedBox(height: 5),
                                        Container(
                                          width: isToday ? 16 : 5,
                                          height: 4,
                                          decoration: BoxDecoration(
                                            color: isToday
                                                ? (isSelected
                                                      ? Colors.white
                                                      : colors.primary)
                                                : (isSelected
                                                      ? Colors.white.withValues(
                                                          alpha: 0.55,
                                                        )
                                                      : Colors.transparent),
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
