import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/state/app_providers.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/app_widgets.dart';
import '../../../core/widgets/hecwa_ai_orb.dart' show shouldRunAmbientMotion;
import '../../../core/widgets/hecwa_illustration.dart';
import '../../splash/presentation/splash_screen.dart';

class _OnboardingSlideSpec {
  const _OnboardingSlideSpec({
    required this.titleKey,
    required this.bodyKey,
    required this.artwork,
    required this.lightBg,
    required this.lightAccent,
    required this.darkBg,
    required this.darkAccent,
  });

  final String titleKey;
  final String bodyKey;
  final HecwaArtwork artwork;
  final Color lightBg;
  final Color lightAccent;
  final Color darkBg;
  final Color darkAccent;
}

/// Choreographed Splash + Circular-Reveal Onboarding experience:
///
/// 1. **Splash Phase** (when [showSplashIntro] is true): displays Hecwa's breathing
///    brand splash for a calm beat (`~1.05s`), then blooms **Circle #1** in full-screen
///    Clinical Emerald directly from center.
/// 2. **Mid-Expansion Reveal**: during each expanding circle (`t = 0.28 → 0.80` — neither
///    at start nor waiting until full coverage), the slide's illustration, headline,
///    subtitle, Skip, and Next controls emerge smoothly inside the color wave.
/// 3. **Random-Origin Next Transitions**: tapping **Next** spawns a fresh expanding
///    circle from a new randomized screen coordinate in a distinct harmonious color
///    (Clinical Emerald → Ocean Teal → Twilight Indigo) while revealing the next slide
///    mid-expansion.
/// 4. **Dissolve Exit**: tapping **Get Started** on the final slide — or tapping **Skip**
///    on any slide — smoothly dissolves all foreground elements and the colored backdrop
///    into the app canvas before transitioning into the Welcome / Auth screen.
///
/// Fully responsive across tiny phones (`320×568`), landscape (`640×360`), RTL + Bara
/// Text (`360×780`), tablets (`768×1024`), and desktop (`1440×900`) in Light & Dark modes.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, this.showSplashIntro = false});

  /// When `true` (used on real app launch), opens with the Hecwa splash intro
  /// before automatically blooming Circle #1 into Slide 1.
  final bool showSplashIntro;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen>
    with TickerProviderStateMixin {
  static const _slides = <_OnboardingSlideSpec>[
    _OnboardingSlideSpec(
      titleKey: 'ob1_title',
      bodyKey: 'ob1_body',
      artwork: HecwaArtwork.scan,
      lightBg: Color(0xFF0E7C6B),
      lightAccent: Color(0xFF19A58F),
      darkBg: Color(0xFF0A3F37),
      darkAccent: Color(0xFF13685B),
    ),
    _OnboardingSlideSpec(
      titleKey: 'ob2_title',
      bodyKey: 'ob2_body',
      artwork: HecwaArtwork.safety,
      lightBg: Color(0xFF175C80),
      lightAccent: Color(0xFF2683B0),
      darkBg: Color(0xFF0E344A),
      darkAccent: Color(0xFF185475),
    ),
    _OnboardingSlideSpec(
      titleKey: 'ob3_title',
      bodyKey: 'ob3_body',
      artwork: HecwaArtwork.offline,
      lightBg: Color(0xFF3A417D),
      lightAccent: Color(0xFF5660AD),
      darkBg: Color(0xFF1E2248),
      darkAccent: Color(0xFF333A73),
    ),
  ];

  final math.Random _rng = math.Random();

  late final AnimationController _splashHoldCtrl;
  late final AnimationController _revealCtrl;
  late final AnimationController _dissolveCtrl;
  late final AnimationController _ambientCtrl;

  /// Current settled index: `-1` = Splash intro, `0..2` = Onboarding slides.
  late int _currentIndex = widget.showSplashIntro ? -1 : 0;

  /// Active transition indices when [_isRevealing] is true.
  int _fromIndex = -1;
  int _toIndex = 0;

  /// Normalized circle spawn point `(0..1, 0..1)` for the active circle reveal.
  Offset _revealOrigin = const Offset(0.5, 0.45);
  Offset _lastOrigin = const Offset(0.5, 0.45);

  bool _isRevealing = false;
  bool _isDissolving = false;
  bool _splashTriggered = false;
  bool _ambientStarted = false;
  bool _finished = false;

  @override
  void initState() {
    super.initState();

    _splashHoldCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1120),
    )..addStatusListener((status) {
      if (status == AnimationStatus.completed &&
          mounted &&
          _currentIndex == -1 &&
          !_isRevealing &&
          !_isDissolving) {
        _startCircleReveal(toIndex: 0, origin: const Offset(0.5, 0.45));
      }
    });

    _revealCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 840),
    )..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() {
          _currentIndex = _toIndex;
          _isRevealing = false;
        });
      }
    });

    _dissolveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        _commitFinished();
      }
    });

    _ambientCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final allowAmbient = shouldRunAmbientMotion(context);

    if (allowAmbient && !_ambientStarted) {
      _ambientStarted = true;
      _ambientCtrl.repeat();
    } else if (!allowAmbient && _ambientStarted) {
      _ambientStarted = false;
      _ambientCtrl.stop();
    }

    if (widget.showSplashIntro && !_splashTriggered) {
      _splashTriggered = true;
      if (reducedMotion) {
        _currentIndex = 0;
      } else {
        _splashHoldCtrl.forward();
      }
    }
  }

  @override
  void dispose() {
    _splashHoldCtrl.dispose();
    _revealCtrl.dispose();
    _dissolveCtrl.dispose();
    _ambientCtrl.dispose();
    super.dispose();
  }

  /// Picks a visibly fresh random origin point inside the viewport, keeping
  /// a minimum separation from the previous origin so each tap blooms from a
  /// genuinely different spot on screen.
  Offset _pickRandomOrigin() {
    Offset candidate = const Offset(0.82, 0.22);
    for (var attempt = 0; attempt < 14; attempt++) {
      final fx = 0.10 + _rng.nextDouble() * 0.80;
      final fy = 0.12 + _rng.nextDouble() * 0.74;
      candidate = Offset(fx, fy);
      if ((candidate - _lastOrigin).distance >= 0.34) break;
    }
    _lastOrigin = candidate;
    return candidate;
  }

  void _startCircleReveal({required int toIndex, required Offset origin}) {
    if (_isDissolving || _finished) return;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (reducedMotion) {
      setState(() {
        _currentIndex = toIndex;
        _isRevealing = false;
      });
      return;
    }
    setState(() {
      _fromIndex = _isRevealing ? _toIndex : _currentIndex;
      _toIndex = toIndex;
      _revealOrigin = origin;
      _isRevealing = true;
    });
    _revealCtrl.forward(from: 0.0);
  }

  void _handleNext() {
    if (_isDissolving || _finished) return;
    // Allow rapid taps once the incoming slide has mostly arrived (> 65%).
    if (_isRevealing && _revealCtrl.value < 0.65) return;

    final activeIdx = _isRevealing ? _toIndex : _currentIndex;
    if (activeIdx < 0) return;

    if (activeIdx >= _slides.length - 1) {
      _startDissolveExit();
      return;
    }

    _startCircleReveal(
      toIndex: activeIdx + 1,
      origin: _pickRandomOrigin(),
    );
  }

  void _startDissolveExit() {
    if (_isDissolving || _finished) return;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (reducedMotion) {
      _commitFinished();
      return;
    }
    // Freeze the currently visible slide before dissolving everything smoothly.
    final visibleIdx = _isRevealing
        ? (_revealCtrl.value >= 0.32 ? _toIndex : _fromIndex)
        : _currentIndex;
    _splashHoldCtrl.stop();
    _revealCtrl.stop();
    setState(() {
      _currentIndex = visibleIdx;
      _isRevealing = false;
      _isDissolving = true;
    });
    _dissolveCtrl.forward(from: 0.0);
  }

  void _commitFinished() {
    if (_finished) return;
    _finished = true;
    ref.read(onboardingFinishedThisLaunchProvider.notifier).state = true;
  }

  Color _bgForIndex(int index, HecwaColors tokens, bool isDark) {
    if (index < 0 || index >= _slides.length) return tokens.canvas;
    final spec = _slides[index];
    return isDark ? spec.darkBg : spec.lightBg;
  }

  Color _accentForIndex(int index, HecwaColors tokens, bool isDark) {
    if (index < 0 || index >= _slides.length) return tokens.primarySoftTint;
    final spec = _slides[index];
    return isDark ? spec.darkAccent : spec.lightAccent;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = ref.watch(l10nProvider);
    final tokens = context.hecwaColors;
    final isDark = context.isDark;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: AnimatedBuilder(
        animation: Listenable.merge([
          _splashHoldCtrl,
          _revealCtrl,
          _dissolveCtrl,
          _ambientCtrl,
        ]),
        builder: (context, _) {
          final dissolveT = _isDissolving
              ? Curves.easeOutCubic.transform(_dissolveCtrl.value)
              : 0.0;
          final revealT = _isRevealing ? _revealCtrl.value : 1.0;

          final baseColor = _isRevealing
              ? _bgForIndex(_fromIndex, tokens, isDark)
              : _bgForIndex(_currentIndex, tokens, isDark);
          final baseAccent = _isRevealing
              ? _accentForIndex(_fromIndex, tokens, isDark)
              : _accentForIndex(_currentIndex, tokens, isDark);

          return Stack(
            fit: StackFit.expand,
            children: [
              // 1. Base Backdrop (either Splash canvas or previous slide color)
              if (_isDissolving)
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _DissolveBackdropPainter(
                      color: baseColor,
                      accent: baseAccent,
                      progress: dissolveT,
                    ),
                  ),
                )
              else if (_isRevealing || _currentIndex >= 0)
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _CircleRevealBackdropPainter(
                      baseColor: baseColor,
                      baseAccent: baseAccent,
                      revealColor: _isRevealing
                          ? _bgForIndex(_toIndex, tokens, isDark)
                          : null,
                      revealAccent: _isRevealing
                          ? _accentForIndex(_toIndex, tokens, isDark)
                          : null,
                      origin: _revealOrigin,
                      revealProgress: _isRevealing
                          ? Curves.easeInOutCubic.transform(revealT)
                          : 0.0,
                      ambientPhase: _ambientCtrl.value * math.pi * 2,
                      isBaseSplash:
                          (_isRevealing ? _fromIndex : _currentIndex) < 0,
                    ),
                  ),
                ),

              // 2. Outgoing Stage (Splash or previous slide fading as circle sweeps in)
              if (_isRevealing && revealT < 0.36)
                IgnorePointer(
                  child: _buildStageContent(
                    context: context,
                    stageIndex: _fromIndex,
                    l10n: l10n,
                    reducedMotion: reducedMotion,
                    illustProgress: 1.0 - (revealT / 0.34).clamp(0.0, 1.0),
                    copyProgress: 1.0 - (revealT / 0.30).clamp(0.0, 1.0),
                    controlsProgress: 1.0 - (revealT / 0.28).clamp(0.0, 1.0),
                    dissolveProgress: 0.0,
                    isOutgoing: true,
                  ),
                ),

              // 3. Active or Mid-Expansion Incoming Stage
              if (_isRevealing)
                _buildStageContent(
                  context: context,
                  stageIndex: _toIndex,
                  l10n: l10n,
                  reducedMotion: reducedMotion,
                  // Emerges smoothly DURING circle expansion (t = 0.28 → 0.84) —
                  // NOT at start (0.0) and NOT waiting until full screen (1.0)!
                  illustProgress: const Interval(
                    0.28,
                    0.74,
                    curve: Curves.easeOutCubic,
                  ).transform(revealT),
                  copyProgress: const Interval(
                    0.35,
                    0.82,
                    curve: Curves.easeOutCubic,
                  ).transform(revealT),
                  controlsProgress: const Interval(
                    0.40,
                    0.88,
                    curve: Curves.easeOutCubic,
                  ).transform(revealT),
                  dissolveProgress: 0.0,
                  isOutgoing: false,
                )
              else
                _buildStageContent(
                  context: context,
                  stageIndex: _currentIndex,
                  l10n: l10n,
                  reducedMotion: reducedMotion,
                  illustProgress: 1.0,
                  copyProgress: 1.0,
                  controlsProgress: 1.0,
                  dissolveProgress: dissolveT,
                  isOutgoing: false,
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStageContent({
    required BuildContext context,
    required int stageIndex,
    required dynamic l10n,
    required bool reducedMotion,
    required double illustProgress,
    required double copyProgress,
    required double controlsProgress,
    required double dissolveProgress,
    required bool isOutgoing,
  }) {
    // Splash stage (-1)
    if (stageIndex < 0) {
      final introT = _splashHoldCtrl.value;
      final fade = const Interval(
        0.0,
        0.46,
        curve: Curves.easeOut,
      ).transform(introT);
      final scale = 0.86 +
          0.14 *
              const Interval(
                0.0,
                0.50,
                curve: Curves.easeOutCubic,
              ).transform(introT);
      final pulse = introT > 0.45
          ? 1.0 + math.sin((introT - 0.45) * math.pi * 2.4) * 0.09
          : 1.0;

      final effectiveOpacity =
          (fade * illustProgress * (1.0 - dissolveProgress)).clamp(0.0, 1.0);
      final effectiveScale =
          scale * (isOutgoing ? (0.94 + 0.06 * illustProgress) : 1.0);

      return HecwaSplashBrandContent(
        appName: l10n.t('app_name') as String,
        tagline: l10n.t('tagline') as String,
        auraScale: pulse,
        logoScale: effectiveScale,
        contentOpacity: effectiveOpacity,
      );
    }

    final slide = _slides[stageIndex.clamp(0, _slides.length - 1)];
    final isLastSlide = stageIndex == _slides.length - 1;
    final isDark = context.isDark;
    final buttonFg = isDark ? slide.darkBg : slide.lightBg;

    // Staggered dissolve fade curves when exiting via Skip or final Get Started
    final ctrlDissolve =
        1.0 - const Interval(0.0, 0.56).transform(dissolveProgress);
    final copyDissolve =
        1.0 - const Interval(0.08, 0.74).transform(dissolveProgress);
    final illustDissolve =
        1.0 - const Interval(0.14, 0.88).transform(dissolveProgress);

    final effectiveIllustOpacity =
        (illustProgress * illustDissolve).clamp(0.0, 1.0);
    final effectiveCopyOpacity = (copyProgress * copyDissolve).clamp(0.0, 1.0);
    final effectiveCtrlOpacity =
        (controlsProgress * ctrlDissolve).clamp(0.0, 1.0);

    final floatY = (reducedMotion || _isRevealing || _isDissolving)
        ? 0.0
        : math.sin(_ambientCtrl.value * math.pi * 2) * 5.0;

    final illustDy = isOutgoing
        ? -(1.0 - illustProgress) * 16.0
        : (1.0 - illustProgress) * 26.0 - dissolveProgress * 12.0;
    final illustScale = isOutgoing
        ? 0.92 + 0.08 * illustProgress
        : (0.86 + 0.14 * illustProgress) * (1.0 + dissolveProgress * 0.06);

    final copyDy = isOutgoing
        ? -(1.0 - copyProgress) * 12.0
        : (1.0 - copyProgress) * 20.0 - dissolveProgress * 10.0;
    final copyScale = 1.0 - dissolveProgress * 0.05;

    final ctrlDy = (1.0 - controlsProgress) * 14.0 + dissolveProgress * 14.0;

    return IgnorePointer(
      ignoring: _isDissolving || isOutgoing || effectiveCtrlOpacity < 0.25,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: Column(
              children: [
                // Top Bar: Crisp translucent Skip pill only
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 16, 4),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Opacity(
                      opacity: effectiveCtrlOpacity,
                      child: Transform.translate(
                        offset: Offset(0, -dissolveProgress * 10.0),
                        child: AppButton.text(
                          onPressed: _startDissolveExit,
                          label: l10n.t('skip') as String,
                          compact: true,
                          foregroundColor: Colors.white,
                          backgroundColor: Colors.white.withValues(alpha: 0.16),
                        ),
                      ),
                    ),
                  ),
                ),

                // Center Stage: Responsive Portrait / Landscape Illustration + Title + Subtitle
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, bounds) {
                      final wide =
                          bounds.maxWidth >= 600 &&
                          bounds.maxWidth > bounds.maxHeight;
                      final illustrationHeight = wide
                          ? math.min(bounds.maxHeight * 0.72, 270.0)
                          : (bounds.maxHeight * 0.42).clamp(136.0, 260.0);

                      final illustrationStage = Opacity(
                        opacity: effectiveIllustOpacity,
                        child: Transform.translate(
                          offset: Offset(0, floatY + illustDy),
                          child: Transform.scale(
                            scale: illustScale,
                            child: Center(
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  // Soft luminous halo behind artwork so illustrations
                                  // stay crisp and airy on every full-screen color
                                  Container(
                                    width: illustrationHeight * 0.94,
                                    height: illustrationHeight * 0.94,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: RadialGradient(
                                        colors: [
                                          Colors.white.withValues(alpha: 0.20),
                                          Colors.white.withValues(alpha: 0.04),
                                          Colors.transparent,
                                        ],
                                        stops: const [0.0, 0.62, 1.0],
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    child: HecwaIllustration(
                                      artwork: slide.artwork,
                                      height: illustrationHeight,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );

                      final copyBlock = Opacity(
                        opacity: effectiveCopyOpacity,
                        child: Transform.translate(
                          offset: Offset(0, copyDy),
                          child: Transform.scale(
                            scale: copyScale,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 500),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: wide
                                    ? CrossAxisAlignment.start
                                    : CrossAxisAlignment.center,
                                children: [
                                  AppText(
                                    l10n.t(slide.titleKey) as String,
                                    variant: AppTextVariant.displaySmall,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    height: 1.14,
                                    letterSpacing: -0.6,
                                    textAlign: wide
                                        ? TextAlign.start
                                        : TextAlign.center,
                                  ),
                                  const SizedBox(height: 12),
                                  AppText(
                                    l10n.t(slide.bodyKey) as String,
                                    variant: AppTextVariant.bodyLarge,
                                    color: Colors.white.withValues(alpha: 0.88),
                                    height: 1.48,
                                    textAlign: wide
                                        ? TextAlign.start
                                        : TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );

                      return SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(24, 6, 24, 12),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: math.max(0, bounds.maxHeight - 18),
                          ),
                          child: wide
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(flex: 5, child: illustrationStage),
                                    const SizedBox(width: 28),
                                    Expanded(flex: 5, child: copyBlock),
                                  ],
                                )
                              : Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    illustrationStage,
                                    SizedBox(
                                      height: (bounds.maxHeight * 0.055).clamp(
                                        16.0,
                                        34.0,
                                      ),
                                    ),
                                    copyBlock,
                                  ],
                                ),
                        ),
                      );
                    },
                  ),
                ),

                // Bottom Control Bar: Step Indicators + Crisp White Pill Next / Get Started
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 6, 24, 18),
                  child: Opacity(
                    opacity: effectiveCtrlOpacity,
                    child: Transform.translate(
                      offset: Offset(0, ctrlDy),
                      child: Row(
                        children: [
                          _StepIndicatorRow(
                            count: _slides.length,
                            current: stageIndex,
                            reducedMotion: reducedMotion,
                          ),
                          const Spacer(),
                          BouncyTap(
                            scale: 0.94,
                            onTap: _handleNext,
                            child: AppButton.primary(
                              onPressed: _handleNext,
                              backgroundColor: Colors.white,
                              foregroundColor: buttonFg,
                              label: isLastSlide
                                  ? (l10n.t('get_started') as String)
                                  : (l10n.t('next') as String),
                              trailingIcon:
                                  Directionality.of(context) ==
                                      TextDirection.rtl
                                  ? LucideIcons.arrowLeft
                                  : LucideIcons.arrowRight,
                            ),
                          ),
                        ],
                      ),
                    ),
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

class _StepIndicatorRow extends StatelessWidget {
  const _StepIndicatorRow({
    required this.count,
    required this.current,
    required this.reducedMotion,
  });

  final int count;
  final int current;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Step ${current + 1} of $count',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              height: 7,
              width: current == i ? 28 : 8,
              margin: const EdgeInsetsDirectional.only(end: 6),
              decoration: BoxDecoration(
                color: current == i
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.34),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
        ],
      ),
    );
  }
}

