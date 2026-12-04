import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/member_profile_extras_store.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';

/// Clean Family Account & Household Hub screen.
/// Keeps the Family Name / Avatar / Email header and circular Family Members
/// avatar strip (select a member, then tap the selected member for details),
/// while replacing duplicated daily cards with distinct household-level insights
/// and account tools.
class ProfileSettingsScreen extends ConsumerWidget {
  const ProfileSettingsScreen({super.key});

  Future<void> _editFamilyName(
    BuildContext context,
    WidgetRef ref,
    String currentName,
  ) async {
    final ctrl = TextEditingController(text: currentName);
    final saved = await AppBottomSheet.show<bool>(
      context: context,
      builder: (ctx) => AppBottomSheet(
        title: 'Edit Family Name',
        subtitle: 'Displayed on your shared family health account.',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppTextField(
              controller: ctrl,
              labelText: 'Family Name',
              hintText: 'e.g. Khan Family',
              prefixIcon: LucideIcons.users,
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 16),
            AppButton.primary(
              expand: true,
              label: 'Save Family Name',
              onPressed: () async {
                final clean = ctrl.text.trim();
                if (clean.isEmpty) return;
                await ref
                    .read(memberProfileExtrasProvider.notifier)
                    .setFamilyName(clean);
                try {
                  await ref
                      .read(authServiceProvider)
                      .currentUser
                      ?.updateDisplayName(clean);
                } catch (_) {}
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (saved == true && context.mounted) {
      AppSnackBar.success(context, 'Family name updated.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ref.watch(l10nProvider);
    final profiles = ref.watch(familyProfilesProvider).valueOrNull ?? const [];
    final activeProfile = ref.watch(activeProfileProvider);
    final extrasMap = ref.watch(memberProfileExtrasProvider);
    final savedFamilyName = ref.watch(familyAccountNameProvider);
    final authUser = ref.watch(authStateProvider).valueOrNull;
    final settings = ref.watch(appSettingsProvider);
    final savingsPkr =
        ref.watch(totalEstimatedPkrSavingsProvider).valueOrNull ?? 0;
    final unsyncedCount = ref.watch(unsyncedCountProvider).valueOrNull ?? 0;
    final colors = context.colors;
    final tokens = context.hecwaColors;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);

    String? safeDisplayName;
    String? safeEmail;
    try {
      safeDisplayName = authUser?.displayName?.trim();
    } catch (_) {}
    try {
      safeEmail = authUser?.email?.trim();
    } catch (_) {}

    final accountName = savedFamilyName.isNotEmpty
        ? savedFamilyName
        : (safeDisplayName?.isNotEmpty ?? false)
        ? safeDisplayName!
        : (safeEmail?.isNotEmpty ?? false)
        ? safeEmail!.split('@').first
        : settings.isDemoMode
        ? 'Demo Family Vault'
        : 'Family Care Account';

    final accountSubtitle = (safeEmail?.isNotEmpty ?? false)
        ? safeEmail!
        : settings.isDemoMode
        ? 'Pre-seeded sample household'
        : 'Private family health vault';

    final accountInitial = accountName.isNotEmpty
        ? accountName[0].toUpperCase()
        : 'H';

    final totalAllergies = profiles.fold<int>(
      0,
      (sum, p) => sum + p.allergies.length,
    );
    final totalConditions = profiles.fold<int>(
      0,
      (sum, p) => sum + p.conditions.length,
    );

    return HecwaResponsiveLayout(
      title: l10n.t('nav_profile'),
      selectedNavIndex: 2,
      showBackButton: false,
      scrollable: true,
      actions: [
        Center(
          child: AppIconButton(
            tooltip: l10n.t('settings'),
            variant: AppIconButtonVariant.surface,
            size: 38,
            iconSize: 18,
            onPressed: () => context.push('/settings'),
            icon: LucideIcons.settings,
          ),
        ),
      ],
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: HecwaBreakpoints.contentMaxWidth(context),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final twoColumn = constraints.maxWidth >= 760;

              final accountCard = AppCard(
                radius: 24,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Family Account Header (Avatar, Family Name, Email)
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 25,
                          backgroundColor: colors.primary,
                          foregroundColor: Colors.white,
                          child: AppText(
                            accountInitial,
                            variant: AppTextVariant.titleLarge,
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AppText(
                                accountName,
                                variant: AppTextVariant.titleMedium,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                fontWeight: FontWeight.w700,
                              ),
                              const SizedBox(height: 2),
                              AppText(
                                accountSubtitle,
                                variant: AppTextVariant.bodySmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                color: tokens.textSecondary,
                              ),
                            ],
                          ),
                        ),
                        AppIconButton(
                          tooltip: 'Edit Family Name',
                          compact: true,
                          icon: LucideIcons.pencil,
                          iconSize: 16,
                          color: tokens.textSecondary,
                          onPressed: () =>
                              _editFamilyName(context, ref, accountName),
                        ),
                      ],
                    ),

                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: AppDivider(),
                    ),

                    // 2. Family member selection and details.
                    Row(
                      children: [
                        Expanded(
                          child: AppText(
                            l10n.t('family_members'),
                            variant: AppTextVariant.labelLarge,
                            color: tokens.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Flexible(
                          child: AppText(
                            'Select, then tap for details',
                            variant: AppTextVariant.labelSmall,
                            color: tokens.textMuted,
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: textScale > 1.12 ? 108 : 96,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        itemCount: profiles.length + 1,
                        separatorBuilder: (_, _) => const SizedBox(width: 14),
                        itemBuilder: (_, idx) {
                          if (idx == 0) {
                            return Tooltip(
                              message: l10n.t('add_member'),
                              child: BouncyTap(
                                scale: 0.94,
                                onTap: () =>
                                    context.push('/profile/member/new'),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: colors.primary.withValues(
                                            alpha: 0.35,
                                          ),
                                          width: 1.8,
                                        ),
                                      ),
                                      child: CircleAvatar(
                                        radius: 23,
                                        backgroundColor: tokens.primarySoftTint,
                                        foregroundColor: colors.primary,
                                        child: Icon(
                                          LucideIcons.plus,
                                          size: 20,
                                          color: colors.primary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 80,
                                      ),
                                      child: AppText(
                                        l10n.t('add_profile'),
                                        variant: AppTextVariant.labelSmall,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        color: colors.primary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }

                          final member = profiles[idx - 1];
                          final selected = member.id == activeProfile?.id;
                          final avatarBytes = extrasMap[member.id]
                              ?.decodeAvatarBytes();
                          void activate() {
                            if (ref.read(activeProfileProvider)?.id ==
                                member.id) {
                              context.push('/profile/member/${member.id}');
                            } else {
                              ref.read(activeProfileIdProvider.notifier).state =
                                  member.id;
                            }
                          }

                          return Semantics(
                            button: true,
                            selected: selected,
                            label: '${member.name}, ${member.relation}',
                            hint: selected
                                ? 'Open member details'
                                : 'Select this family member',
                            onTap: activate,
                            excludeSemantics: true,
                            child: BouncyTap(
                              scale: 0.94,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                excludeFromSemantics: true,
                                onTap: activate,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 220,
                                      ),
                                      padding: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: selected
                                              ? colors.primary
                                              : tokens.subtleBorder,
                                          width: selected ? 2.0 : 1.0,
                                        ),
                                      ),
                                      child: CircleAvatar(
                                        radius: 23,
                                        backgroundColor: selected
                                            ? colors.primary
                                            : tokens.slotBackground,
                                        foregroundColor: selected
                                            ? Colors.white
                                            : tokens.textPrimary,
                                        backgroundImage: avatarBytes != null
                                            ? MemoryImage(avatarBytes)
                                            : null,
                                        child: avatarBytes == null
                                            ? AppText(
                                                member.name.isNotEmpty
                                                    ? member.name[0]
                                                          .toUpperCase()
                                                    : 'F',
                                                variant:
                                                    AppTextVariant.titleSmall,
                                                color: selected
                                                    ? Colors.white
                                                    : tokens.textPrimary,
                                                fontWeight: FontWeight.w700,
                                              )
                                            : null,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 74,
                                      ),
                                      child: AppText(
                                        member.name.split(' ').first,
                                        variant: AppTextVariant.labelSmall,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        color: selected
                                            ? colors.primary
                                            : tokens.textPrimary,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w600,
                                      ),
                                    ),
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 74,
                                      ),
                                      child: AppText(
                                        member.relation,
                                        variant: AppTextVariant.labelSmall,
                                        fontSize: 10,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        color: tokens.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );

              // Distinct Household Health Overview & Account Tools (never duplicating Home's daily doses/food)
              final householdSection = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppCard(
                    radius: 22,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              LucideIcons.shieldCheck,
                              size: 16,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: AppText(
                                'Household Health Vault',
                                variant: AppTextVariant.titleSmall,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            AppText(
                              unsyncedCount == 0
                                  ? 'Backed up'
                                  : '$unsyncedCount pending sync',
                              variant: AppTextVariant.labelSmall,
                              color: unsyncedCount == 0
                                  ? tokens.safeForeground
                                  : tokens.cautionForeground,
                              fontWeight: FontWeight.w600,
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: _VaultStatBox(
                                label: 'Members',
                                value: '${profiles.length}',
                                icon: LucideIcons.users,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _VaultStatBox(
                                label: 'Conditions',
                                value: '$totalConditions',
                                icon: LucideIcons.heartPulse,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _VaultStatBox(
                                label: 'Allergies',
                                value: '$totalAllergies',
                                icon: LucideIcons.shieldAlert,
                              ),
                            ),
                          ],
                        ),
                        if (savingsPkr > 0) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.safeBackground,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  LucideIcons.wallet,
                                  size: 15,
                                  color: tokens.safeForeground,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: AppText(
                                    'Potential medicine savings: Rs. $savingsPkr/mo',
                                    variant: AppTextVariant.labelMedium,
                                    color: tokens.safeForeground,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  AppCard(
                    radius: 22,
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        AppListTile(
                          leadingIcon: LucideIcons.folderHeart,
                          title: 'Sehat File & Lab History',
                          subtitle: 'View saved prescriptions, vitals charts & reports',
                          showChevron: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          onTap: () => context.go('/records'),
                        ),
                        const AppDivider(indent: 68, endIndent: 18),
                        AppListTile(
                          leadingIcon: LucideIcons.bell,
                          title: 'Reminders & Alerts',
                          subtitle: 'Check scheduled family dose notifications',
                          showChevron: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          onTap: () => context.push('/notifications'),
                        ),
                      ],
                    ),
                  ),
                ],
              );

              if (twoColumn) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: accountCard),
                    const SizedBox(width: 24),
                    Expanded(flex: 5, child: householdSection),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  accountCard,
                  const SizedBox(height: 18),
                  householdSection,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _VaultStatBox extends StatelessWidget {
  const _VaultStatBox({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final primary = context.colors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.slotBackground,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: primary),
          const SizedBox(height: 6),
          AppText(
            value,
            variant: AppTextVariant.titleMedium,
            fontWeight: FontWeight.w800,
          ),
          AppText(
            label,
            variant: AppTextVariant.labelSmall,
            color: tokens.textSecondary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
