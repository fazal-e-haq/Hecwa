import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/models/diet_guide_models.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/reminder_time.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/services/tracker_and_vital_analytics.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import 'food_guide_detail_sheet.dart';

enum _FoodFilter { all, cooked, fruits, vegetables, limit }

final _foodFilterProvider = StateProvider.autoDispose<_FoodFilter>(
  (ref) => _FoodFilter.all,
);
final _doseExpandedProvider = StateProvider.autoDispose<bool>((ref) => false);

/// Daily care dashboard. The only animated subtree is the hidden dose list,
/// which keeps expansion responsive on low-end phones.
class HomeDashboardScreen extends ConsumerWidget {
  const HomeDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ref.watch(l10nProvider);
    final profile = ref.watch(activeProfileProvider);
    final meds = ref.watch(activeProfileMedicationsProvider).valueOrNull ?? [];
    final logs = ref.watch(activeProfileDoseLogsProvider).valueOrNull ?? [];
    final firstName = _name(profile?.name);
    final foodFilter = ref.watch(_foodFilterProvider);
    final expanded = ref.watch(_doseExpandedProvider);

    final isMobile = HecwaBreakpoints.isMobile(context);
    final hPad = HecwaBreakpoints.horizontalPadding(context);

    return HecwaResponsiveLayout(
      showAppBar: false,
      showAiFab: false,
      selectedNavIndex: 0,
      scrollable: true,
      padding: EdgeInsets.fromLTRB(hPad, 16, hPad, isMobile ? 120 : 28),
      onRefresh: () async {
        await ref.read(familyProfilesProvider.notifier).refreshFromCloud();
        ref.invalidate(activeProfileMedicationsProvider);
        ref.invalidate(activeProfileDoseLogsProvider);
      },
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: HecwaBreakpoints.contentMaxWidth(context),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(
                firstName: firstName,
                profile: profile,
                l10n: l10n,
                onTap: () => context.go('/profile'),
              ),
              const SizedBox(height: 20),
              AppText(
                '${l10n.t('home_feeling_prefix')} $firstName, ${l10n.t('home_feeling_suffix')}',
                variant: AppTextVariant.headlineSmall,
                color: context.hecwaColors.textPrimary,
                fontWeight: FontWeight.w700,
                height: 1.18,
              ),
              const SizedBox(height: 18),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: _QuickActions(l10n: l10n),
                ),
              ),
              const SizedBox(height: 24),
              LayoutBuilder(
                builder: (context, constraints) {
                  final doses = _DoseSection(
                    profile: profile,
                    medications: meds,
                    logs: logs,
                    l10n: l10n,
                    expanded: expanded,
                    onExpanded: (value) =>
                        ref.read(_doseExpandedProvider.notifier).state = value,
                    onToggle: (med, time, status) =>
                        _toggleDose(ref, profile, med, time, status),
                  );
                  final food = _FoodSection(
                    profile: profile,
                    l10n: l10n,
                    selected: foodFilter,
                    onChanged: (value) =>
                        ref.read(_foodFilterProvider.notifier).state = value,
                  );
                  if (constraints.maxWidth < 760) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [doses, const SizedBox(height: 28), food],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 5, child: doses),
                      const SizedBox(width: 28),
                      Expanded(flex: 5, child: food),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _name(String? name) {
    final clean = name?.trim() ?? '';
    return clean.isEmpty ? 'Family' : clean.split(RegExp(r'\s+')).first;
  }

  static Future<void> _toggleDose(
    WidgetRef ref,
    FamilyProfile? profile,
    MedicationRecord medication,
    String time,
    String status,
  ) async {
    if (profile == null) return;
    await ref
        .read(syncServiceProvider)
        .logDoseAction(
          medication: medication,
          date: DateTime.now(),
          slotTime: time,
          nextStatus: status == 'taken' ? 'pending' : 'taken',
          previousStatus: status,
        );
    ref.invalidate(activeProfileDoseLogsProvider);
    ref.invalidate(activeProfileMedicationsProvider);
    ref.invalidate(unsyncedCountProvider);
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.firstName,
    required this.profile,
    required this.l10n,
    required this.onTap,
  });

  final String firstName;
  final FamilyProfile? profile;
  final HecwaL10n l10n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.hecwaColors;
    return Row(
      children: [
        BouncyTap(
          onTap: onTap,
          child: Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tokens.primarySoftTint,
              shape: BoxShape.circle,
            ),
            child: AppText(
              firstName[0].toUpperCase(),
              variant: AppTextVariant.titleLarge,
              color: colors.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: BouncyTap(
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(
                  l10n.t('welcome_back'),
                  variant: AppTextVariant.labelMedium,
                  color: tokens.textSecondary,
                ),
                AppText(
                  profile?.name ?? firstName,
                  variant: AppTextVariant.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  color: tokens.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ],
            ),
          ),
        ),
        AppIconButton(
          tooltip: 'Notifications',
          variant: AppIconButtonVariant.tonal,
          onPressed: () => context.push('/notifications'),
          icon: LucideIcons.bell,
          iconSize: 20,
        ),
      ],
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.l10n});
  final HecwaL10n l10n;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.hecwaColors;
    return Row(
      children: [
        _Action(
          icon: LucideIcons.flaskConical,
          label: l10n.t('lab_report'),
          foreground: tokens.safeForeground,
          background: tokens.safeBackground,
          onTap: () => context.push('/scan'),
        ),
        _Action(
          icon: LucideIcons.activity,
          label: l10n.t('log_vitals'),
          foreground: colors.primary,
          background: tokens.primarySoftTint,
          onTap: () => context.go('/records'),
        ),
        _Action(
          icon: LucideIcons.scanLine,
          label: l10n.t('scan_report'),
          foreground: tokens.offlineBadgeForeground,
          background: tokens.offlineBadgeBackground,
          onTap: () => context.push('/scan'),
        ),
        _Action(
          icon: LucideIcons.calendarCheck,
          label: l10n.t('nav_tracker'),
          foreground: tokens.cautionForeground,
          background: tokens.cautionBackground,
          onTap: () => context.go('/tracker'),
        ),
      ],
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.foreground,
    required this.background,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final Color foreground;
  final Color background;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: BouncyTap(
        scale: 0.9,
        onTap: onTap,
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: background,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: foreground, size: 22),
            ),
            const SizedBox(height: 7),
            AppText(
              label,
              variant: AppTextVariant.labelSmall,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              height: 1.1,
            ),
          ],
        ),
      ),
    );
  }
}

