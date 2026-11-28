import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 7 — Stateful Sehat Assistant workspace foundation with 1122 red-flag
/// gate banner, online/offline AI indicator, and multilingual quick health prompts.
class AssistantScreen extends ConsumerWidget {
  const AssistantScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = ref.watch(l10nProvider);
    final isOnline = ref.watch(connectivityOnlineProvider).valueOrNull ?? true;
    final activeProfile = ref.watch(activeProfileProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    final prompts = [
      'When is ${activeProfile?.name.split(' ').first ?? 'Ammi'}\'s next dose?',
      'My sugar jumped from 140 to 195 today',
      'Back pain for 3 days — which specialist & nearby open clinic?',
      'Which foods should be avoided with high blood pressure?',
    ];

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: Text(l10n.t('sehat_assistant')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: StatusPillBadge(
              label: isOnline
                  ? l10n.t('cloud_gemini')
                  : l10n.t('offline_gemma'),
              tone: isOnline ? ClinicalTone.primary : ClinicalTone.offline,
              icon: isOnline ? Icons.cloud_done_outlined : Icons.memory_rounded,
              compact: true,
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          // Emergency 1122 Red-Flag Banner
          FadeSlideIn(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: tokens.dangerBackground,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: tokens.dangerForeground.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.emergency_rounded,
                    color: tokens.dangerForeground,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.t('emergency_1122'),
                          style: context.textStyles.titleMedium?.copyWith(
                            color: tokens.dangerForeground,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Chest pain, severe breathing trouble, fainting, or stroke signs immediately bypass chat and route to 1122 & nearest ER.',
                          style: context.textStyles.bodyMedium?.copyWith(
                            color: tokens.textPrimary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          // AI Welcome Dialogue Balloon (Clinical Sanctuary left-accent style)
          FadeSlideIn(
            delay: const Duration(milliseconds: 80),
            child: Container(
              decoration: BoxDecoration(
                color: colors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: tokens.cardBorder),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 4,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(16),
                          bottomLeft: Radius.circular(16),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.auto_awesome_rounded,
                                  color: colors.primary,
                                  size: 18,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Hecwa Sehat Assistant',
                                  style: context.textStyles.titleMedium,
                                ),
                                const Spacer(),
                                const StatusPillBadge(
                                  label: 'Health-Only Guard',
                                  tone: ClinicalTone.primary,
                                  compact: true,
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Ask about medicines, lab reports, vital updates, diet support, or finding nearby open clinics in Pashto, Urdu, Roman Urdu, Hindi, or English.',
                              style: context.textStyles.bodyLarge,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Suggested Health Prompts', style: context.textStyles.labelLarge),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: prompts
                .map(
                  (prompt) => ActionChip(
                    avatar: Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 16,
                      color: colors.primary,
                    ),
                    label: Text(prompt),
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Full voice + tool-calling Sehat Assistant & Google Places routing activates in Phase 4!',
                          ),
                        ),
                      );
                    },
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 20),
          MedicalDisclaimerBanner(text: l10n.t('disclaimer')),
        ],
      ),
    );
  }
}
