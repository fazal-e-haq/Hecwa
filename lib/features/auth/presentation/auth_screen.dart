import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Calm, clean Auth & Zero-Login Try Demo gateway (zero nested cards).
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
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorMessage =
              'Could not start demo right now. Please check your internet connection and try again.',
        );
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
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorMessage =
              'Google Sign-In did not complete. You can try again or continue with Instant Demo.',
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
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage = 'Guest sign-in could not complete.');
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
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Minimal Header: Responsive Brand Logo + Quiet Language Selector
                  Row(
                    children: [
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
                      const SizedBox(width: 8),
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
                                  '${lang.nativeName} · ${lang.englishName}',
                                ),
                              ),
                            )
                            .toList(),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.globe,
                                size: 16,
                                color: tokens.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                settings.language.nativeName,
                                style: context.textStyles.labelLarge?.copyWith(
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 24),

                  // Editorial Illustration Stage
                  const FadeSlideIn(
                    child: HecwaAssetSlot(
                      assetPath: 'assets/illustrations/auth_hero.png',
                      label: 'Warm Family Health Companion',
                      dimensionsHint: '560×400',
                      width: double.infinity,
                      height: 220,
                      radius: 28,
                    ),
                  ),

                  const SizedBox(height: 28),

                  FadeSlideIn(
                    delay: const Duration(milliseconds: 70),
                    child: Text(
                      l10n.t('auth_title'),
                      textAlign: TextAlign.center,
                      style: context.textStyles.headlineMedium,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 110),
                    child: Text(
                      l10n.t('auth_subtitle'),
                      textAlign: TextAlign.center,
                      style: context.textStyles.bodyLarge?.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),

                  const SizedBox(height: 30),

                  // Clean Action Stack (3 serene pill buttons, zero nested boxes)
                  FadeSlideIn(
                    delay: const Duration(milliseconds: 150),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        BouncyTap(
                          enabled: !_anyBusy,
                          child: FilledButton.icon(
                            onPressed: _anyBusy ? null : _handleTryDemo,
                            icon: _busyDemo
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(LucideIcons.sparkles, size: 19),
                            label: Text(l10n.t('try_demo')),
                          ),
                        ),
                        const SizedBox(height: 12),
                        BouncyTap(
                          enabled: !_anyBusy,
                          child: HecwaSurface(
                            radius: 999,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 16,
                            ),
                            onTap: _anyBusy ? null : _handleGoogleSignIn,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (_busyGoogle)
                                  SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: colors.primary,
                                    ),
                                  )
                                else
                                  Image.asset(
                                    'assets/icons/google_g.png',
                                    width: 20,
                                    height: 20,
                                    errorBuilder: (_, _, _) => Icon(
                                      LucideIcons.circleUser,
                                      size: 20,
                                      color: colors.primary,
                                    ),
                                  ),
                                const SizedBox(width: 10),
                                Text(
                                  l10n.t('continue_google'),
                                  style: context.textStyles.labelLarge?.copyWith(
                                    fontSize: 15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextButton(
                          onPressed: _anyBusy ? null : _handleGuestSignIn,
                          child: _busyGuest
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: colors.primary,
                                  ),
                                )
                              : Text(l10n.t('continue_guest')),
                        ),
                      ],
                    ),
                  ),

                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _errorMessage!,
                      textAlign: TextAlign.center,
                      style: context.textStyles.bodyMedium?.copyWith(
                        color: tokens.dangerForeground,
                      ),
                    ),
                  ],

                  const SizedBox(height: 20),
                  SubtleDisclaimerText(text: l10n.t('disclaimer')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
