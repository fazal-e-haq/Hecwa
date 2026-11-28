import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Animated clinical splash screen with pulsing emerald halo and live ECG wave.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key, this.autoNavigate = true});

  final bool autoNavigate;

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _introController;
  late final AnimationController _pulseController;
  late final Animation<double> _logoScale;
  late final Animation<double> _logoFade;
  late final Animation<double> _textFade;
  late final Animation<Offset> _textSlide;

  @override
  void initState() {
    super.initState();
    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();

    _logoScale = Tween<double>(begin: 0.72, end: 1.0).animate(
      CurvedAnimation(
        parent: _introController,
        curve: const Interval(0.0, 0.65, curve: Curves.easeOutBack),
      ),
    );
    _logoFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _introController,
        curve: const Interval(0.0, 0.45, curve: Curves.easeOut),
      ),
    );
    _textFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _introController,
        curve: const Interval(0.4, 0.9, curve: Curves.easeOut),
      ),
    );
    _textSlide = Tween<Offset>(begin: const Offset(0, 16), end: Offset.zero)
        .animate(
          CurvedAnimation(
            parent: _introController,
            curve: const Interval(0.4, 1.0, curve: Curves.easeOutCubic),
          ),
        );

    _introController.forward();

    if (widget.autoNavigate) {
      Future.delayed(const Duration(milliseconds: 1750), _navigateNext);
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
    _introController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final colors = context.colors;
    final tokens = context.hecwaColors;

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Spacer(flex: 3),
                  AnimatedBuilder(
                    animation: Listenable.merge([
                      _introController,
                      _pulseController,
                    ]),
                    builder: (context, child) {
                      final wave = _pulseController.value;
                      return SizedBox(
                        width: 176,
                        height: 176,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            // Outer expanding clinical mint ring
                            Transform.scale(
                              scale: 0.85 + (wave * 0.45),
                              child: Opacity(
                                opacity: (1.0 - wave).clamp(0.0, 1.0) * 0.45,
                                child: Container(
                                  width: 120,
                                  height: 120,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: colors.primary,
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // Inner soft mint halo
                            Container(
                              width: 112,
                              height: 112,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: tokens.primarySoftTint.withValues(
                                  alpha: 0.55,
                                ),
                              ),
                            ),
                            Opacity(
                              opacity: _logoFade.value,
                              child: Transform.scale(
                                scale: _logoScale.value,
                                child: const HecwaLogoMark(
                                  size: 82,
                                  showGlow: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  AnimatedBuilder(
                    animation: _introController,
                    builder: (context, child) {
                      return Opacity(
                        opacity: _textFade.value,
                        child: Transform.translate(
                          offset: _textSlide.value,
                          child: child,
                        ),
                      );
                    },
                    child: Column(
                      children: [
                        Text(
                          l10n.t('app_name'),
                          style: context.textStyles.displaySmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n.t('tagline'),
                          textAlign: TextAlign.center,
                          style: context.textStyles.titleMedium?.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        StatusPillBadge(
                          label: l10n.t('splash_subtitle'),
                          tone: ClinicalTone.primary,
                          icon: Icons.auto_awesome_rounded,
                        ),
                      ],
                    ),
                  ),
                  const Spacer(flex: 2),
                  // Subtle animated ECG pulse divider
                  AnimatedBuilder(
                    animation: _pulseController,
                    builder: (context, _) {
                      return SizedBox(
                        width: 210,
                        height: 32,
                        child: CustomPaint(
                          painter: _EcgWavePainter(
                            progress: _pulseController.value,
                            color: colors.primary,
                            trackColor: tokens.cardBorder,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Pashto · اردو · हिन्दी · English',
                    style: context.textStyles.labelMedium?.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 28),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EcgWavePainter extends CustomPainter {
  _EcgWavePainter({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height * 0.55;
    final path = Path()
      ..moveTo(0, midY)
      ..lineTo(size.width * 0.28, midY)
      ..lineTo(size.width * 0.36, midY - 4)
      ..lineTo(size.width * 0.42, midY + 4)
      ..lineTo(size.width * 0.48, midY - 14)
      ..lineTo(size.width * 0.54, midY + 11)
      ..lineTo(size.width * 0.60, midY - 5)
      ..lineTo(size.width * 0.66, midY)
      ..lineTo(size.width, midY);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, trackPaint);

    final metrics = path.computeMetrics().first;
    final length = metrics.length;
    final segmentLength = length * 0.38;
    final start = ((progress * 1.4) - 0.2) * length;
    final clampedStart = math.max(0.0, start);
    final clampedEnd = math.min(length, start + segmentLength);

    if (clampedEnd > clampedStart) {
      final activePath = metrics.extractPath(clampedStart, clampedEnd);
      final activePaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(activePath, activePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _EcgWavePainter oldDelegate) =>
      oldDelegate.progress != progress;
}