class _DoseSection extends StatelessWidget {
  const _DoseSection({
    required this.profile,
    required this.medications,
    required this.logs,
    required this.l10n,
    required this.expanded,
    required this.onExpanded,
    required this.onToggle,
  });
  final FamilyProfile? profile;
  final List<MedicationRecord> medications;
  final List<DoseLogRecord> logs;
  final HecwaL10n l10n;
  final bool expanded;
  final ValueChanged<bool> onExpanded;
  final Future<void> Function(MedicationRecord, String, String) onToggle;

  @override
  Widget build(BuildContext context) {
    final slots = TrackerAnalytics.buildSlotsForDate(
      medications: medications,
      logs: logs,
      date: DateTime.now(),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: AppText(
                l10n.t('todays_doses'),
                variant: AppTextVariant.titleLarge,
              ),
            ),
            if (slots.length > 1)
              Semantics(
                expanded: expanded,
                child: AppButton.text(
                  onPressed: () => onExpanded(!expanded),
                  label: expanded ? 'Collapse' : 'Expand',
                  compact: true,
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (profile == null || slots.isEmpty)
          AppCard(child: AppText(l10n.t('no_doses_today')))
        else
          _DoseStack(
            slots: slots,
            l10n: l10n,
            expanded: expanded,
            onToggle: onToggle,
          ),
      ],
    );
  }
}

