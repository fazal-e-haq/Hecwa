import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/models/hecwa_models.dart';
import '../../../core/services/places_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';
import 'hecwa_pendulum_hero.dart';

/// Screen 2 — Viral Interactive Swinging-Logo Pendulum Hero + Calm Clinical Care Sheet.
/// Adapts seamlessly across Desktop Web (full-bleed hero + floating dark top nav pill)
/// and Mobile App (two-tier hero header + Soft Mist Daily Care sheet below).
class HomeDashboardScreen extends ConsumerStatefulWidget {
  const HomeDashboardScreen({super.key});

  @override
  ConsumerState<HomeDashboardScreen> createState() =>
      _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends ConsumerState<HomeDashboardScreen> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _careSectionKey = GlobalKey();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToCareSection() {
    final target = _careSectionKey.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final isOnline = ref.watch(connectivityOnlineProvider).valueOrNull ?? true;
    final profiles = ref.watch(familyProfilesProvider).valueOrNull ?? const [];
    final activeProfile = ref.watch(activeProfileProvider);
    final meds =
        ref.watch(activeProfileMedicationsProvider).valueOrNull ?? const [];
    final logs =
        ref.watch(activeProfileDoseLogsProvider).valueOrNull ?? const [];
    final unsyncedCount = ref.watch(unsyncedCountProvider).valueOrNull ?? 0;
    final savingsPkr =
        ref.watch(totalEstimatedPkrSavingsProvider).valueOrNull ?? 0;

    final colors = context.colors;
    final tokens = context.hecwaColors;
    final activeFirstName =
        activeProfile?.name.split(' ').first ?? 'Family';
    final isDesktop = MediaQuery.sizeOf(context).width >= 860;

    final scanCard = FadeSlideIn(
      delay: const Duration(milliseconds: 90),
      child: BouncyTap(
        scale: 0.985,
        onTap: () => context.go('/scan'),
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [colors.primary, tokens.primaryGradientEnd],
            ),
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: colors.primary.withValues(alpha: 0.22),
                blurRadius: 26,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.t('scan_parchi'),
                      style: context.textStyles.headlineSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      savingsPkr > 0
                          ? 'Rs. $savingsPkr potential PKR savings found across active meds'
                          : 'Understand handwritten Rx & lab slips in your language',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.textStyles.bodyMedium?.copyWith(
                        color: Colors.white.withValues(alpha: 0.88),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Scan Now',
                            style: context.textStyles.labelLarge?.copyWith(
                              color: colors.primary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            LucideIcons.arrowRight,
                            size: 16,
                            color: colors.primary,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              const HecwaAssetSlot(
                assetPath: 'assets/illustrations/home_hero_scan.png',
                label: 'Scan Art',
                dimensionsHint: '240×240',
                width: 92,
                height: 92,
                radius: 22,
                darkOnEmerald: true,
                compact: true,
              ),
            ],
          ),
        ),
      ),
    );

    final dosesSection = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FadeSlideIn(
          delay: const Duration(milliseconds: 140),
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
                child: const Text('See all'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (profiles.isEmpty)
          HecwaSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Set up your family care vault',
                  style: context.textStyles.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  'Add Ammi, Abbu, or yourself — or load our realistic Pakistani demo family in one tap.',
                  style: context.textStyles.bodyMedium,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => ref
                      .read(familyProfilesProvider.notifier)
                      .seedDemoHousehold(),
                  child: const Text('Load Ammi Demo Household'),
                ),
              ],
            ),
          )
        else
          _CleanDoseList(
            profile: activeProfile,
            medications: meds,
            logs: logs,
            onToggleDose: (med, slotTime, currentStatus) async {
              if (activeProfile == null) return;
              final nextStatus =
                  currentStatus == 'taken' ? 'pending' : 'taken';
              await ref
                  .read(syncServiceProvider)
                  .logDoseAction(
                    medication: med,
                    date: DateTime.now(),
                    slotTime: slotTime,
                    nextStatus: nextStatus,
                    previousStatus: currentStatus,
                  );
              ref.invalidate(activeProfileDoseLogsProvider);
              ref.invalidate(activeProfileMedicationsProvider);
              ref.invalidate(unsyncedCountProvider);
            },
          ),
      ],
    );

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: RefreshIndicator(
        color: colors.primary,
        onRefresh: () async {
          await ref.read(familyProfilesProvider.notifier).refreshFromCloud();
          ref.invalidate(activeProfileMedicationsProvider);
          ref.invalidate(activeProfileDoseLogsProvider);
          ref.invalidate(totalEstimatedPkrSavingsProvider);
        },
        child: SingleChildScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Full-Bleed Viral Swinging-Logo Pendulum Hero Stage
              HecwaPendulumHero(
                l10n: l10n,
                isOnline: isOnline,
                unsyncedCount: unsyncedCount,
                activeFirstName: activeFirstName,
                activeRelation: activeProfile?.relation ?? 'Switch',
                savingsPkr: savingsPkr,
                onNavigate: (route) => context.go(route),
                onSwitchProfile: () => _openFamilySwitcherSheet(
                  context,
                  ref,
                  profiles,
                  activeProfile,
                ),
                onEmergency1122: () => _openEmergencySheet(context),
                onScrollToCare: _scrollToCareSection,
              ),

              // 2. Rising Calm Clinical Soft-Mist Daily Care Sheet
              Transform.translate(
                offset: const Offset(0, -22),
                child: Container(
                  key: _careSectionKey,
                  decoration: BoxDecoration(
                    color: tokens.canvas,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(32),
                    ),
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1080),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          isDesktop ? 36 : 22,
                          14,
                          isDesktop ? 36 : 22,
                          isDesktop ? 56 : 120,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Subtle editorial sheet handle
                            Center(
                              child: Container(
                                width: 38,
                                height: 4,
                                margin: const EdgeInsets.only(bottom: 18),
                                decoration: BoxDecoration(
                                  color: tokens.dividerSubtle,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),

                            // Care Status Heading + Subtle Allergy Guard Whisper
                            FadeSlideIn(
                              child: Wrap(
                                spacing: 12,
                                runSpacing: 10,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      InlineStatusDot(
                                        label: !isOnline
                                            ? (unsyncedCount > 0
                                                  ? '${l10n.t('offline_gemma')} · $unsyncedCount queued'
                                                  : l10n.t('offline_gemma'))
                                            : l10n.t('cloud_gemini'),
                                        color: isOnline
                                            ? colors.primary
                                            : tokens.offlineBadgeForeground,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        activeProfile != null
                                            ? '$activeFirstName\'s Care'
                                            : l10n.t('app_name'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            context.textStyles.headlineMedium,
                                      ),
                                    ],
                                  ),
                                  if (activeProfile != null &&
                                      activeProfile.allergies.isNotEmpty)
                                    SemanticTag(
                                      label:
                                          'Allergy: ${activeProfile.allergies.first}',
                                      tone: ClinicalTone.danger,
                                      icon: LucideIcons.shieldAlert,
                                    ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 22),

                            // 3. Minimal 4-Column Pastel Circle Quick Actions
                            FadeSlideIn(
                              delay: const Duration(milliseconds: 70),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  _QuickCircleAction(
                                    icon: LucideIcons.flaskConical,
                                    label: 'Labs',
                                    fg: tokens.safeForeground,
                                    bg: tokens.safeBackground,
                                    onTap: () => context.go('/scan'),
                                  ),
                                  _QuickCircleAction(
                                    icon: LucideIcons.activity,
                                    label: 'Vitals',
                                    fg: colors.primary,
                                    bg: tokens.primarySoftTint,
                                    onTap: () => context.go('/records'),
                                  ),
                                  _QuickCircleAction(
                                    icon: LucideIcons.sparkles,
                                    label: 'Assistant',
                                    fg: tokens.offlineBadgeForeground,
                                    bg: tokens.offlineBadgeBackground,
                                    onTap: () => context.go('/assistant'),
                                  ),
                                  _QuickCircleAction(
                                    icon: LucideIcons.phoneCall,
                                    label: '1122',
                                    fg: tokens.dangerForeground,
                                    bg: tokens.dangerBackground,
                                    onTap: () => _openEmergencySheet(context),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 26),

                            // 4. Desktop 2-Column Editorial Grid vs Mobile Stack
                            if (isDesktop)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 6, child: dosesSection),
                                  const SizedBox(width: 24),
                                  Expanded(
                                    flex: 5,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        const SizedBox(height: 44),
                                        scanCard,
                                      ],
                                    ),
                                  ),
                                ],
                              )
                            else ...[
                              scanCard,
                              const SizedBox(height: 26),
                              dosesSection,
                            ],

                            const SizedBox(height: 24),
                            SubtleDisclaimerText(text: l10n.t('disclaimer')),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openEmergencySheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final tokens = ctx.hecwaColors;
        final erPlace = PlacesService.buildMapsFallback(
          facilityType: 'Emergency Hospital',
          specialistKeyword: 'Emergency Room',
        ).places.first;
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHandle(),
              Row(
                children: [
                  Icon(
                    LucideIcons.shieldAlert,
                    color: tokens.dangerForeground,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Emergency Rescue 1122',
                      style: ctx.textStyles.headlineSmall?.copyWith(
                        color: tokens.dangerForeground,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'For chest pain, severe breathing trouble, stroke signs, fainting, or heavy bleeding — call 1122 immediately.',
                style: ctx.textStyles.bodyMedium,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () async {
                  final uri = Uri(scheme: 'tel', path: '1122');
                  if (await canLaunchUrl(uri)) {
                    await launchUrl(uri);
                  } else if (ctx.mounted) {
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Dial 1122 immediately for Emergency Rescue Pakistan.'),
                      ),
                    );
                  }
                },
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.dangerForeground,
                ),
                icon: const Icon(LucideIcons.phoneCall, size: 18),
                label: const Text('Call 1122 Now'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final uri = Uri.tryParse(erPlace.mapsUrl);
                  if (uri != null && await canLaunchUrl(uri)) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
                icon: Icon(
                  LucideIcons.mapPin,
                  size: 17,
                  color: tokens.dangerForeground,
                ),
                label: Text(
                  'Nearest Emergency Room',
                  style: TextStyle(color: tokens.dangerForeground),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  context.go('/assistant');
                },
                child: const Text('Open Sehat Assistant'),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openFamilySwitcherSheet(
    BuildContext context,
    WidgetRef ref,
    List<FamilyProfile> profiles,
    FamilyProfile? activeProfile,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final colors = ctx.colors;
        final tokens = ctx.hecwaColors;
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SheetHandle(),
              Text('Switch Family Member', style: ctx.textStyles.headlineSmall),
              const SizedBox(height: 16),
              ...profiles.map((p) {
                final selected = p.id == activeProfile?.id;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                    tileColor: selected ? tokens.primarySoftTint : tokens.canvas,
                    leading: CircleAvatar(
                      backgroundColor: selected
                          ? colors.primary
                          : tokens.surfaceElevated,
                      foregroundColor: selected
                          ? Colors.white
                          : tokens.textPrimary,
                      child: Text(
                        p.name.isNotEmpty ? p.name[0].toUpperCase() : 'F',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    title: Text(p.name, style: ctx.textStyles.titleMedium),
                    subtitle: Text(
                      '${p.relation} · Age ${p.age}',
                      style: ctx.textStyles.bodyMedium,
                    ),
                    trailing: selected
                        ? Icon(LucideIcons.check, color: colors.primary)
                        : null,
                    onTap: () {
                      ref.read(activeProfileIdProvider.notifier).state = p.id;
                      Navigator.pop(ctx);
                    },
                  ),
                );
              }),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    context.go('/profile');
                  },
                  icon: const Icon(LucideIcons.userPlus, size: 18),
                  label: const Text('Manage Family Profiles'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _QuickCircleAction extends StatelessWidget {
  const _QuickCircleAction({
    required this.icon,
    required this.label,
    required this.fg,
    required this.bg,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color fg;
  final Color bg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: BouncyTap(
        scale: 0.93,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
              child: Icon(icon, color: fg, size: 24),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.textStyles.labelMedium?.copyWith(
                color: context.hecwaColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CleanDoseList extends StatelessWidget {
  const _CleanDoseList({
    required this.profile,
    required this.medications,
    required this.logs,
    required this.onToggleDose,
  });

  final FamilyProfile? profile;
  final List<MedicationRecord> medications;
  final List<DoseLogRecord> logs;
  final Future<void> Function(
    MedicationRecord med,
    String time,
    String currentStatus,
  )
  onToggleDose;

  @override
  Widget build(BuildContext context) {
    final activeMeds = medications.where((m) => m.active).toList();
    if (profile == null || activeMeds.isEmpty) {
      return HecwaSurface(
        child: Text(
          'No scheduled doses today. Tap the emerald Scan button below to scan a parchi and draft reminders.',
          style: context.textStyles.bodyMedium,
        ),
      );
    }

    final now = DateTime.now();
    final dateKey =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';

    final slots = <(MedicationRecord, String, String)>[];
    for (final med in activeMeds) {
      for (final time in med.times) {
        slots.add((med, time, _periodLabel(time)));
      }
    }
    slots.sort((a, b) => a.$2.compareTo(b.$2));

    final colors = context.colors;
    final tokens = context.hecwaColors;

    return Column(
      children: slots.take(5).map((slot) {
        final med = slot.$1;
        final time = slot.$2;
        final period = slot.$3;
        final logId = 'log_${med.id}_${dateKey}_${time.replaceAll(':', '')}';
        final matchingLog = logs.where((l) => l.id == logId).firstOrNull;
        final status = matchingLog?.status ?? 'pending';
        final isTaken = status == 'taken';

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: HecwaSurface(
            radius: 22,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            child: Row(
              children: [
                SizedBox(
                  width: 56,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        time,
                        style: context.textStyles.titleMedium?.copyWith(
                          color: isTaken ? tokens.textMuted : colors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(period, style: context.textStyles.labelSmall),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${med.brand} ${med.strength}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textStyles.titleMedium?.copyWith(
                          decoration: isTaken
                              ? TextDecoration.lineThrough
                              : null,
                          color: isTaken
                              ? tokens.textMuted
                              : tokens.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${med.salt} · ${med.withFood.replaceAll('_', ' ')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textStyles.bodyMedium,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                BouncyTap(
                  scale: 0.88,
                  onTap: () => onToggleDose(med, time, status),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: isTaken ? colors.primary : tokens.canvas,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      LucideIcons.check,
                      size: 19,
                      color: isTaken ? Colors.white : tokens.textMuted,
                    ),
                  ),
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
