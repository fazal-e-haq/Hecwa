import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/hecwa_ai_orb.dart' show shouldRunAmbientMotion;

/// Reusable centered Hecwa splash branding shared between [SplashScreen]
/// and the opening splash phase of [OnboardingScreen].
class HecwaSplashBrandContent extends StatelessWidget {
  const HecwaSplashBrandContent({
    super.key,
    required this.appName,
    required this.tagline,
    this.auraScale = 1.0,
    this.logoScale = 1.0,
    this.contentOpacity = 1.0,
  });

  final String appName;
  final String tagline;
  final double auraScale;
  final double logoScale;
  final double contentOpacity;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tokens = context.hecwaColors;
    final logoSize = HecwaBrandLogo.resolveSize(context, HecwaLogoSize.splash);
    final auraSize = logoSize * 1.44;

    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Opacity(
            opacity: contentOpacity.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: logoScale,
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
                              alpha: 0.68,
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
                  AppText(
                    appName,
                    variant: AppTextVariant.displaySmall,
                    textAlign: TextAlign.center,
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                  const SizedBox(height: 8),
                  AppText(
                    tagline,
                    variant: AppTextVariant.bodyLarge,
                    textAlign: TextAlign.center,
                    color: tokens.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Minimal, serene animated splash screen with breathing logo slot and calm typography.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _introCtrl;
  late final AnimationController _breatheCtrl;
  late final Animation<double> _fadeIn;
  late final Animation<double> _scaleIn;
  bool _breatheStarted = false;

  @override
  void initState() {
    super.initState();
    _introCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _breatheCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );

    _fadeIn = CurvedAnimation(parent: _introCtrl, curve: Curves.easeOut);
    _scaleIn = Tween<double>(
      begin: 0.86,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _introCtrl, curve: Curves.easeOutCubic));

    _introCtrl.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final allowAmbient = shouldRunAmbientMotion(context);
    if (allowAmbient && !_breatheStarted) {
      _breatheStarted = true;
      _breatheCtrl.repeat(reverse: true);
    } else if (!allowAmbient && _breatheStarted) {
      _breatheStarted = false;
      _breatheCtrl.stop();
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
    final tokens = context.hecwaColors;

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: AnimatedBuilder(
        animation: Listenable.merge([_introCtrl, _breatheCtrl]),
        builder: (context, _) => HecwaSplashBrandContent(
          appName: l10n.t('app_name'),
          tagline: l10n.t('tagline'),
          auraScale: 1.0 + (_breatheCtrl.value * 0.14),
          logoScale: _scaleIn.value,
          contentOpacity: _fadeIn.value,
        ),
      ),
    );
  }
}
