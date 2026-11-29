import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Editorial 4-step animated onboarding inspired by Dribbble medical apps:
/// generous whitespace, parallax illustration stages (`HecwaAssetSlot`),
/// zero nested boxes, and live Urdu/Pashto/Hindi/English + Bara Text switching.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pageController = PageController();
  double _pageOffset = 0.0;
  int _currentPage = 0;

  static const _totalPages = 4;

  @override
  void initState() {
    super.initState();
    _pageController.addListener(() {
      if (_pageController.hasClients && mounted) {
        setState(() => _pageOffset = _pageController.page ?? 0.0);
      }
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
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
        duration: const Duration(milliseconds: 420),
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
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: Column(
              children: [
                // Minimal Top Bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 14, 16, 4),
                  child: Row(
                    children: [
                      if (_currentPage > 0)
                        IconButton(
                          onPressed: () {
                            _pageController.previousPage(
                              duration: const Duration(milliseconds: 340),
                              curve: Curves.easeOutCubic,
                            );
                          },
                          icon: const Icon(LucideIcons.arrowLeft, size: 22),
                        )
                      else
                        Expanded(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const HecwaBrandLogo(preset: HecwaLogoSize.header),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  l10n.t('app_name'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.textStyles.titleLarge?.copyWith(
                                    color: colors.primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (_currentPage > 0) const Spacer(),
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

                // Editorial PageView
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    onPageChanged: (idx) => setState(() => _currentPage = idx),
                    children: [
                      _LanguageSelectionSlide(
                        settings: settings,
                        l10n: l10n,
                        onSelectLanguage: (lang) => ref
                            .read(appSettingsProvider.notifier)
                            .setLanguage(lang),
                        onToggleBaraText: (val) => ref
                            .read(appSettingsProvider.notifier)
                            .setBaraText(val),
                      ),
                      _EditorialStorySlide(
                        parallaxDelta: _pageOffset - 1,
                        assetPath: 'assets/illustrations/onboarding_scan.png',
                        slotLabel: 'Handwritten Parchi & Lab Scanner',
                        dimensionsHint: '640×520',
                        title: l10n.t('ob1_title'),
                        body: l10n.t('ob1_body'),
                      ),
                      _EditorialStorySlide(
                        parallaxDelta: _pageOffset - 2,
                        assetPath: 'assets/illustrations/onboarding_safety.png',
                        slotLabel: 'Safety Shield & PKR Savings',
                        dimensionsHint: '640×520',
                        title: l10n.t('ob2_title'),
                        body: l10n.t('ob2_body'),
                      ),
                      _EditorialStorySlide(
                        parallaxDelta: _pageOffset - 3,
                        assetPath: 'assets/illustrations/onboarding_offline.png',
                        slotLabel: 'Dose Reminders & Offline Gemma',
                        dimensionsHint: '640×520',
                        title: l10n.t('ob3_title'),
                        body: l10n.t('ob3_body'),
                      ),
                    ],
                  ),
                ),

                // Calm Bottom Navigation Bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Morphing Pill Indicator
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(_totalPages, (idx) {
                          final active = idx == _currentPage;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            width: active ? 28 : 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: active
                                  ? colors.primary
                                  : tokens.subtleBorder,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        child: BouncyTap(
                          child: FilledButton(
                            onPressed: _nextPage,
                            child: Text(
                              _currentPage == _totalPages - 1
                                  ? l10n.t('get_started')
                                  : l10n.t('next'),
                            ),
                          ),
                        ),
                      ),
                      if (kIsWeb || _currentPage == _totalPages - 1) ...[
                        const SizedBox(height: 10),
                        TextButton(
                          onPressed: _launchInstantDemo,
                          child: Text(l10n.t('try_demo')),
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

class _LanguageSelectionSlide extends StatelessWidget {
  const _LanguageSelectionSlide({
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
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FadeSlideIn(
            child: Text(
              l10n.t('choose_language'),
              style: context.textStyles.displaySmall,
            ),
          ),
          const SizedBox(height: 8),
          FadeSlideIn(
            delay: const Duration(milliseconds: 60),
            child: Text(
              l10n.t('choose_language_sub'),
              style: context.textStyles.bodyLarge?.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 24),
          ...HecwaLanguage.values.asMap().entries.map((entry) {
            final idx = entry.key;
            final lang = entry.value;
            final selected = settings.language == lang;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: FadeSlideIn(
                delay: Duration(milliseconds: 90 + (idx * 40)),
                child: HecwaSurface(
                  radius: 20,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                  color: selected
                      ? tokens.primarySoftTint
                      : tokens.surfaceElevated,
                  onTap: () => onSelectLanguage(lang),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          lang.nativeName,
                          style: context.textStyles.titleMedium?.copyWith(
                            color: selected
                                ? colors.primary
                                : tokens.textPrimary,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        lang.englishName,
                        style: context.textStyles.bodyMedium?.copyWith(
                          color: selected
                              ? colors.primary.withValues(alpha: 0.85)
                              : tokens.textMuted,
                        ),
                      ),
                      const SizedBox(width: 14),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: selected ? colors.primary : Colors.transparent,
                          border: Border.all(
                            color: selected
                                ? colors.primary
                                : tokens.subtleBorder,
                            width: 1.8,
                          ),
                        ),
                        child: selected
                            ? const Icon(
                                LucideIcons.check,
                                size: 13,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 12),
          // Clean Bara Text accessibility row (no nested cards)
          HecwaSurface(
            radius: 20,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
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
            ),
          ),
        ],
      ),
    );
  }
}

class _EditorialStorySlide extends StatelessWidget {
  const _EditorialStorySlide({
    required this.parallaxDelta,
    required this.assetPath,
    required this.slotLabel,
    required this.dimensionsHint,
    required this.title,
    required this.body,
  });

  final double parallaxDelta;
  final String assetPath;
  final String slotLabel;
  final String dimensionsHint;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final tokens = context.hecwaColors;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Transform.translate(
            offset: Offset(parallaxDelta * -32, 0),
            child: HecwaAssetSlot(
              assetPath: assetPath,
              label: slotLabel,
              dimensionsHint: dimensionsHint,
              width: double.infinity,
              height: 290,
              radius: 30,
            ),
          ),
          const SizedBox(height: 36),
          Text(
            title,
            textAlign: TextAlign.center,
            style: context.textStyles.displaySmall,
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              body,
              textAlign: TextAlign.center,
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
