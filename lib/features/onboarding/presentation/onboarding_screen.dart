import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// 4-step animated interactive onboarding with live language/RTL switching,
/// Bara Text preview, and animated clinical feature illustrations.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen>
    with SingleTickerProviderStateMixin {
  final PageController _pageController = PageController();
  late final AnimationController _ambientController;
  int _currentPage = 0;

  static const _totalPages = 4;

  @override
  void initState() {
    super.initState();
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pageController.dispose();
    _ambientController.dispose();
    super.dispose();
  }

  Future<void> _finishOnboarding() async {
    await ref.read(appSettingsProvider.notifier).completeOnboarding();
    if (mounted) context.go('/auth');
  }

  Future<void> _launchInstantDemo() async {
    await ref.read(appSettingsProvider.notifier).completeOnboarding();
    await ref.read(authServiceProvider).signInAnonymously();
    await ref.read(familyProfilesProvider.notifier).seedDemoHousehold();
    if (mounted) context.go('/home');
  }

  void _nextPage() {
    if (_currentPage < _totalPages - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
      );
    } else {
      _finishOnboarding();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final l10n = ref.watch(l10nProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                // Top Bar with Logo + Skip
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 16, 4),
                  child: Row(
                    children: [
                      const HecwaLogoMark(size: 38),
                      const SizedBox(width: 10),
                      Text(
                        l10n.t('app_name'),
                        style: context.textStyles.titleLarge?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: _finishOnboarding,
                        child: Text(
                          l10n.t('skip'),
                          style: context.textStyles.labelLarge?.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Main PageView
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    onPageChanged: (index) =>
                        setState(() => _currentPage = index),
                    children: [
                      _LanguageSetupSlide(
                        settings: settings,
                        l10n: l10n,
                        onSelectLanguage: (lang) => ref
                            .read(appSettingsProvider.notifier)
                            .setLanguage(lang),
                        onToggleBaraText: (val) => ref
                            .read(appSettingsProvider.notifier)
                            .setBaraText(val),
                      ),
                      _FeatureIllustrationSlide(
                        badgeText: 'Feature 1 · Multimodal AI',
                        badgeIcon: Icons.document_scanner_rounded,
                        badgeTone: ClinicalTone.primary,
                        title: l10n.t('ob1_title'),
                        body: l10n.t('ob1_body'),
                        illustration: _ScanBeamPreviewCard(
                          animation: _ambientController,
                        ),
                      ),
                      _FeatureIllustrationSlide(
                        badgeText: 'Feature 2 · Clinical Audit & Savings',
                        badgeIcon: Icons.shield_outlined,
                        badgeTone: ClinicalTone.safe,
                        title: l10n.t('ob2_title'),
                        body: l10n.t('ob2_body'),
                        illustration: _SafetySavingsPreviewCard(
                          animation: _ambientController,
                        ),
                      ),
                      _FeatureIllustrationSlide(
                        badgeText: 'Feature 3 & 6 · Offline Edge AI',
                        badgeIcon: Icons.offline_bolt_rounded,
                        badgeTone: ClinicalTone.offline,
                        title: l10n.t('ob3_title'),
                        body: l10n.t('ob3_body'),
                        illustration: _OfflineTrackerPreviewCard(
                          animation: _ambientController,
                        ),
                      ),
                    ],
                  ),
                ),

                // Bottom Controls: Animated Indicator + CTA + Instant Try Demo on Web
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Animated pill indicators
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(_totalPages, (index) {
                          final active = index == _currentPage;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            width: active ? 28 : 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: active
                                  ? colors.primary
                                  : tokens.cardBorder,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          if (_currentPage > 0) ...[
                            OutlinedButton(
                              onPressed: () {
                                _pageController.previousPage(
                                  duration: const Duration(milliseconds: 320),
                                  curve: Curves.easeOutCubic,
                                );
                              },
                              child: const Icon(Icons.arrow_back_rounded),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _nextPage,
                              icon: Icon(
                                _currentPage == _totalPages - 1
                                    ? Icons.check_circle_outline_rounded
                                    : Icons.arrow_forward_rounded,
                              ),
                              label: Text(
                                _currentPage == _totalPages - 1
                                    ? l10n.t('get_started')
                                    : l10n.t('next'),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (kIsWeb || _currentPage == _totalPages - 1) ...[
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _launchInstantDemo,
                            icon: Icon(
                              Icons.bolt_rounded,
                              color: colors.primary,
                            ),
                            label: Text(l10n.t('try_demo')),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LanguageSetupSlide extends StatelessWidget {
  const _LanguageSetupSlide({
    required this.settings,
    required this.l10n,
    required this.onSelectLanguage,
    required this.onToggleBaraText,
  });

  final AppSettings settings;
  final HecwaL10n l10n;
  final ValueChanged<HecwaLanguage> onSelectLanguage;
  final ValueChanged<bool> onToggleBaraText;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FadeSlideIn(
            child: StatusPillBadge(
              label: 'Multilingual & Elderly Accessible',
              tone: ClinicalTone.primary,
              icon: Icons.translate_rounded,
            ),
          ),
          const SizedBox(height: 14),
          FadeSlideIn(
            delay: const Duration(milliseconds: 70),
            child: Text(
              l10n.t('choose_language'),
              style: context.textStyles.headlineMedium,
            ),
          ),
          const SizedBox(height: 8),
          FadeSlideIn(
            delay: const Duration(milliseconds: 120),
            child: Text(
              l10n.t('choose_language_sub'),
              style: context.textStyles.bodyLarge?.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 18),
          ...HecwaLanguage.values.asMap().entries.map((entry) {
            final idx = entry.key;
            final lang = entry.value;
            final selected = settings.language == lang;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: FadeSlideIn(
                delay: Duration(milliseconds: 140 + (idx * 45)),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  decoration: BoxDecoration(
                    color: selected
                        ? tokens.primarySoftTint.withValues(alpha: 0.45)
                        : colors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: selected ? colors.primary : tokens.cardBorder,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: InkWell(
                    onTap: () => onSelectLanguage(lang),
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: selected
                                  ? colors.primary
                                  : colors.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              lang.code.toUpperCase().substring(0, 2),
                              style: context.textStyles.labelLarge?.copyWith(
                                color: selected
                                    ? colors.onPrimary
                                    : tokens.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  lang.nativeName,
                                  style: context.textStyles.titleMedium,
                                ),
                                Text(
                                  lang.englishName,
                                  style: context.textStyles.bodyMedium,
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            selected
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            color: selected
                                ? colors.primary
                                : tokens.cardBorder,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 8),
          // Live Bara Text Accessibility Preview Card
          ClinicalCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: colors.primary,
              value: settings.baraText,
              onChanged: onToggleBaraText,
              title: Text(
                l10n.t('bara_text'),
                style: context.textStyles.titleMedium,
              ),
              subtitle: Text(
                l10n.t('bara_text_sub'),
                style: context.textStyles.bodyMedium,
              ),
              secondary: CircleAvatar(
                backgroundColor: tokens.primarySoftTint,
                foregroundColor: colors.primary,
                child: const Icon(Icons.text_fields_rounded),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureIllustrationSlide extends StatelessWidget {
  const _FeatureIllustrationSlide({
    required this.badgeText,
    required this.badgeIcon,
    required this.badgeTone,
    required this.title,
    required this.body,
    required this.illustration,
  });

  final String badgeText;
  final IconData badgeIcon;
  final ClinicalTone badgeTone;
  final String title;
  final String body;
  final Widget illustration;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FadeSlideIn(child: illustration),
          const SizedBox(height: 22),
          FadeSlideIn(
            delay: const Duration(milliseconds: 90),
            child: StatusPillBadge(
              label: badgeText,
              tone: badgeTone,
              icon: badgeIcon,
            ),
          ),
          const SizedBox(height: 14),
          FadeSlideIn(
            delay: const Duration(milliseconds: 140),
            child: Text(title, style: context.textStyles.headlineMedium),
          ),
          const SizedBox(height: 10),
          FadeSlideIn(
            delay: const Duration(milliseconds: 190),
            child: Text(
              body,
              style: context.textStyles.bodyLarge?.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ScanBeamPreviewCard extends StatelessWidget {
  const _ScanBeamPreviewCard({required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return ClinicalCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          SizedBox(
            height: 158,
            child: Stack(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: tokens.cardBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.receipt_long_rounded,
                            color: colors.primary,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Rx · Dr. Clinic Parchi',
                            style: context.textStyles.labelLarge,
                          ),
                          const Spacer(),
                          const StatusPillBadge(
                            label: 'OCR + Voice',
                            tone: ClinicalTone.primary,
                            compact: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Tab. Glucophage 500mg — 1+0+1 (After Meal)',
                        style: context.textStyles.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Active Salt: Metformin · Subah & Raat',
                        style: context.textStyles.bodyMedium,
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          Icon(
                            Icons.volume_up_rounded,
                            color: colors.primary,
                            size: 18,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'صبح اور رات کھانے کے بعد ایک گولی',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.textStyles.labelLarge?.copyWith(
                                color: colors.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // Animated Emerald Scanning Beam
                AnimatedBuilder(
                  animation: animation,
                  builder: (context, _) {
                    return Positioned(
                      top: 10 + (animation.value * 134),
                      left: 12,
                      right: 12,
                      child: Container(
                        height: 3,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          gradient: LinearGradient(
                            colors: [
                              colors.primary.withValues(alpha: 0.05),
                              colors.primary,
                              colors.primary.withValues(alpha: 0.05),
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: colors.primary.withValues(alpha: 0.35),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SafetySavingsPreviewCard extends StatelessWidget {
  const _SafetySavingsPreviewCard({required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;

    return ClinicalCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedBuilder(
            animation: animation,
            builder: (context, child) {
              return Transform.scale(
                scale: 0.985 + (animation.value * 0.015),
                child: child,
              );
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: tokens.dangerBackground,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: tokens.dangerForeground.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: tokens.dangerForeground,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Duplicate Salt Detected: Metformin',
                          style: context.textStyles.labelLarge?.copyWith(
                            color: tokens.dangerForeground,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Neodipar matches Ammi\'s active Glucophage 500mg.',
                          style: context.textStyles.bodyMedium?.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tokens.safeBackground,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: tokens.safeForeground.withValues(alpha: 0.25),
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
                        'Verified Same-Salt Alternative',
                        style: context.textStyles.labelLarge?.copyWith(
                          color: tokens.safeForeground,
                        ),
                      ),
                      Text(
                        'Amlodipine 5mg · Sofvasc Rs. 168 vs Norvasc Rs. 445',
                        style: context.textStyles.bodyMedium?.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OfflineTrackerPreviewCard extends StatelessWidget {
  const _OfflineTrackerPreviewCard({required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return ClinicalCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const StatusPillBadge(
                label: 'Offline Gemma Ready',
                tone: ClinicalTone.offline,
                icon: Icons.memory_rounded,
              ),
              const Spacer(),
              AnimatedBuilder(
                animation: animation,
                builder: (context, _) {
                  return Icon(
                    Icons.notifications_active_rounded,
                    color: Color.lerp(
                      colors.primary,
                      tokens.offlineBadgeForeground,
                      animation.value,
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: const [
              Expanded(
                child: _TimeSlotPill(
                  icon: Icons.wb_sunny_outlined,
                  label: 'Subah',
                  time: '08:00 AM',
                  done: true,
                ),
              ),
              SizedBox(width: 8),
              Expanded(
                child: _TimeSlotPill(
                  icon: Icons.light_mode_outlined,
                  label: 'Dopahar',
                  time: '02:00 PM',
                  done: false,
                ),
              ),
              SizedBox(width: 8),
              Expanded(
                child: _TimeSlotPill(
                  icon: Icons.nights_stay_outlined,
                  label: 'Raat',
                  time: '08:00 PM',
                  done: false,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Human-in-the-loop: Alarms & schedules only save after your confirmation.',
            style: context.textStyles.bodyMedium,
          ),
        ],
      ),
    );
  }
}

class _TimeSlotPill extends StatelessWidget {
  const _TimeSlotPill({
    required this.icon,
    required this.label,
    required this.time,
    required this.done,
  });

  final IconData icon;
  final String label;
  final String time;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(
        color: done ? tokens.safeBackground : colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: done ? tokens.safeForeground.withValues(alpha: 0.35) : tokens.cardBorder,
        ),
      ),
      child: Column(
        children: [
          Icon(
            done ? Icons.check_circle_rounded : icon,
            size: 20,
            color: done ? tokens.safeForeground : colors.primary,
          ),
          const SizedBox(height: 6),
          Text(label, style: context.textStyles.labelLarge),
          Text(time, style: context.textStyles.labelSmall),
        ],
      ),
    );
  }
}