class _DoseStack extends StatelessWidget {
  const _DoseStack({
    required this.slots,
    required this.l10n,
    required this.expanded,
    required this.onToggle,
  });
  final List<ScheduledDoseSlot> slots;
  final HecwaL10n l10n;
  final bool expanded;
  final Future<void> Function(MedicationRecord, String, String) onToggle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final layers = (slots.length - 1).clamp(0, 2);
    final complete = slots.where((slot) => slot.isTaken).length;
    Widget card(ScheduledDoseSlot slot, {bool first = false}) => AppCard(
      key: ValueKey(slot.logId),
      radius: 19,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tokens.primarySoftTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  LucideIcons.pill,
                  color: context.colors.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(
                      '${slot.medication.brand} ${slot.medication.strength}',
                      variant: AppTextVariant.titleMedium,
                    ),
                    AppText(
                      [
                        formatDoseTime(slot.time),
                        slot.periodLabel,
                        if (slot.medication.withFood == 'before_food' ||
                            slot.medication.withFood == 'after_food')
                          l10n.t(slot.medication.withFood),
                        if (slot.isSkipped) 'Skipped',
                      ].join(' · '),
                      variant: AppTextVariant.bodySmall,
                    ),
                  ],
                ),
              ),
              AppIconButton(
                tooltip: slot.isTaken ? 'Mark pending' : 'Mark taken',
                onPressed: () =>
                    onToggle(slot.medication, slot.time, slot.status),
                icon: slot.isTaken
                    ? LucideIcons.circleCheck
                    : LucideIcons.circle,
                color: slot.isTaken
                    ? context.colors.primary
                    : tokens.textSecondary,
              ),
            ],
          ),
          if (first) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: complete / slots.length,
              minHeight: 3,
              borderRadius: BorderRadius.circular(4),
              color: context.colors.primary,
              backgroundColor: tokens.primarySoftTint,
            ),
            const SizedBox(height: 6),
            AppText(
              '$complete/${slots.length} ${l10n.t('doses_complete')}',
              variant: AppTextVariant.labelSmall,
            ),
          ],
        ],
      ),
    );
    late final remaining = Column(
      children: [
        for (final slot in slots.skip(1))
          Padding(padding: const EdgeInsets.only(top: 8), child: card(slot)),
      ],
    );
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: expanded ? 1 : 0),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 340),
        curve: Curves.easeInOutCubic,
        child: card(slots.first, first: true),
        builder: (context, t, front) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                for (int layer = layers; layer > 0; layer--)
                  Positioned(
                    left: 11.0 * layer,
                    right: 11.0 * layer,
                    bottom: (layers - layer) * 8.0 * (1 - t),
                    height: 30,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: Color.lerp(
                          tokens.surfaceElevated,
                          context.colors.primary,
                          .11 * layer,
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.only(bottom: 8.0 * layers * (1 - t)),
                  child: front,
                ),
              ],
            ),
            if (t > 0)
              ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: t,
                  child: IgnorePointer(
                    ignoring: !expanded,
                    child: ExcludeSemantics(
                      excluding: !expanded,
                      child: remaining,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FoodSection extends StatelessWidget {
  const _FoodSection({
    required this.profile,
    required this.l10n,
    required this.selected,
    required this.onChanged,
  });
  final FamilyProfile? profile;
  final HecwaL10n l10n;
  final _FoodFilter selected;
  final ValueChanged<_FoodFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final guide = DietGuide.fromMap(profile?.dietGuide);
    final allItems = _resolveFoodItems(guide, l10n);
    final items = allItems
        .where(
          (item) =>
              selected == _FoodFilter.all ||
              _categoryMatchesFilter(item.category, selected),
        )
        .toList();
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppText(
          l10n.t('food_recommendations'),
          variant: AppTextVariant.titleLarge,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (guide.basedOnSummary.isNotEmpty) ...[
          const SizedBox(height: 2),
          AppText(
            guide.basedOnSummary,
            variant: AppTextVariant.bodySmall,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            color: tokens.textSecondary,
          ),
        ],
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: _FoodFilter.values.map((filter) {
              final active = filter == selected;
              return Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: BouncyTap(
                  scale: .95,
                  onTap: () => onChanged(filter),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: active ? colors.primary : tokens.surfaceElevated,
                      borderRadius: BorderRadius.circular(99),
                      border: active
                          ? null
                          : Border.all(color: tokens.subtleBorder),
                    ),
                    child: AppText(
                      _filterLabel(filter, l10n),
                      variant: AppTextVariant.labelMedium,
                      color: active ? Colors.white : tokens.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 14),
        _FoodCards(
          items: items,
          l10n: l10n,
          profile: profile,
          basedOnSummary: guide.basedOnSummary,
          disclaimer: guide.disclaimer,
        ),
      ],
    );
  }
}

bool _categoryMatchesFilter(FoodCategory category, _FoodFilter filter) =>
    switch (filter) {
      _FoodFilter.all => true,
      _FoodFilter.cooked => category == FoodCategory.cooked,
      _FoodFilter.fruits => category == FoodCategory.fruits,
      _FoodFilter.vegetables => category == FoodCategory.vegetables,
      _FoodFilter.limit => category == FoodCategory.limit,
    };

List<FoodRecommendationItem> _resolveFoodItems(
  DietGuide guide,
  HecwaL10n l10n,
) {
  List<FoodRecommendationItem> withFallback(
    FoodCategory category,
    String fallbackKey,
  ) {
    final existing = guide.itemsFor(category);
    if (existing.isNotEmpty) return existing.take(4).toList();
    return [
      FoodRecommendationItem.fromDynamic(
        l10n.t(fallbackKey),
        category: category,
        index: 0,
      ),
    ];
  }

  return [
    ...withFallback(FoodCategory.cooked, 'food_fallback_cooked'),
    ...withFallback(FoodCategory.fruits, 'food_fallback_fruits'),
    ...withFallback(FoodCategory.vegetables, 'food_fallback_vegetables'),
    ...withFallback(FoodCategory.limit, 'food_fallback_limit'),
  ];
}

class _FoodCards extends StatelessWidget {
  const _FoodCards({
    required this.items,
    required this.l10n,
    required this.profile,
    required this.basedOnSummary,
    required this.disclaimer,
  });
  final List<FoodRecommendationItem> items;
  final HecwaL10n l10n;
  final FamilyProfile? profile;
  final String basedOnSummary;
  final String disclaimer;

  @override
  Widget build(BuildContext context) {
    return FoodRecommendationStackDeck(
      key: ValueKey(items.map((e) => e.id).join('|')),
      items: items,
      l10n: l10n,
      profile: profile,
      basedOnSummary: basedOnSummary,
      disclaimer: disclaimer,
    );
  }
}

String _filterLabel(_FoodFilter filter, HecwaL10n l10n) {
  return switch (filter) {
    _FoodFilter.all => l10n.t('food_all'),
    _FoodFilter.cooked => l10n.t('food_cooked'),
    _FoodFilter.fruits => l10n.t('food_fruits'),
    _FoodFilter.vegetables => l10n.t('food_vegetables'),
    _FoodFilter.limit => l10n.t('food_limit'),
  };
}
