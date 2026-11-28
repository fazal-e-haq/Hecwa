import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Unified Authentication & Zero-Login Try Demo gateway for Android and Flutter Web.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  bool _busyGoogle = false;
  bool _busyDemo = false;
  bool _busyGuest = false;
  String? _errorMessage;

  bool get _anyBusy => _busyGoogle || _busyDemo || _busyGuest;

  Future<void> _handleTryDemo() async {
    setState(() {
      _busyDemo = true;
      _errorMessage = null;
    });
    try {
      await ref.read(authServiceProvider).signInAnonymously();
      await ref.read(appSettingsProvider.notifier).completeOnboarding();
      await ref.read(familyProfilesProvider.notifier).seedDemoHousehold();
      if (mounted) context.go('/home');
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Demo sign-in failed: $e');
      }
    } finally {
      if (mounted) setState(() => _busyDemo = false);
    }
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _busyGoogle = true;
      _errorMessage = null;
    });
    try {
      await ref.read(authServiceProvider).signInWithGoogle();
      await ref.read(appSettingsProvider.notifier).completeOnboarding();
      await ref.read(appSettingsProvider.notifier).setDemoMode(false);
      await ref.read(familyProfilesProvider.notifier).refreshFromCloud();
      if (mounted) context.go('/home');
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage =
              'Google Sign-In did not complete. You can try again or use Instant Demo / Guest mode.',
        );
      }
    } finally {
      if (mounted) setState(() => _busyGoogle = false);
    }
  }

  Future<void> _handleGuestSignIn() async {
    setState(() {
      _busyGuest = true;
      _errorMessage = null;
    });
    try {
      await ref.read(authServiceProvider).signInAnonymously();
      await ref.read(appSettingsProvider.notifier).completeOnboarding();
      await ref.read(appSettingsProvider.notifier).setDemoMode(false);
      await ref.read(familyProfilesProvider.notifier).refreshFromCloud();
      if (mounted) context.go('/home');
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Guest sign-in failed: $e');
      }
    } finally {
      if (mounted) setState(() => _busyGuest = false);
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
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top Language Switcher + Bara Text pill
                  FadeSlideIn(
                    child: Row(
                      children: [
                        const HecwaLogoMark(size: 46, showGlow: true),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.t('app_name'),
                              style: context.textStyles.headlineSmall?.copyWith(
                                color: colors.primary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              l10n.t('tagline'),
                              style: context.textStyles.bodyMedium,
                            ),
                          ],
                        ),
                        const Spacer(),
                        PopupMenuButton<HecwaLanguage>(
                          initialValue: settings.language,
                          onSelected: (lang) => ref
                              .read(appSettingsProvider.notifier)
                              .setLanguage(lang),
                          itemBuilder: (_) => HecwaLanguage.values
                              .map(
                                (lang) => PopupMenuItem(
                                  value: lang,
                                  child: Text(
                                    '${lang.nativeName} (${lang.englishName})',
                                  ),
                                ),
                              )
                              .toList(),
                          child: StatusPillBadge(
                            label: settings.language.nativeName,
                            tone: ClinicalTone.primary,
                            icon: Icons.translate_rounded,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 28),

                  FadeSlideIn(
                    delay: const Duration(milliseconds: 80),
                    child: Text(
                      l10n.t('auth_title'),
                      style: context.textStyles.headlineMedium,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 120),
                    child: Text(
                      l10n.t('auth_subtitle'),
                      style: context.textStyles.bodyLarge?.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Prominent Zero-Login Try Demo Card (Judge Experience)
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 160),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            colors.primary,
                            colors.secondary,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'ZERO-LOGIN JUDGE DEMO',
                                  style: context.textStyles.labelSmall
                                      ?.copyWith(
                                        color: Colors.white,
                                        letterSpacing: 0.7,
                                      ),
                                ),
                              ),
                              const Spacer(),
                              const Icon(
                                Icons.bolt_rounded,
                                color: Colors.white,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Pre-seeded Pakistani Family (Ammi, Abbu, Self)',
                            style: context.textStyles.titleLarge?.copyWith(
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Instantly explores active medications, duplicate-salt alerts, verified PKR savings, vitals, and cached daily diet guide.',
                            style: context.textStyles.bodyMedium?.copyWith(
                              color: Colors.white.withValues(alpha: 0.9),
                            ),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _anyBusy ? null : _handleTryDemo,
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: colors.primary,
                              ),
                              icon: _busyDemo
                                  ? SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: colors.primary,
                                      ),
                                    )
                                  : const Icon(Icons.play_arrow_rounded),
                              label: Text(l10n.t('try_demo')),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 18),

                  // Google Sign-In & Guest Card
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 220),
                    child: ClinicalCard(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          FilledButton.icon(
                            onPressed: _anyBusy ? null : _handleGoogleSignIn,
                            icon: _busyGoogle
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.account_circle_outlined),
                            label: Text(l10n.t('continue_google')),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _anyBusy ? null : _handleGuestSignIn,
                            icon: _busyGuest
                                ? SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: colors.primary,
                                    ),
                                  )
                                : const Icon(Icons.person_outline_rounded),
                            label: Text(l10n.t('continue_guest')),
                          ),
                          if (_errorMessage != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: tokens.dangerBackground,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                _errorMessage!,
                                style: context.textStyles.bodyMedium?.copyWith(
                                  color: tokens.dangerForeground,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 18),

                  // Replay Onboarding link + Disclaimer
                  Center(
                    child: TextButton.icon(
                      onPressed: () => context.go('/onboarding'),
                      icon: const Icon(Icons.auto_stories_outlined, size: 18),
                      label: const Text('Replay Guided Tour'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  MedicalDisclaimerBanner(text: l10n.t('disclaimer')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
