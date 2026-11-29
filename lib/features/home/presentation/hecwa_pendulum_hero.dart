import 'dart:math' as math;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/localization/hecwa_l10n.dart';
import '../../../core/theme/hecwa_colors.dart';
import '../../../core/widgets/hecwa_common_widgets.dart';

/// Viral physics-driven swinging-logo hero reimagined in Hecwa's
/// Calm Clinical Emerald theme for both Flutter Web and Mobile App.
///
/// Features:
/// - Real 60fps damped pendulum + elastic cord stretch physics (`Ticker`).
/// - Grab-and-throw pointer/touch interaction with haptic feedback.
/// - Dynamic cord-sliced split headline: the swinging cord live-slices
///   between the family health challenge (deep emerald-ink, right) and
///   Hecwa's reassurance (pure crisp white, left).
/// - Floating dark-emerald stadium pill navigation bar anchored directly
///   above the pendulum pivot on both Desktop Web and Mobile.
class HecwaPendulumHero extends StatefulWidget {
  const HecwaPendulumHero({
    super.key,
    required this.l10n,
    required this.isOnline,
    required this.unsyncedCount,
    required this.activeFirstName,
    required this.activeRelation,
    required this.savingsPkr,
    required this.onNavigate,
    required this.onSwitchProfile,
    required this.onEmergency1122,
    required this.onScrollToCare,
  });

  final HecwaL10n l10n;
  final bool isOnline;
  final int unsyncedCount;
  final String activeFirstName;
  final String activeRelation;
  final int savingsPkr;
  final ValueChanged<String> onNavigate;
  final VoidCallback onSwitchProfile;
  final VoidCallback onEmergency1122;
  final VoidCallback onScrollToCare;

  @override
  State<HecwaPendulumHero> createState() => _HecwaPendulumHeroState();
}

