import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 2 — Zero-Chat-Clutter Clinical Home Dashboard.
/// Features Family Profile Switcher, Online/Offline AI badge, Total PKR Saved,
/// interactive Today's Doses (Subah/Dopahar/Raat) checklist, and tactile care tiles.
class HomeDashboardScreen extends ConsumerWidget {
  const HomeDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ref.watch(l10nProvider);
    final isOnline = ref.watch(connectivityOnlineProvider).valueOrNull ?? true;
    final profilesAsync = ref.watch(familyProfilesProvider);
    final activeProfile = ref.watch(activeProfileProvider);
    final medsAsync = ref.watch(activeProfileMedicationsProvider);
    final logsAsync = ref.watch(activeProfileDoseLogsProvider);
    final totalSavingsAsync = ref.watch(totalEstimatedPkrSavingsProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: RefreshIndicator(
          color: colors.primary,
          onRefresh: () async {
            await ref.read(familyProfilesProvider.notifier).refreshFromCloud();
            ref.invalidate(activeProfileMedicationsProvider);
            ref.invalidate(activeProfileDoseLogsProvider);
            ref.invalidate(totalEstimatedPkrSavingsProvider);
          },
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    // Header: Brand + Online/Offline AI Badge + Emergency 1122
                    FadeSlideIn(
                      child: Row(
                        children: [
                          const HecwaLogoMark(size: 40),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.t('app_name'),
                                  style: context.textStyles.titleLarge?.copyWith(
                                    color: colors.primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  l10n.t('tagline'),
                                  style: context.textStyles.labelMedium,
                                ),
                              ],
                            ),
                          ),
                          StatusPillBadge(
                            label: isOnline
                                ? l10n.t('cloud_gemini')
                                : l10n.t('offline_gemma'),
                            tone: isOnline
                                ? ClinicalTone.primary
                                : ClinicalTone.offline,
                            icon: isOnline
                                ? Icons.cloud_done_outlined
                                : Icons.memory_rounded,
                            compact: true,
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: () => context.go('/assistant'),
                            borderRadius: BorderRadius.circular(999),
                            child: const StatusPillBadge(
                              label: '1122',
                              tone: ClinicalTone.danger,
                              icon: Icons.emergency_outlined,
                              compact: true,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 18),

                    // Family Profile Switcher (Self, Ammi, Abbu)
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 60),
                      child: profilesAsync.when(
                        loading: () => const LinearProgressIndicator(),
                        error: (e, _) => ClinicalCard(
                          child: Text('Could not load profiles: $e'),
                        ),
                        data: (profiles) {
                          if (profiles.isEmpty) {
                            return ClinicalCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'No family profiles yet',
                                    style: context.textStyles.titleMedium,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Add yourself, Ammi, or Abbu — or load our realistic Pakistani demo household.',
                                    style: context.textStyles.bodyMedium,
                                  ),
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    children: [
                                      FilledButton.icon(
                                        onPressed: () => context.go('/profile'),
                                        icon: const Icon(Icons.person_add_alt_1),
                                        label: Text(l10n.t('add_member')),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () => ref
                                            .read(familyProfilesProvider.notifier)
                                            .seedDemoHousehold(),
                                        icon: const Icon(Icons.bolt_rounded),
                                        label: const Text('Seed Ammi Demo'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          }

                          return SizedBox(
                            height: 54,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: profiles.length + 1,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, index) {
                                if (index == profiles.length) {
                                  return ActionChip(
                                    avatar: Icon(
                                      Icons.add_rounded,
                                      size: 18,
                                      color: colors.primary,
                                    ),
                                    label: Text(l10n.t('add_member')),
                                    onPressed: () => context.go('/profile'),
                                  );
                                }
                                final profile = profiles[index];
                                final isSelected =
                                    profile.id == activeProfile?.id;
                                return ChoiceChip(
                                  selected: isSelected,
                                  showCheckmark: false,
                                  avatar: CircleAvatar(
                                    radius: 12,
                                    backgroundColor: isSelected
                                        ? colors.primary
                                        : colors.surfaceContainer,
                                    foregroundColor: isSelected
                                        ? colors.onPrimary
                                        : tokens.textPrimary,
                                    child: Text(
                                      profile.name.isNotEmpty
                                          ? profile.name[0].toUpperCase()
                                          : 'F',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  label: Text(
                                    '${profile.name.split(' ').first} (${profile.relation})',
                                  ),
                                  side: BorderSide(
                                    color: isSelected
                                        ? colors.primary
                                        : tokens.cardBorder,
                                    width: isSelected ? 1.8 : 1,
                                  ),
                                  onSelected: (_) {
                                    ref
                                        .read(activeProfileIdProvider.notifier)
                                        .state = profile.id;
                                  },
                                );
                              },
                            ),
                          );
                        },
                      ),
                    ),

                    if (activeProfile != null) ...[
                      const SizedBox(height: 14),
                      // Active Profile Clinical Context Strip + PKR Savings Highlight
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 110),
                        child: _ProfileSavingsCard(
                          profile: activeProfile,
                          savingsPkr: totalSavingsAsync.valueOrNull ?? 0,
                          savingsLabel: l10n.t('total_pkr_saved'),
                          onExploreMedicines: () => context.go('/scan'),
                        ),
                      ),
                    ],

                    const SizedBox(height: 20),

                    // Tactile Quick Care Action Tiles
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 150),
                      child: Text(
                        l10n.t('quick_actions'),
                        style: context.textStyles.titleLarge,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 180),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final crossAxisCount =
                              constraints.maxWidth >= 760 ? 5 : 2;
                          final tiles = [
                            _ActionTileData(
                              title: l10n.t('scan_parchi'),
                              subtitle: l10n.t('scan_parchi_sub'),
                              icon: Icons.document_scanner_rounded,
                              tone: ClinicalTone.primary,
                              onTap: () => context.go('/scan'),
                            ),
                            _ActionTileData(
                              title: l10n.t('lab_report'),
                              subtitle: l10n.t('lab_report_sub'),
                              icon: Icons.biotech_outlined,
                              tone: ClinicalTone.safe,
                              onTap: () => context.go('/scan'),
                            ),
                            _ActionTileData(
                              title: l10n.t('log_vitals'),
                              subtitle: l10n.t('log_vitals_sub'),
                              icon: Icons.monitor_heart_outlined,
                              tone: ClinicalTone.caution,
                              onTap: () => context.go('/records'),
                            ),
                            _ActionTileData(
                              title: l10n.t('sehat_assistant'),
                              subtitle: l10n.t('sehat_assistant_sub'),
                              icon: Icons.mic_none_rounded,
                              tone: ClinicalTone.offline,
                              onTap: () => context.go('/assistant'),
                            ),
                            _ActionTileData(
                              title: l10n.t('find_care'),
                              subtitle: l10n.t('find_care_sub'),
                              icon: Icons.local_hospital_outlined,
                              tone: ClinicalTone.danger,
                              onTap: () => context.go('/assistant'),
                            ),
                          ];