/// Paints the full-screen base slide color AND the expanding colored circle wave
/// blooming from [origin] with a soft radial gradient and subtle leading-edge ring.
class _CircleRevealBackdropPainter extends CustomPainter {
  const _CircleRevealBackdropPainter({
    required this.baseColor,
    required this.baseAccent,
    required this.revealColor,
    required this.revealAccent,
    required this.origin,
    required this.revealProgress,
    required this.ambientPhase,
    required this.isBaseSplash,
  });

  final Color baseColor;
  final Color baseAccent;
  final Color? revealColor;
  final Color? revealAccent;
  final Offset origin;
  final double revealProgress;
  final double ambientPhase;
  final bool isBaseSplash;

  static double _maxCornerDistance(Offset pt, Size size) {
    final corners = [
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ];
    var best = 0.0;
    for (final c in corners) {
      best = math.max(best, (c - pt).distance);
    }
    return best + 24.0;
  }

  void _paintAmbientSurface(
    Canvas canvas,
    Size size,
    Color bg,
    Color accent,
    Offset glowCenter,
  ) {
    final rect = Offset.zero & size;
    final radius = math.max(size.width, size.height) * 0.92;
    final paint = Paint()
      ..shader = RadialGradient(
        center: Alignment(
          ((glowCenter.dx / math.max(1.0, size.width)) * 2 - 1).clamp(-1.0, 1.0),
          ((glowCenter.dy / math.max(1.0, size.height)) * 2 - 1).clamp(-1.0, 1.0),
        ),
        radius: 1.15,
        colors: [accent, bg],
      ).createShader(rect);
    canvas.drawRect(rect, paint);

    // Subtle organic ambient contour rings for depth
    final drift = math.sin(ambientPhase) * 8.0;
    final ringPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.07)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawCircle(
      Offset(size.width * 0.5 + drift, size.height * 0.36),
      radius * 0.38,
      ringPaint,
    );
    canvas.drawCircle(
      Offset(size.width * 0.5 - drift, size.height * 0.36),
      radius * 0.56,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.045)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (isBaseSplash) {
      canvas.drawRect(Offset.zero & size, Paint()..color = baseColor);
    } else {
      _paintAmbientSurface(
        canvas,
        size,
        baseColor,
        baseAccent,
        Offset(size.width * 0.5, size.height * 0.32),
      );
    }

