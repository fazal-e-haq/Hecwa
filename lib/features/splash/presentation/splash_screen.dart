import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Minimal, serene animated splash screen with breathing logo slot and calm typography.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key, this.autoNavigate = true});

  final bool autoNavigate;

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _introCtrl;
  late final AnimationController _breatheCtrl;
  late final Animation<double> _fadeIn;
  late final Animation<double> _scaleIn;

  @override
  void initState() {
    super.initState();
    _introCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
    _breatheCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);

    _fadeIn = CurvedAnimation(parent: _introCtrl, curve: Curves.easeOut);
    _scaleIn = Tween<double>(begin: 0.86, end: 1.0).animate(
      CurvedAnimation(parent: _introCtrl, curve: Curves.easeOutCubic),
    );

    _introCtrl.forward();
    if (widget.autoNavigate) {
      Future.delayed(const Duration(milliseconds: 1650), _navigateNext);
    }
  }

  void _navigateNext() {
    if (!mounted) return;
    final user = ref.read(authServiceProvider).currentUser;
    final settings = ref.read(appSettingsProvider);
    if (user != null) {
      context.go('/home');
    } else if (settings.hasSeenOnboarding) {
      context.go('/auth');
    } else {
      context.go('/onboarding');
    }
  }

  @override
  void dispose() {
    _introCtrl.dispose();
    _breatheCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    final logoSize = HecwaBrandLogo.resolveSize(context, HecwaLogoSize.splash);
    final auraSize = logoSize * 1.42;

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: AnimatedBuilder(
              animation: Listenable.merge([_introCtrl, _breatheCtrl]),
              builder: (context, _) {
                final auraScale = 1.0 + (_breatheCtrl.value * 0.14);
                return FadeTransition(
                  opacity: _fadeIn,
                  child: ScaleTransition(
                    scale: _scaleIn,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            Transform.scale(
                              scale: auraScale,
                              child: Container(
                                width: auraSize,
                                height: auraSize,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: tokens.primarySoftTint.withValues(
                                    alpha: 0.65,
                                  ),
                                ),
                              ),
                            ),
                            HecwaBrandLogo(
                              preset: HecwaLogoSize.splash,
                              sizeOverride: logoSize,
                              elevated: true,
                            ),
                          ],
                        ),
                        SizedBox(height: (logoSize * 0.26).clamp(16.0, 32.0)),
                        Text(
                          l10n.t('app_name'),
                          textAlign: TextAlign.center,
                          style: context.textStyles.displaySmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          l10n.t('tagline'),
                          textAlign: TextAlign.center,
                          style: context.textStyles.bodyLarge?.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
