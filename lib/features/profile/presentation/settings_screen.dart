import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/legal_links.dart';
import '../../../core/database/local_db_repository.dart';
import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/responsive/responsive_layout.dart';
import '../../../core/services/member_profile_extras_store.dart';
import '../../../core/services/voice_launcher_service.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _signingOut = false;
  bool _syncing = false;

  Future<void> _confirmAndSignOut() async {
    if (_signingOut) return;
    final l10n = ref.read(l10nProvider);

    final confirmed = await AppDialog.confirm(
      context: context,
      title: 'Sign out of Hecwa?',
      message:
          'Local records on this device will be cleared. Your synced family profiles remain safe when you sign back in.',
      confirmLabel: l10n.t('sign_out'),
      cancelLabel: 'Cancel',
      destructive: true,
      icon: LucideIcons.logOut,
    );

    if (confirmed && mounted) {
      await _signOut();
    }
  }

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    final l10n = ref.read(l10nProvider);
    try {
      await ref.read(localDbProvider).clearUserData();
      try {
        await ref.read(memberProfileExtrasProvider.notifier).clearAll();
      } catch (_) {}
      if (!mounted) return;
      await ref.read(authServiceProvider).signOut();
      if (!mounted) return;
      ref.read(activeProfileIdProvider.notifier).state = null;
      ref.invalidate(familyProfilesProvider);
      context.go('/auth');
    } catch (_) {
      if (mounted) {
        setState(() => _signingOut = false);
        AppSnackBar.error(context, l10n.t('settings_sign_out_error'));
      }
    }
  }

  Future<void> _syncNow() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      final count = await ref.read(syncServiceProvider).syncPendingRecords();
      ref.invalidate(unsyncedCountProvider);
      ref.invalidate(familyProfilesProvider);
      if (mounted) {
        AppSnackBar.success(
          context,
          count > 0
              ? 'Synced $count pending record${count == 1 ? '' : 's'} to cloud.'
              : 'All family records are already up to date.',
        );
      }
    } catch (_) {
      if (mounted) {
        AppSnackBar.error(
          context,
          'Could not sync right now. Check your connection.',
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _openAiLanguageSheet(HecwaLanguage current) async {
    final selected = await AppBottomSheet.show<HecwaLanguage>(
      context: context,
      builder: (ctx) => AppBottomSheet(
        title: 'AI Assistant Language',
        subtitle:
            'Applies to AI replies, dictation, and voice. App menus stay English.',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...HecwaLanguage.values.map((lang) {
              final active = lang == current;
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: AppListTile(
                  title: lang.nativeName,
                  subtitle: lang.englishName,
                  selected: active,
                  dense: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  titleColor: active ? ctx.colors.primary : null,
                  trailing: active
                      ? Icon(LucideIcons.check, color: ctx.colors.primary)
                      : null,
                  onTap: () => Navigator.of(ctx).pop(lang),
                ),
              );
            }),
          ],
        ),
      ),
    );
    if (selected != null && mounted) {
      ref.read(assistantLanguageOverrideProvider.notifier).state = selected;
    }
  }

  void _showAboutDialog() {
    final tokens = context.hecwaColors;
    AppDialog.show<void>(
      context: context,
      title: 'About Hecwa',
      icon: LucideIcons.info,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AppText(
            'Hecwa v1.0.0 — Health care with AI',
            variant: AppTextVariant.titleSmall,
            fontWeight: FontWeight.w700,
          ),
          const SizedBox(height: 8),
          AppText(
            'Multilingual family health assistant supporting Urdu, Pashto, Hindi, Roman Urdu, and English with offline safety tools.',
            variant: AppTextVariant.bodyMedium,
            color: tokens.textSecondary,
          ),
          const SizedBox(height: 10),
          AppText(
            'Information is for guidance only — always consult a qualified doctor or pharmacist.',
            variant: AppTextVariant.bodySmall,
            color: tokens.textMuted,
          ),
        ],
      ),
      actions: [
        AppButton.text(
          compact: true,
          onPressed: () => Navigator.of(context).pop(),
          label: 'Close',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final unsyncedCount = ref.watch(unsyncedCountProvider).valueOrNull ?? 0;
    final isDark = context.isDark;
    final tokens = context.hecwaColors;

    return HecwaResponsiveLayout(
      title: l10n.t('settings'),
      showBackButton: true,
      onBack: () => context.canPop() ? context.pop() : context.go('/profile'),
      showNavigation: false,
      showAiFab: false,
      scrollable: true,
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppText(
                l10n.t('settings_subtitle'),
                variant: AppTextVariant.bodyMedium,
                color: tokens.textSecondary,
              ),
              const SizedBox(height: 18),

              // 1. Appearance & AI Language
              const _SectionLabel(label: 'Appearance & AI Voice'),
              const SizedBox(height: 8),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    AppListTile.toggle(
                      leadingIcon: isDark ? LucideIcons.moon : LucideIcons.sun,
                      title: 'Dark Mode',
                      subtitle: isDark
                          ? 'Deep emerald dark theme active'
                          : 'Switch to calm dark emerald theme',
                      toggleValue: isDark,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      onToggleChanged: (_) => ref
                          .read(appSettingsProvider.notifier)
                          .toggleDarkMode(currentlyDark: isDark),
                    ),
                    const AppDivider(indent: 68, endIndent: 18),
                    AppListTile(
                      leadingIcon: LucideIcons.languages,
                      title: 'AI Assistant Language',
                      subtitle:
                          '${ref.watch(assistantLanguageProvider).nativeName} · ${ref.watch(assistantLanguageProvider).englishName} (AI replies & voice)',
                      showChevron: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      onTap: () => _openAiLanguageSheet(
                        ref.read(assistantLanguageProvider),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // 2. AI & Care (Privacy Policy & Terms live cleanly under Legal below)
              const _SectionLabel(label: 'AI & Care'),
              const SizedBox(height: 8),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    if (VoiceLauncherService.isSupportedPlatform) ...[
                      AppListTile(
                        leadingIcon: LucideIcons.mic,
                        title: 'Hands-Free System Assistant',
                        subtitle:
                            'Set Hecwa as your Android assistant or use the Ask Hecwa Quick Tile',
                        showChevron: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                        onTap: () async {
                          final opened = await VoiceLauncherService
                              .openSystemAssistantSettings();
                          if (!opened && context.mounted) {
                            AppSnackBar.show(
                              context,
                              'Open Android Settings → Apps → Default apps → Digital assistant app and select Hecwa.',
                            );
                          }
                        },
                      ),
                      const AppDivider(indent: 68, endIndent: 18),
                    ],
                    AppListTile(
                      leadingIcon: LucideIcons.bell,
                      title: 'Reminders & Notifications',
                      subtitle: 'Review scheduled doses and device alerts',
                      showChevron: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      onTap: () => context.push('/notifications'),
                    ),
                    const AppDivider(indent: 68, endIndent: 18),
                    AppListTile(
                      leadingIcon: LucideIcons.cloudUpload,
                      title: 'Cloud Sync',
                      subtitle: _syncing
                          ? 'Syncing family records…'
                          : unsyncedCount > 0
                          ? '$unsyncedCount record${unsyncedCount == 1 ? '' : 's'} waiting to sync · Tap to sync'
                          : 'All family records synced',
                      showChevron: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      onTap: _syncing ? null : _syncNow,
                    ),
                    const AppDivider(indent: 68, endIndent: 18),
                    AppListTile(
                      leadingIcon: LucideIcons.info,
                      title: 'About Hecwa',
                      subtitle: 'v1.0.0 · Health care with AI',
                      showChevron: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      onTap: _showAboutDialog,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // 3. Legal (Terms of Service & Privacy Policy website links)
              _SectionLabel(label: l10n.t('legal_section')),
              const SizedBox(height: 8),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    AppListTile(
                      leadingIcon: LucideIcons.fileText,
                      title: l10n.t('terms_of_service'),
                      subtitle: l10n.t('terms_of_service_sub'),
                      trailing: Icon(
                        LucideIcons.externalLink,
                        size: 16,
                        color: tokens.textMuted,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      onTap: () => HecwaLegalLinks.open(
                        context,
                        HecwaLegalLinks.termsOfServiceUrl,
                        errorMessage: l10n.t('legal_open_error'),
                      ),
                    ),
                    const AppDivider(indent: 68, endIndent: 18),
                    AppListTile(
                      leadingIcon: LucideIcons.shieldCheck,
                      title: l10n.t('privacy_policy'),
                      subtitle: l10n.t('privacy_policy_sub'),
                      trailing: Icon(
                        LucideIcons.externalLink,
                        size: 16,
                        color: tokens.textMuted,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                      onTap: () => HecwaLegalLinks.open(
                        context,
                        HecwaLegalLinks.privacyPolicyUrl,
                        errorMessage: l10n.t('legal_open_error'),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // 4. Sign Out (triggers confirmation dialog first)
              AppCard(
                padding: EdgeInsets.zero,
                child: AppListTile(
                  leadingIcon: LucideIcons.logOut,
                  leadingTint: tokens.dangerBackground,
                  iconColor: tokens.dangerForeground,
                  titleColor: tokens.dangerForeground,
                  title: l10n.t(_signingOut ? 'signing_out' : 'sign_out'),
                  showChevron: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 13,
                  ),
                  onTap: _signingOut ? null : _confirmAndSignOut,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 6),
      child: AppText(
        label.toUpperCase(),
        variant: AppTextVariant.labelSmall,
        color: context.hecwaColors.textMuted,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
      ),
    );
  }
}