    if (revealColor != null && revealAccent != null && revealProgress > 0.0) {
      final center = Offset(size.width * origin.dx, size.height * origin.dy);
      final maxR = _maxCornerDistance(center, size);
      final currentR = maxR * revealProgress;

      final clipPath = Path()
        ..addOval(Rect.fromCircle(center: center, radius: currentR));

      canvas.save();
      canvas.clipPath(clipPath);
      _paintAmbientSurface(canvas, size, revealColor!, revealAccent!, center);
      canvas.restore();

      // Luminous leading-edge ripple ring while the circle is actively expanding
      if (revealProgress < 0.98) {
        final edgeAlpha = (1.0 - revealProgress) * 0.38;
        canvas.drawCircle(
          center,
          currentR,
          Paint()
            ..color = Colors.white.withValues(alpha: edgeAlpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CircleRevealBackdropPainter old) =>
      old.baseColor != baseColor ||
      old.revealColor != revealColor ||
      old.origin != origin ||
      old.revealProgress != revealProgress ||
      old.ambientPhase != ambientPhase;
}

/// Smooth full-screen dissolve backdrop painting the fading colored surface
/// plus gentle expanding mist rings that vaporize into the Welcome canvas.
class _DissolveBackdropPainter extends CustomPainter {
  const _DissolveBackdropPainter({
    required this.color,
    required this.accent,
    required this.progress,
  });

  final Color color;
  final Color accent;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final fade = (1.0 - progress).clamp(0.0, 1.0);
    if (fade <= 0.001) return;

    final rect = Offset.zero & size;
    final paint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, -0.25),
        radius: 1.15 + progress * 0.45,
        colors: [
          accent.withValues(alpha: fade),
          color.withValues(alpha: fade),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, paint);

    // Subtle dissolving mist ripples expanding gently as color fades out
    final center = Offset(size.width * 0.5, size.height * 0.44);
    final maxDim = math.max(size.width, size.height);
    for (var i = 0; i < 3; i++) {
      final r = maxDim * (0.18 + i * 0.16 + progress * (0.28 + i * 0.10));
      final ringAlpha = (fade * (0.16 - i * 0.035)).clamp(0.0, 1.0);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = Colors.white.withValues(alpha: ringAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DissolveBackdropPainter old) =>
      old.progress != progress || old.color != color || old.accent != accent;
}
