import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/responsive/responsive_layout.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../assistant/presentation/assistant_screen.dart';

/// Transparent, actionable privacy centre for the family health vault.
class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ref.watch(l10nProvider);
    final tokens = context.hecwaColors;
    return HecwaResponsiveLayout(
      title: l10n.t('privacy_title'),
      showBackButton: true,
      onBack: () => context.canPop() ? context.pop() : context.go('/profile'),
      showNavigation: false,
      showAiFab: false,
      selectedNavIndex: 2,
      scrollable: true,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FadeSlideIn(
                child: AppCard(
                  radius: 28,
                  padding: const EdgeInsets.all(24),
                  elevated: false,
                  showBorder: false,
                  gradient: LinearGradient(
                    colors: [context.colors.primary, tokens.primaryGradientEnd],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        LucideIcons.lockKeyhole,
                        color: context.colors.onPrimary,
                        size: 28,
                      ),
                      const SizedBox(height: 18),
                      AppText(
                        l10n.t('privacy_hero_title'),
                        variant: AppTextVariant.headlineSmall,
                        color: context.colors.onPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                      const SizedBox(height: 8),
                      AppText(
                        l10n.t('privacy_hero_body'),
                        variant: AppTextVariant.bodyMedium,
                        color: context.colors.onPrimary.withValues(alpha: .88),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 26),
              _PrivacyRow(
                icon: LucideIcons.messageCircle,
                title: l10n.t('privacy_chat_title'),
                body: l10n.t('privacy_chat_body'),
                actionLabel: l10n.t('privacy_clear_chat'),
                onAction: () async {
                  await ref.read(clearAssistantHistoryProvider)();
                  if (context.mounted) {
                    AppSnackBar.success(
                      context,
                      l10n.t('privacy_chat_cleared'),
                    );
                  }
                },
              ),
              const SizedBox(height: 14),
              const _PrivacyRow(
                icon: LucideIcons.video,
                title: 'Live conversations',
                body: 'Live Voice sends your microphone audio securely to Hecwa AI. Turning on the camera also shares frames for visual assistance. Hecwa keeps live captions out of your saved chat history.',
              ),
              const SizedBox(height: 14),
              _PrivacyRow(
                icon: LucideIcons.usersRound,
                title: l10n.t('privacy_profiles_title'),
                body: l10n.t('privacy_profiles_body'),
                actionLabel: l10n.t('privacy_manage_profiles'),
                onAction: () => context.go('/profile'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrivacyRow extends StatelessWidget {
  const _PrivacyRow({
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    return AppCard(
      radius: 24,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tokens.primarySoftTint,
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(icon, color: context.colors.primary, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(title, variant: AppTextVariant.titleMedium),
                const SizedBox(height: 5),
                AppText(
                  body,
                  variant: AppTextVariant.bodyMedium,
                  color: tokens.textSecondary,
                ),
                if (actionLabel != null) ...[
                  const SizedBox(height: 12),
                  BouncyTap(
                    scale: .96,
                    onTap: onAction,
                    child: AppText(
                      actionLabel!,
                      variant: AppTextVariant.labelLarge,
                      color: context.colors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
