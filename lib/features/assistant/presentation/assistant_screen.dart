import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Screen 7 — Calm, Minimalist Sehat Assistant with clean Illustration Slot,
/// subtle 1122 quick action, and floating pill composer.
class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key});

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final TextEditingController _msgCtrl = TextEditingController();

  Future<void> _call1122() async {
    final uri = Uri(scheme: 'tel', path: '1122');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Emergency Rescue Pakistan: Dial 1122 immediately.'),
        ),
      );
    }
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final isOnline = ref.watch(connectivityOnlineProvider).valueOrNull ?? true;
    final activeProfile = ref.watch(activeProfileProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    final prompts = [
      'When is ${activeProfile?.name.split(' ').first ?? 'Ammi'}\'s next dose?',
      'My fasting sugar jumped from 142 to 195 today',
      'Back pain for 3 days — which specialist & nearby open clinic?',
    ];

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.t('sehat_assistant'), style: context.textStyles.headlineSmall),
            InlineStatusDot(
              label: isOnline
                  ? '${l10n.t('cloud_gemini')} · Health-Only'
                  : l10n.t('offline_gemma'),
              color: isOnline ? colors.primary : tokens.offlineBadgeForeground,
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: BouncyTap(
              onTap: _call1122,
              child: const SemanticTag(
                label: 'Call 1122',
                tone: ClinicalTone.danger,
                icon: LucideIcons.phoneCall,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
              children: [
                const FadeSlideIn(
                  child: Center(
                    child: HecwaAssetSlot(
                      assetPath: 'assets/illustrations/assistant_welcome.png',
                      label: 'Friendly Multilingual Health Assistant',
                      dimensionsHint: '440×340',
                      width: 240,
                      height: 176,
                      radius: 26,
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 60),
                  child: Text(
                    'How can I help ${activeProfile?.name.split(' ').first ?? 'your family'} today?',
                    textAlign: TextAlign.center,
                    style: context.textStyles.headlineSmall,
                  ),
                ),
                const SizedBox(height: 8),
                FadeSlideIn(
                  delay: const Duration(milliseconds: 100),
                  child: Text(
                    'Ask in Pashto, Urdu, Roman Urdu, Hindi, or English about doses, vitals, symptoms, or open clinics nearby.',
                    textAlign: TextAlign.center,
                    style: context.textStyles.bodyMedium,
                  ),
                ),
                const SizedBox(height: 24),
                ...prompts.asMap().entries.map((entry) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: FadeSlideIn(
                      delay: Duration(milliseconds: 130 + (entry.key * 40)),
                      child: HecwaSurface(
                        radius: 20,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 15,
                        ),
                        onTap: () {
                          _msgCtrl.text = entry.value;
                        },
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                entry.value,
                                style: context.textStyles.bodyLarge?.copyWith(
                                  fontSize: 14.5,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              LucideIcons.arrowUpRight,
                              size: 18,
                              color: colors.primary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 14),
                SubtleDisclaimerText(text: l10n.t('disclaimer')),
              ],
            ),
          ),

          // Floating Pill Composer above Bottom Nav (responsive on desktop)
          Padding(
            padding: EdgeInsets.fromLTRB(
              22,
              6,
              22,
              MediaQuery.sizeOf(context).width >= 860 ? 22 : 108,
            ),
            child: HecwaSurface(
              radius: 999,
              padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Multilingual voice input & live Places routing activates in Phase 4.',
                          ),
                        ),
                      );
                    },
                    icon: Icon(LucideIcons.mic, size: 20, color: colors.primary),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _msgCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Ask about health, doses, or clinics...',
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: EdgeInsets.symmetric(horizontal: 6),
                      ),
                    ),
                  ),
                  BouncyTap(
                    scale: 0.9,
                    onTap: () {
                      if (_msgCtrl.text.trim().isEmpty) return;
                      _msgCtrl.clear();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Live multi-turn Sehat Assistant + Care Navigation wires next in Phase 4!',
                          ),
                        ),
                      );
                    },
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        LucideIcons.send,
                        size: 18,
                        color: Colors.white,
                      ),
                    ),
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