                          return GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: tiles.length,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: crossAxisCount,
                                  mainAxisSpacing: 10,
                                  crossAxisSpacing: 10,
                                  childAspectRatio:
                                      constraints.maxWidth >= 760 ? 1.1 : 1.38,
                                ),
                            itemBuilder: (_, idx) =>
                                _CareActionTile(data: tiles[idx]),
                          );
                        },
                      ),
                    ),

                    const SizedBox(height: 22),

                    // Today's Doses Checklist (Subah / Dopahar / Raat)
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 220),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              l10n.t('todays_doses'),
                              style: context.textStyles.titleLarge,
                            ),
                          ),
                          TextButton(
                            onPressed: () => context.go('/tracker'),
                            child: Text(l10n.t('nav_tracker')),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    FadeSlideIn(
                      delay: const Duration(milliseconds: 250),
                      child: _TodaysDosesChecklist(
                        profile: activeProfile,
                        medications: medsAsync.valueOrNull ?? const [],
                        logs: logsAsync.valueOrNull ?? const [],
                        onLogDose: (med, slotTime, status) async {
                          if (activeProfile == null) return;
                          final now = DateTime.now();
                          final dateKey =
                              '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
                          final log = DoseLogRecord(
                            id: 'log_${med.id}_${dateKey}_${slotTime.replaceAll(':', '')}',
                            profileId: activeProfile.id,
                            medId: med.id,
                            scheduledAt: now.millisecondsSinceEpoch,
                            status: status,
                            takenAt: status == 'taken'
                                ? now.millisecondsSinceEpoch
                                : null,
                            updatedAt: now.millisecondsSinceEpoch,
                          );
                          await ref.read(syncServiceProvider).saveDoseLog(log);
                          ref.invalidate(activeProfileDoseLogsProvider);
                        },
                      ),
                    ),

                    const SizedBox(height: 20),
                    MedicalDisclaimerBanner(text: l10n.t('disclaimer')),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileSavingsCard extends StatelessWidget {
  const _ProfileSavingsCard({
    required this.profile,
    required this.savingsPkr,
    required this.savingsLabel,
    required this.onExploreMedicines,
  });

  final FamilyProfile profile;
  final int savingsPkr;
  final String savingsLabel;
  final VoidCallback onExploreMedicines;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return ClinicalCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: tokens.primarySoftTint,
                foregroundColor: colors.primary,
                child: Text(
                  profile.name.isNotEmpty ? profile.name[0].toUpperCase() : 'H',
                  style: context.textStyles.titleMedium?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(profile.name, style: context.textStyles.titleMedium),
                    Text(
                      '${profile.relation} · Age ${profile.age} · ${profile.preferredLanguage.toUpperCase()}',
                      style: context.textStyles.bodyMedium,
                    ),
                  ],
                ),
              ),
              if (profile.allergies.isNotEmpty)
                StatusPillBadge(
                  label: 'Allergy: ${profile.allergies.first}',
                  tone: ClinicalTone.danger,
                  icon: Icons.warning_amber_rounded,
                  compact: true,
                ),
            ],
          ),
          if (profile.conditions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: profile.conditions
                  .map(
                    (c) => StatusPillBadge(
                      label: c,
                      tone: ClinicalTone.primary,
                      compact: true,
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 14),
          const Divider(),
          const SizedBox(height: 12),
          InkWell(
            onTap: onExploreMedicines,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: tokens.safeBackground,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: tokens.safeForeground.withValues(alpha: 0.2),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.savings_outlined, color: tokens.safeForeground),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          savingsLabel,
                          style: context.textStyles.labelMedium?.copyWith(
                            color: tokens.safeForeground,
                          ),
                        ),
                        Text(
                          'Rs. $savingsPkr / pack via verified PK same-salt brands',
                          style: context.textStyles.titleMedium?.copyWith(
                            color: tokens.safeForeground,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: tokens.safeForeground,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionTileData {
  const _ActionTileData({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.tone,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final ClinicalTone tone;
  final VoidCallback onTap;
}

class _CareActionTile extends StatelessWidget {
  const _CareActionTile({required this.data});

  final _ActionTileData data;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final colors = context.colors;

    final (fg, bg) = switch (data.tone) {
      ClinicalTone.primary => (colors.primary, tokens.primarySoftTint),
      ClinicalTone.safe => (tokens.safeForeground, tokens.safeBackground),
      ClinicalTone.caution => (
        tokens.cautionForeground,
        tokens.cautionBackground,
      ),
      ClinicalTone.danger => (tokens.dangerForeground, tokens.dangerBackground),
      ClinicalTone.offline => (
        tokens.offlineBadgeForeground,
        tokens.offlineBadgeBackground,
      ),
    };

    return ClinicalCard(
      onTap: data.onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(data.icon, color: fg, size: 22),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                data.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.textStyles.titleMedium,
              ),
              const SizedBox(height: 2),
              Text(
                data.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.textStyles.bodyMedium?.copyWith(fontSize: 12),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TodaysDosesChecklist extends StatelessWidget {
  const _TodaysDosesChecklist({
    required this.profile,
    required this.medications,
    required this.logs,
    required this.onLogDose,
  });

  final FamilyProfile? profile;
  final List<MedicationRecord> medications;
  final List<DoseLogRecord> logs;
  final Future<void> Function(
    MedicationRecord med,
    String time,
    String status,
  )
  onLogDose;

  @override
  Widget build(BuildContext context) {
    final activeMeds = medications.where((m) => m.active).toList();
    if (profile == null || activeMeds.isEmpty) {
      return ClinicalCard(
        child: Row(
          children: [
            Icon(Icons.medication_outlined, color: context.colors.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'No active scheduled doses for this profile yet. Scan a parchi to draft & confirm reminders.',
                style: context.textStyles.bodyMedium,
              ),
            ),
          ],
        ),
      );
    }

    final now = DateTime.now();
    final dateKey =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';

    final slots = <(MedicationRecord, String, String)>[];
    for (final med in activeMeds) {
      for (final time in med.times) {
        final period = _periodLabel(time);
        slots.add((med, time, period));
      }
    }
    slots.sort((a, b) => a.$2.compareTo(b.$2));

    return Column(
      children: slots.map((slot) {
        final med = slot.$1;
        final time = slot.$2;
        final period = slot.$3;
        final logId = 'log_${med.id}_${dateKey}_${time.replaceAll(':', '')}';
        final matchingLog = logs.where((l) => l.id == logId).firstOrNull;
        final status = matchingLog?.status ?? 'pending';
        final tokens = context.hecwaColors;

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: ClinicalCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: status == 'taken'
                        ? tokens.safeBackground
                        : status == 'skipped'
                        ? tokens.cautionBackground
                        : tokens.primarySoftTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    status == 'taken'
                        ? Icons.check_circle_rounded
                        : status == 'skipped'
                        ? Icons.skip_next_rounded
                        : Icons.schedule_rounded,
                    color: status == 'taken'
                        ? tokens.safeForeground
                        : status == 'skipped'
                        ? tokens.cautionForeground
                        : context.colors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${med.brand} ${med.strength}',
                        style: context.textStyles.titleMedium,
                      ),
                      Text(
                        '$period · $time · ${med.salt} (${med.withFood.replaceAll('_', ' ')})',
                        style: context.textStyles.bodyMedium?.copyWith(
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                if (status == 'taken')
                  const StatusPillBadge(
                    label: 'Taken',
                    tone: ClinicalTone.safe,
                    compact: true,
                  )
                else
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Mark Taken',
                        onPressed: () => onLogDose(med, time, 'taken'),
                        icon: Icon(
                          Icons.check_circle_outline_rounded,
                          color: tokens.safeForeground,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Skip Dose',
                        onPressed: () => onLogDose(med, time, 'skipped'),
                        icon: Icon(
                          Icons.close_rounded,
                          color: tokens.cautionForeground,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  String _periodLabel(String hhmm) {
    final hour = int.tryParse(hhmm.split(':').first) ?? 8;
    if (hour < 12) return 'Subah';
    if (hour < 17) return 'Dopahar';
    return 'Raat';
  }
}