class _HecwaPendulumHeroState extends State<HecwaPendulumHero>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  // Pendulum physics state (radians: 0 = straight down, + right, - left)
  double _angle = -0.46;
  double _angularVel = 0.55;
  double _stretch = 0.0;
  double _stretchVel = 0.0;
  double _elapsedSec = 0.0;
  bool _isDragging = false;
  int _headlineIndex = 0;

  // Live layout geometry cached during build for pointer hit/drag math
  Offset _pivot = Offset.zero;
  double _restLength = 180.0;

  static const Color _emeraldDeep = Color(0xFF137F6E);
  static const Color _emeraldBright = Color(0xFF168D7A);
  static const Color _pillDark = Color(0xFF0A1F1C);
  static const Color _inkOnEmerald = Color(0xFF062C26);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
  }

  void _onTick(Duration elapsed) {
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }
    final dt = ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.001, 0.033);
    _lastTick = elapsed;
    _elapsedSec += dt;

    if (!_isDragging) {
      // Gravity torque + subtle organic living breeze when nearly at rest
      const gravity = 15.5;
      final breezeTarget = math.sin(_elapsedSec * 1.35) * 0.045;
      final angularAccel =
          -gravity * math.sin(_angle - breezeTarget) - (_angularVel * 0.78);
      _angularVel += angularAccel * dt;
      _angle = (_angle + _angularVel * dt).clamp(-1.26, 1.26);

      // Soft wall bounce if thrown hard
      if (_angle.abs() >= 1.255) {
        _angularVel = -_angularVel * 0.52;
      }

      // Elastic cord spring snap-back
      final springAccel = -120.0 * _stretch - 14.0 * _stretchVel;
      _stretchVel += springAccel * dt;
      _stretch = (_stretch + _stretchVel * dt).clamp(-48.0, 96.0);
    }

    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  List<(String leftPromise, String rightProblem)> _headlinePairs() {
    switch (widget.l10n.language) {
      case HecwaLanguage.urdu:
        return const [
          ('ہیکوا ساتھ ہے', 'پرچی سمجھ نہیں آتی؟'),
          ('فوری تحفظ', 'ڈبل سالٹ کا خطرہ؟'),
          ('تصدیق شدہ بچت', 'مہنگی دوائیاں؟'),
        ];
      case HecwaLanguage.pashto:
        return const [
          ('هیکوا ستاسو سره ده', 'نسخه نه پوهېږئ؟'),
          ('سمدستي خوندیتوب', 'دوه ګونی سالټ؟'),
          ('تایید شوې سپما', 'ګران درمل؟'),
        ];
      case HecwaLanguage.hindi:
        return const [
          ('हेक्वा साथ है', 'पर्ची समझ नहीं आती?'),
          ('तुरंत सुरक्षा', 'डबल सॉल्ट का खतरा?'),
          ('पक्की बचत', 'महंगी दवाइयां?'),
        ];
      case HecwaLanguage.romanUrdu:
        return const [
          ('HECWA SAATH HAI.', 'PARCHI SAMJH NAHI AATI?'),
          ('FAURI SAFETY ALERT.', 'DOUBLE SALT KA KHATRA?'),
          ('VERIFIED PKR SAVINGS.', 'MEHNGI DAWAIYAN?'),
        ];
      case HecwaLanguage.english:
        return const [
          ('HECWA GOT YOU.', 'UNREADABLE PARCHI?'),
          ('CAUGHT IN SECONDS.', 'DUPLICATE SALTS?'),
          ('VERIFIED PKR SAVINGS.', 'EXPENSIVE BRANDS?'),
        ];
    }
  }

  void _handlePendantPanStart(DragStartDetails details) {
    HapticFeedback.selectionClick();
    setState(() {
      _isDragging = true;
      _angularVel = 0;
      _stretchVel = 0;
    });
  }

  void _handlePendantPanUpdate(DragUpdateDetails details) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final local = box.globalToLocal(details.globalPosition);
    final dx = local.dx - _pivot.dx;
    final dy = math.max(24.0, local.dy - _pivot.dy);

    final newAngle = math.atan2(dx, dy).clamp(-1.26, 1.26);
    final dist = math.sqrt(dx * dx + dy * dy);
    final newStretch = (dist - _restLength).clamp(
      -_restLength * 0.25,
      _restLength * 0.34,
    );

    setState(() {
      _angle = newAngle;
      _stretch = newStretch;
    });
  }

  void _handlePendantPanEnd(DragEndDetails details) {
    final vel = details.velocity.pixelsPerSecond;
    final effectiveL = math.max(80.0, _restLength + _stretch);
    // Project linear fling velocity onto tangent direction (cos(angle), -sin(angle))
    final tangential = vel.dx * math.cos(_angle) - vel.dy * math.sin(_angle);
    final newOmega = (tangential / effectiveL).clamp(-10.5, 10.5);

    final strongThrow = newOmega.abs() > 3.6;
    if (strongThrow) {
      HapticFeedback.lightImpact();
    }

    setState(() {
      _isDragging = false;
      _angularVel = newOmega;
      if (strongThrow) {
        _headlineIndex = (_headlineIndex + 1) % _headlinePairs().length;
      }
    });
  }

  void _kickPendulum({required bool pushRight}) {
    HapticFeedback.selectionClick();
    setState(() {
      _angularVel = (pushRight ? 4.8 : -4.8);
      _headlineIndex = (_headlineIndex + 1) % _headlinePairs().length;
    });
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final isDesktop = screen.width >= 860;
    final isCompactMobile = screen.width < 400;
    final topInset = MediaQuery.paddingOf(context).top;

    final heroHeight = isDesktop
        ? (screen.height * 0.84).clamp(520.0, 760.0)
        : (screen.height * 0.64).clamp(430.0, 560.0);

    final pairs = _headlinePairs();
    final currentPair = pairs[_headlineIndex % pairs.length];
    final isRtlScript = widget.l10n.language.isRtl;

    return SizedBox(
      width: double.infinity,
      height: heroHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;

          // Pivot sits directly under the floating dark top nav pill
          final pivotY = topInset + (isDesktop ? 70.0 : 108.0);
          _pivot = Offset(w * 0.5, pivotY);
          _restLength = (h - pivotY - (isDesktop ? 132.0 : 108.0)).clamp(
            110.0,
            290.0,
          );

          final effectiveL = (_restLength + _stretch).clamp(72.0, h - pivotY - 54);
          final bobCenter = Offset(
            _pivot.dx + effectiveL * math.sin(_angle),
            _pivot.dy + effectiveL * math.cos(_angle),
          );

          final pendantSize = isDesktop
              ? 80.0
              : (isCompactMobile ? 60.0 : 68.0);
          final hitSize = pendantSize + 44.0;

          final headlineFontSize = isDesktop
              ? (w * 0.082).clamp(64.0, 118.0)
              : (w * 0.125).clamp(38.0, 62.0);

          final headlineStyle = TextStyle(
            fontSize: headlineFontSize,
            fontWeight: FontWeight.w900,
            height: isRtlScript ? 1.18 : 0.94,
            letterSpacing: isRtlScript ? 0.0 : -2.4,
          );

          return ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 1. Base Signature Emerald Stage (Right of cord — slightly luminous mist)
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0.0, -0.15),
                      radius: 1.15,
                      colors: [_emeraldBright, _emeraldDeep, Color(0xFF0E685A)],
                    ),
                  ),
                ),

                // 2. Left-of-Cord Emerald Split Layer (subtle atmospheric shift along cord)
                ClipPath(
                  clipper: _CordSplitClipper(
                    pivot: _pivot,
                    angle: _angle,
                    isLeftSide: true,
                  ),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(-0.2, -0.1),
                        radius: 1.1,
                        colors: [
                          Color(0xFF148573),
                          _emeraldDeep,
                          Color(0xFF0B5A4E),
                        ],
                      ),
                    ),
                  ),
                ),

                // 3. Tap-to-kick backdrop layer (leaves vertical scroll completely free!)
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTapUp: (details) {
                    _kickPendulum(pushRight: details.localPosition.dx < w * 0.5);
                  },
                  child: const SizedBox.expand(),
                ),

                // 4. Dual-Layer Live Cord-Sliced Oversized Headline
                //    Wrapped at full hero bounds so _CordSplitClipper aligns
                //    pixel-for-pixel with the swinging tension cord.
                Positioned.fill(
                  child: IgnorePointer(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ClipPath(
                          clipper: _CordSplitClipper(
                            pivot: _pivot,
                            angle: _angle,
                            isLeftSide: false,
                          ),
                          child: _CenteredPosterStage(
                            isDesktop: isDesktop,
                            pivotY: pivotY,
                            text: currentPair.$2,
                            style: headlineStyle.copyWith(color: _inkOnEmerald),
                          ),
                        ),
                        ClipPath(
                          clipper: _CordSplitClipper(
                            pivot: _pivot,
                            angle: _angle,
                            isLeftSide: true,
                          ),
                          child: _CenteredPosterStage(
                            isDesktop: isDesktop,
                            pivotY: pivotY,
                            text: currentPair.$1,
                            style: headlineStyle.copyWith(color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // 5. Tension Cord + Anchor Eyelet Painter
                IgnorePointer(
                  child: CustomPaint(
                    painter: _PendulumCordPainter(
                      pivot: _pivot,
                      bobCenter: bobCenter,
                      pendantRadius: pendantSize * 0.5,
                      angle: _angle,
                    ),
                  ),
                ),

                // 6. Floating Top Header & Dark Stadium Pill Navigation Bar
                Positioned(
                  top: topInset + 10,
                  left: isDesktop ? 28 : 16,
                  right: isDesktop ? 28 : 16,
                  child: _HeroFloatingHeader(
                    isDesktop: isDesktop,
                    l10n: widget.l10n,
                    isOnline: widget.isOnline,
                    unsyncedCount: widget.unsyncedCount,
                    activeFirstName: widget.activeFirstName,
                    activeRelation: widget.activeRelation,
                    pillDark: _pillDark,
                    onNavigate: widget.onNavigate,
                    onSwitchProfile: widget.onSwitchProfile,
                    onEmergency1122: widget.onEmergency1122,
                  ),
                ),

                // 7. Interactive Grab-and-Throw Hecwa Logo Pendant
                Positioned(
                  left: bobCenter.dx - hitSize * 0.5,
                  top: bobCenter.dy - hitSize * 0.5,
                  width: hitSize,
                  height: hitSize,
                  child: MouseRegion(
                    cursor: _isDragging
                        ? SystemMouseCursors.grabbing
                        : SystemMouseCursors.grab,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _kickPendulum(pushRight: _angle <= 0),
                      onPanStart: _handlePendantPanStart,
                      onPanUpdate: _handlePendantPanUpdate,
                      onPanEnd: _handlePendantPanEnd,
                      child: Center(
                        child: AnimatedScale(
                          scale: _isDragging ? 1.08 : 1.0,
                          duration: const Duration(milliseconds: 140),
                          child: Transform.rotate(
                            angle: -_angle * 0.92,
                            child: _HecwaPendantBadge(
                              size: pendantSize,
                              isDragging: _isDragging,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // 8. Minimal Bottom Overlay Strip (Micro-Hint + Floating Dark CTA Pill)
                Positioned(
                  left: isDesktop ? 28 : 16,
                  right: isDesktop ? 28 : 16,
                  bottom: isDesktop ? 24 : 18,
                  child: Row(
                    children: [
                      if (isDesktop)
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.shieldCheck,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      widget.savingsPkr > 0
                                          ? 'Rs. ${widget.savingsPkr} PKR saved · ${widget.activeFirstName}\'s Care'
                                          : '${widget.activeFirstName}\'s Family Health AI',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.textStyles.labelMedium
                                          ?.copyWith(color: Colors.white),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      // Center Scroll & Drag Whisper
                      Expanded(
                        child: Center(
                          child: InkWell(
                            onTap: widget.onScrollToCare,
                            borderRadius: BorderRadius.circular(999),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      isDesktop
                                          ? 'GRAB & THROW LOGO · SCROLL FOR CARE'
                                          : 'SWING LOGO · SCROLL DOWN',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.1,
                                        color: Colors.white.withValues(
                                          alpha: 0.78,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    LucideIcons.chevronDown,
                                    size: 14,
                                    color: Colors.white.withValues(alpha: 0.8),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Bottom-Right Floating Dark Pill CTA (Matches reference!)
                      if (isDesktop)
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: _ScanFloatingPillCta(
                              pillDark: _pillDark,
                              label: widget.l10n.t('scan_parchi'),
                              onTap: () => widget.onNavigate('/scan'),
                            ),
                          ),
                        )
                      else
                        _ScanFloatingPillCta(
                          pillDark: _pillDark,
                          label: 'Scan',
                          onTap: () => widget.onNavigate('/scan'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CenteredPosterStage extends StatelessWidget {
  const _CenteredPosterStage({
    required this.isDesktop,
    required this.pivotY,
    required this.text,
    required this.style,
  });

  final bool isDesktop;
  final double pivotY;
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          isDesktop ? 56 : 22,
          pivotY * 0.48,
          isDesktop ? 56 : 22,
          isDesktop ? 44 : 30,
        ),
        child: SizedBox(
          width: double.infinity,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: Text(
                text,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: style,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroFloatingHeader extends StatelessWidget {
  const _HeroFloatingHeader({
    required this.isDesktop,
    required this.l10n,
    required this.isOnline,
    required this.unsyncedCount,
    required this.activeFirstName,
    required this.activeRelation,
    required this.pillDark,
    required this.onNavigate,
    required this.onSwitchProfile,
    required this.onEmergency1122,
  });

  final bool isDesktop;
  final HecwaL10n l10n;
  final bool isOnline;
  final int unsyncedCount;
  final String activeFirstName;
  final String activeRelation;
  final Color pillDark;
  final ValueChanged<String> onNavigate;
  final VoidCallback onSwitchProfile;
  final VoidCallback onEmergency1122;

  @override
  Widget build(BuildContext context) {
    final navItems = isDesktop
        ? [
            (l10n.t('nav_home'), '/home', true),
            (l10n.t('nav_scan'), '/scan', false),
            (l10n.t('nav_tracker'), '/tracker', false),
            (l10n.t('nav_assistant'), '/assistant', false),
            (l10n.t('nav_records'), '/records', false),
            (l10n.t('nav_profile'), '/profile', false),
          ]
        : [
            (l10n.t('nav_home'), '/home', true),
            (l10n.t('nav_scan'), '/scan', false),
            (l10n.t('nav_tracker'), '/tracker', false),
            (l10n.t('nav_assistant'), '/assistant', false),
          ];

    final navPill = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: pillDark,
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.24),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: navItems.map((item) {
            final isActive = item.$3;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: BouncyTap(
                scale: 0.94,
                onTap: isActive ? null : () => onNavigate(item.$2),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: isDesktop ? 15 : 12,
                    vertical: isDesktop ? 8 : 6,
                  ),
                  decoration: BoxDecoration(
                    color: isActive ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    item.$1,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: isDesktop ? 13 : 12,
                      fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                      color: isActive
                          ? pillDark
                          : Colors.white.withValues(alpha: 0.82),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );

    final brandCluster = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        HecwaBrandLogo(sizeOverride: isDesktop ? 34 : 28),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.t('app_name'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: isDesktop ? 17 : 15,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  height: 1.05,
                ),
              ),
              if (isDesktop)
                Text(
                  !isOnline
                      ? (unsyncedCount > 0
                            ? 'Offline · $unsyncedCount queued'
                            : 'Offline Gemma')
                      : 'Cloud · Gemini 3.8',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.78),
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    final rightCluster = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BouncyTap(
          scale: 0.94,
          onTap: onSwitchProfile,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: isDesktop ? 12 : 9,
              vertical: 6,
            ),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.25),
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 11,
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF137F6E),
                  child: Text(
                    activeFirstName.isNotEmpty
                        ? activeFirstName[0].toUpperCase()
                        : 'H',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: isDesktop ? 90 : 62),
                  child: Text(
                    activeRelation,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(
                  LucideIcons.chevronDown,
                  size: 14,
                  color: Colors.white,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        BouncyTap(
          scale: 0.93,
          onTap: onEmergency1122,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFFDC2626),
              borderRadius: BorderRadius.circular(999),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFDC2626).withValues(alpha: 0.35),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.phoneCall, size: 12, color: Colors.white),
                SizedBox(width: 4),
                Text(
                  'SOS',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );

    if (isDesktop) {
      return Row(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 210),
            child: brandCluster,
          ),
          const SizedBox(width: 12),
          Expanded(child: Center(child: navPill)),
          const SizedBox(width: 12),
          rightCluster,
        ],
      );
    }

    // Mobile two-tier floating header matching the iPhone showcase mockup
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: brandCluster),
            const SizedBox(width: 8),
            rightCluster,
          ],
        ),
        const SizedBox(height: 12),
        Center(child: navPill),
      ],
    );
  }
}

class _ScanFloatingPillCta extends StatelessWidget {
  const _ScanFloatingPillCta({
    required this.pillDark,
    required this.label,
    required this.onTap,
  });

  final Color pillDark;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return BouncyTap(
      scale: 0.95,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
        decoration: BoxDecoration(
          color: pillDark,
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.28),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              LucideIcons.scanLine,
              size: 15,
              color: Color(0xFF5EEAD4),
            ),
            const SizedBox(width: 7),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 5),
            const Icon(
              LucideIcons.arrowRight,
              size: 14,
              color: Colors.white,
            ),
          ],
        ),
      ),
    );
  }
}

class _HecwaPendantBadge extends StatelessWidget {
  const _HecwaPendantBadge({required this.size, required this.isDragging});

  final double size;
  final bool isDragging;

  @override
  Widget build(BuildContext context) {
    final radius = (size * 0.28).clamp(14.0, 24.0);
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.08),
      decoration: BoxDecoration(
        color: const Color(0xFF0A1F1C),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: Colors.white.withValues(alpha: isDragging ? 0.42 : 0.22),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDragging ? 0.42 : 0.34),
            blurRadius: isDragging ? 32 : 22,
            offset: Offset(0, isDragging ? 18 : 12),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(radius * 0.72),
            child: Image.asset(
              'assets/illustrations/brand_logo.png',
              width: size,
              height: size,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.high,
              gaplessPlayback: true,
              semanticLabel: 'Interactive swinging Hecwa logo',
            ),
          ),
          // Tiny metallic brass/teal lanyard eyelet at top-center
          Positioned(
            top: 2,
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFCCFBF1),
                border: Border.all(color: const Color(0xFF0A1F1C), width: 1.2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PendulumCordPainter extends CustomPainter {
  const _PendulumCordPainter({
    required this.pivot,
    required this.bobCenter,
    required this.pendantRadius,
    required this.angle,
  });

  final Offset pivot;
  final Offset bobCenter;
  final double pendantRadius;
  final double angle;

  @override
  void paint(Canvas canvas, Size size) {
    // Attach cord cleanly to the top edge of the pendant
    final attachPoint = Offset(
      bobCenter.dx - (pendantRadius - 4) * math.sin(angle),
      bobCenter.dy - (pendantRadius - 4) * math.cos(angle),
    );

    // Subtle soft cord shadow for 3D depth
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.18)
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      pivot.translate(3, 4),
      attachPoint.translate(5, 6),
      shadowPaint,
    );

    // Crisp dark braided tension cord
    final cordPaint = Paint()
      ..color = const Color(0xFF0A1F1C)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(pivot, attachPoint, cordPaint);

    // Subtle anchor grommet under the floating dark nav pill
    final anchorPaint = Paint()..color = const Color(0xFF0A1F1C);
    canvas.drawCircle(pivot, 3.8, anchorPaint);
  }

  @override
  bool shouldRepaint(covariant _PendulumCordPainter old) =>
      old.pivot != pivot || old.bobCenter != bobCenter || old.angle != angle;
}

/// Slices a layer cleanly along the live angled line of the swinging cord.
class _CordSplitClipper extends CustomClipper<Path> {
  const _CordSplitClipper({
    required this.pivot,
    required this.angle,
    required this.isLeftSide,
  });

  final Offset pivot;
  final double angle;
  final bool isLeftSide;

  @override
  Path getClip(Size size) {
    final safeAngle = angle.clamp(-1.32, 1.32);
    final slope = math.tan(safeAngle);
    final xTop = pivot.dx + (0.0 - pivot.dy) * slope;
    final xBottom = pivot.dx + (size.height - pivot.dy) * slope;

    final path = Path();
    if (isLeftSide) {
      path
        ..moveTo(0, 0)
        ..lineTo(xTop, 0)
        ..lineTo(xBottom, size.height)
        ..lineTo(0, size.height)
        ..close();
    } else {
      path
        ..moveTo(xTop, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width, size.height)
        ..lineTo(xBottom, size.height)
        ..close();
    }
    return path;
  }

  @override
  bool shouldReclip(covariant _CordSplitClipper old) =>
      old.angle != angle ||
      old.pivot != pivot ||
      old.isLeftSide != isLeftSide;
}
