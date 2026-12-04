import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/hecwa_colors.dart';

/// Returns `true` when continuous ambient 60fps animations should run.
/// Respects system Reduce Motion and avoids blocking `pumpAndSettle()` inside
/// automated widget tests (where binding is `AutomatedTestWidgetsFlutterBinding`).
bool shouldRunAmbientMotion(BuildContext context) {
  if (MediaQuery.disableAnimationsOf(context)) return false;
  return WidgetsBinding.instance is WidgetsFlutterBinding;
}

enum HecwaOrbMode { idle, listening, thinking, speaking }

/// Hecwa's signature living 3D-feel fluid emerald-teal AI Orb.
/// Paints rotating sculpted luminous ribbons, pearl specular glow, and
/// live voice-reactive sonar ripples tailored to Hecwa's light & dark theme.
class HecwaAiOrb extends StatefulWidget {
  const HecwaAiOrb({
    super.key,
    this.size = 152,
    this.mode = HecwaOrbMode.idle,
    this.levelListenable,
    this.readLevel,
    this.onTap,
  });

  final double size;
  final HecwaOrbMode mode;
  final Listenable? levelListenable;
  final double Function()? readLevel;
  final VoidCallback? onTap;

  @override
  State<HecwaAiOrb> createState() => _HecwaAiOrbState();
}

class _HecwaAiOrbState extends State<HecwaAiOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );
  bool _running = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant HecwaAiOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode) {
      _controller.duration = switch (widget.mode) {
        HecwaOrbMode.thinking => const Duration(milliseconds: 2400),
        HecwaOrbMode.listening => const Duration(milliseconds: 3600),
        HecwaOrbMode.speaking => const Duration(milliseconds: 3000),
        HecwaOrbMode.idle => const Duration(seconds: 6),
      };
      _syncTicker(restart: true);
    }
  }

  void _syncTicker({bool restart = false}) {
    final allow = shouldRunAmbientMotion(context);
    if (allow && (!_running || restart)) {
      _running = true;
      _controller.repeat();
    } else if (!allow && _running) {
      _running = false;
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = context.colors.primary;
    final isDark = context.isDark;
    final listenable = widget.levelListenable != null
        ? Listenable.merge([_controller, widget.levelListenable!])
        : _controller;

    final orb = RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: listenable,
          builder: (context, _) {
            final raw = widget.readLevel?.call() ?? 0.0;
            final level = raw.isFinite ? raw.clamp(0.0, 1.0) : 0.0;
            return CustomPaint(
              painter: _HecwaOrbPainter(
                phase: _controller.value * math.pi * 2,
                mode: widget.mode,
                soundLevel: level,
                primary: primary,
                isDark: isDark,
              ),
            );
          },
        ),
      ),
    );

    if (widget.onTap == null) return orb;
    return GestureDetector(
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: orb,
    );
  }
}

class _HecwaOrbPainter extends CustomPainter {
  const _HecwaOrbPainter({
    required this.phase,
    required this.mode,
    required this.soundLevel,
    required this.primary,
    required this.isDark,
  });

  final double phase;
  final HecwaOrbMode mode;
  final double soundLevel;
  final Color primary;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = math.min(size.width, size.height) * 0.36;
    final breath = switch (mode) {
      HecwaOrbMode.idle => math.sin(phase) * 0.03,
      HecwaOrbMode.thinking => math.sin(phase * 2) * 0.05,
      HecwaOrbMode.listening =>
        0.03 + soundLevel * 0.14 + math.sin(phase * 2) * 0.03,
      HecwaOrbMode.speaking =>
        0.04 + math.sin(phase * 3).abs() * 0.09 + soundLevel * 0.08,
    };
    final r = baseRadius * (1 + breath);

    final emerald = primary;
    final mint = Color.lerp(primary, const Color(0xFF5EEAD4), 0.55)!;
    final aqua = const Color(0xFF99F6E4);
    final deepTeal = Color.lerp(primary, const Color(0xFF042F2E), 0.62)!;

    // 1. Soft multi-layer ambient aurora halo
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          mint.withValues(alpha: isDark ? 0.36 : 0.32),
          emerald.withValues(alpha: isDark ? 0.16 : 0.14),
          Colors.transparent,
        ],
        stops: const [0.35, 0.72, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: r * 1.48));
    canvas.drawCircle(center, r * 1.48, haloPaint);

    // 2. Reactive sonar pulse rings when active (listening / speaking / thinking)
    if (mode != HecwaOrbMode.idle) {
      for (var i = 0; i < 2; i++) {
        final t = ((phase / (math.pi * 2)) + i * 0.5) % 1.0;
        final ringRadius = r * (1.02 + t * (0.40 + soundLevel * 0.18));
        final ringPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8 * (1 - t)
          ..color = mint.withValues(alpha: (1 - t) * (isDark ? 0.55 : 0.48));
        canvas.drawCircle(center, ringRadius, ringPaint);
      }
    }

    // 3. Base glossy 3D orb sphere clipped cleanly
    canvas.save();
    final sphereClip = Path()
      ..addOval(Rect.fromCircle(center: center, radius: r));
    canvas.clipPath(sphereClip);

    final sphereBg = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.32, -0.35),
        radius: 1.15,
        colors: [
          Color.lerp(aqua, Colors.white, isDark ? 0.25 : 0.55)!,
          mint,
          emerald,
          deepTeal,
        ],
        stops: const [0.0, 0.34, 0.72, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: r));
    canvas.drawCircle(center, r, sphereBg);

    // 4. Sculpted rotating fluid silk ribbons inside the sphere (reference orb feel)
    const ribbonCount = 7;
    for (var i = 0; i < ribbonCount; i++) {
      final frac = (i + 0.5) / ribbonCount;
      final yBase = center.dy - r + frac * r * 2.0;
      final wavePath = Path();
      final amp = r * (0.12 + soundLevel * 0.10);
      final freq = 1.6 + (i % 3) * 0.25;
      final ribbonPhase = phase + i * 0.65;

      for (var step = 0; step <= 28; step++) {
        final xFrac = step / 28;
        final x = center.dx - r * 1.15 + xFrac * r * 2.3;
        final y = yBase + math.sin(xFrac * math.pi * freq + ribbonPhase) * amp;
        if (step == 0) {
          wavePath.moveTo(x, y);
        } else {
          wavePath.lineTo(x, y);
        }
      }

      final ribbonColor = i.isEven
          ? Color.lerp(aqua, Colors.white, 0.45)!
          : Color.lerp(deepTeal, emerald, 0.55)!;

      final ribbonPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = r * (i.isEven ? 0.11 : 0.085)
        ..color = ribbonColor.withValues(alpha: i.isEven ? 0.42 : 0.34);
      canvas.drawPath(wavePath, ribbonPaint);
    }

    // 5. Luminous inner core pulse
    final coreOffset = Offset(
      center.dx + math.cos(phase) * r * 0.14,
      center.dy + math.sin(phase) * r * 0.14,
    );
    final corePaint = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.white.withValues(alpha: isDark ? 0.55 : 0.68),
          aqua.withValues(alpha: 0.24),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: coreOffset, radius: r * 0.72));
    canvas.drawCircle(coreOffset, r * 0.72, corePaint);

    // 6. Specular pearl top-left gloss crescent + soft bottom rim light
    final highlightRect = Rect.fromCenter(
      center: Offset(center.dx - r * 0.26, center.dy - r * 0.30),
      width: r * 0.72,
      height: r * 0.44,
    );
    canvas.save();
    canvas.translate(highlightRect.center.dx, highlightRect.center.dy);
    canvas.rotate(-0.48);
    canvas.translate(-highlightRect.center.dx, -highlightRect.center.dy);
    canvas.drawOval(
      highlightRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.65),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(highlightRect),
    );
    canvas.restore();

    canvas.restore();

    // 7. Crisp thin iridescent edge rim
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: isDark ? 0.45 : 0.8),
          mint.withValues(alpha: 0.35),
          deepTeal.withValues(alpha: 0.35),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: r));
    canvas.drawCircle(center, r, rimPaint);

    // 8. Bespoke Hecwa AI Emblem glowing cleanly at the heart of the orb
    canvas.save();
    final markBox = r * 1.04;
    canvas.translate(center.dx - markBox / 2, center.dy - markBox / 2);
    _HecwaAiMarkPainter(
      color: Colors.white,
      accentColor: aqua,
      phase: phase,
      showOrbitArcs: false,
    ).paint(canvas, Size(markBox, markBox));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HecwaOrbPainter old) =>
      old.phase != phase ||
      old.mode != mode ||
      old.soundLevel != soundLevel ||
      old.primary != primary ||
      old.isDark != isDark;
}

/// Bespoke, original Hecwa AI Assistant geometric emblem.
/// Combines Hecwa's medical cross + H-bridge silhouette, a luminous 4-point
/// neural prism core, and asymmetrical vital orbital pulse arcs.
class HecwaAiMark extends StatelessWidget {
  const HecwaAiMark({
    super.key,
    this.size = 28,
    this.color = Colors.white,
    this.accentColor,
    this.phase = 0.0,
    this.showOrbitArcs = true,
  });

  final double size;
  final Color color;
  final Color? accentColor;
  final double phase;
  final bool showOrbitArcs;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _HecwaAiMarkPainter(
          color: color,
          accentColor: accentColor ?? const Color(0xFF99F6E4),
          phase: phase,
          showOrbitArcs: showOrbitArcs,
        ),
      ),
    );
  }
}

class _HecwaAiMarkPainter extends CustomPainter {
  const _HecwaAiMarkPainter({
    required this.color,
    required this.accentColor,
    this.phase = 0.0,
    this.showOrbitArcs = true,
  });

  final Color color;
  final Color accentColor;
  final double phase;
  final bool showOrbitArcs;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final cx = size.width / 2;
    final cy = size.height / 2;

    final solidPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    // 1. Optional asymmetrical vital orbital arcs around the H-Cross AI emblem
    if (showOrbitArcs) {
      final orbitR = s * 0.45;
      final arcPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (s * 0.06).clamp(1.2, 2.4)
        ..strokeCap = StrokeCap.round
        ..color = accentColor.withValues(alpha: 0.78);

      final rect = Rect.fromCircle(center: Offset(cx, cy), radius: orbitR);
      canvas.drawArc(rect, -0.78 + phase, 1.05, false, arcPaint);
      canvas.drawArc(rect, math.pi - 0.78 + phase, 1.05, false, arcPaint);

      // Tiny orbiting pulse node on the leading tip of the top arc
      final tipAngle = -0.78 + phase + 1.05;
      canvas.drawCircle(
        Offset(
          cx + math.cos(tipAngle) * orbitR,
          cy + math.sin(tipAngle) * orbitR,
        ),
        (s * 0.048).clamp(1.2, 2.6),
        Paint()..color = color,
      );
    }

    // 2. Left sculpted medical cross pillar (vertical + left horizontal arm)
    final barW = s * 0.175;
    final barH = s * 0.56;
    final radius = Radius.circular(barW * 0.46);
    final leftX = cx - s * 0.21;
    final rightX = cx + s * 0.16;

    // Left vertical pillar
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(leftX, cy), width: barW, height: barH),
        radius,
      ),
      solidPaint,
    );
    // Left medical-cross outer horizontal wing
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(leftX - s * 0.075, cy),
          width: s * 0.30,
          height: barW * 0.92,
        ),
        radius,
      ),
      solidPaint,
    );

    // 3. Right neural H pillar
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(rightX, cy), width: barW, height: barH),
        radius,
      ),
      solidPaint,
    );

    // 4. Luminous 4-point AI neural prism nested cleanly in the H-bridge center
    final starCx = (leftX + rightX) / 2 + s * 0.005;
    final pulse = 1.0 + math.sin(phase * 2) * 0.08;
    final starR = s * 0.155 * pulse;
    final inner = starR * 0.28;
    final starPath = Path()
      ..moveTo(starCx, cy - starR)
      ..quadraticBezierTo(
        starCx + inner * 0.35,
        cy - inner * 0.35,
        starCx + starR,
        cy,
      )
      ..quadraticBezierTo(
        starCx + inner * 0.35,
        cy + inner * 0.35,
        starCx,
        cy + starR,
      )
      ..quadraticBezierTo(
        starCx - inner * 0.35,
        cy + inner * 0.35,
        starCx - starR,
        cy,
      )
      ..quadraticBezierTo(
        starCx - inner * 0.35,
        cy - inner * 0.35,
        starCx,
        cy - starR,
      )
      ..close();

    canvas.drawPath(
      starPath,
      Paint()
        ..shader = RadialGradient(colors: [Colors.white, accentColor])
            .createShader(
              Rect.fromCircle(center: Offset(starCx, cy), radius: starR),
            ),
    );
  }

  @override
  bool shouldRepaint(covariant _HecwaAiMarkPainter old) =>
      old.color != color ||
      old.accentColor != accentColor ||
      old.phase != phase ||
      old.showOrbitArcs != showOrbitArcs;
}

/// Custom Hecwa AI Assistant avatar badge — glossy emerald sphere with Hecwa's
/// original H-Cross + Neural AI emblem and optional live orbital animation.
class HecwaAiAvatarIcon extends StatefulWidget {
  const HecwaAiAvatarIcon({super.key, this.size = 34, this.animate = false});

  final double size;
  final bool animate;

  @override
  State<HecwaAiAvatarIcon> createState() => _HecwaAiAvatarIconState();
}

class _HecwaAiAvatarIconState extends State<HecwaAiAvatarIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );
  bool _running = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant HecwaAiAvatarIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) _sync();
  }

  void _sync() {
    final allow = widget.animate && shouldRunAmbientMotion(context);
    if (allow && !_running) {
      _running = true;
      _ctrl.repeat();
    } else if (!allow && _running) {
      _running = false;
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = context.colors.primary;
    final mint = Color.lerp(primary, const Color(0xFF5EEAD4), 0.52)!;
    final deep = Color.lerp(primary, const Color(0xFF064E3B), 0.55)!;

    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [mint, primary, deep],
        ),
        boxShadow: [
          BoxShadow(
            color: primary.withValues(alpha: 0.34),
            blurRadius: widget.size * 0.35,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, _) => Center(
          child: HecwaAiMark(
            size: widget.size * 0.78,
            color: Colors.white,
            accentColor: const Color(0xFF99F6E4),
            phase: _ctrl.value * math.pi * 2,
          ),
        ),
      ),
    );
  }
}

/// Siri / Hey Google-style animated luminous emerald-teal screen edge glow
/// rendered smoothly over the current screen when Hecwa Quick AI is invoked.
class HecwaAiWakeEdgeGlow extends StatefulWidget {
  const HecwaAiWakeEdgeGlow({super.key, required this.mode, this.level = 0.0});

  final HecwaOrbMode mode;
  final double level;

  @override
  State<HecwaAiWakeEdgeGlow> createState() => _HecwaAiWakeEdgeGlowState();
}

class _HecwaAiWakeEdgeGlowState extends State<HecwaAiWakeEdgeGlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );
  bool _running = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final allow = shouldRunAmbientMotion(context);
    if (allow && !_running) {
      _running = true;
      _ctrl.repeat();
    } else if (!allow && _running) {
      _running = false;
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = context.colors.primary;
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) => CustomPaint(
            size: Size.infinite,
            painter: _WakeEdgeGlowPainter(
              phase: _ctrl.value * math.pi * 2,
              primary: primary,
              mode: widget.mode,
              level: widget.level,
            ),
          ),
        ),
      ),
    );
  }
}

class _WakeEdgeGlowPainter extends CustomPainter {
  const _WakeEdgeGlowPainter({
    required this.phase,
    required this.primary,
    required this.mode,
    required this.level,
  });

  final double phase;
  final Color primary;
  final HecwaOrbMode mode;
  final double level;

  @override
  void paint(Canvas canvas, Size size) {
    final mint = Color.lerp(primary, const Color(0xFF5EEAD4), 0.55)!;
    final cyan = const Color(0xFF38BDF8);
    final energy = switch (mode) {
      HecwaOrbMode.listening => 1.0 + level * 0.45,
      HecwaOrbMode.thinking => 0.92,
      HecwaOrbMode.speaking => 0.95,
      HecwaOrbMode.idle => 0.72,
    };

    // 1. Flowing Siri-like perimeter luminous stroke around screen edges
    final rect = Rect.fromLTWH(2, 2, size.width - 4, size.height - 4);
    final sweep = SweepGradient(
      center: Alignment.center,
      transform: GradientRotation(phase),
      colors: [
        primary.withValues(alpha: 0.65 * energy.clamp(0.5, 1.0)),
        mint.withValues(alpha: 0.78 * energy.clamp(0.5, 1.0)),
        cyan.withValues(alpha: 0.55 * energy.clamp(0.5, 1.0)),
        primary.withValues(alpha: 0.65 * energy.clamp(0.5, 1.0)),
      ],
    );
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0 + level * 3.0
      ..shader = sweep.createShader(rect)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(24)),
      borderPaint,
    );

    // 2. Soft rising bottom wave aura (Hey Google / Siri bottom shimmer)
    final bottomGlowHeight = (size.height * 0.24).clamp(110.0, 210.0);
    final bottomRect = Rect.fromLTWH(
      0,
      size.height - bottomGlowHeight,
      size.width,
      bottomGlowHeight,
    );
    final waveOffset = math.sin(phase) * size.width * 0.14;
    final bottomPaint = Paint()
      ..shader = RadialGradient(
        center: Alignment(waveOffset / math.max(1.0, size.width), 1.0),
        radius: 1.15,
        colors: [
          mint.withValues(alpha: 0.34),
          primary.withValues(alpha: 0.20),
          Colors.transparent,
        ],
      ).createShader(bottomRect);
    canvas.drawRect(bottomRect, bottomPaint);
  }

  @override
  bool shouldRepaint(covariant _WakeEdgeGlowPainter old) =>
      old.phase != phase ||
      old.primary != primary ||
      old.mode != mode ||
      old.level != level;
}

/// Soft dreamy emerald-mint aurora mesh backdrop (inspired by modern AI voice/chat
/// interfaces, calibrated cleanly for Hecwa's Light & Dark themes).
class HecwaAuroraBackdrop extends StatelessWidget {
  const HecwaAuroraBackdrop({
    super.key,
    required this.child,
    this.intensity = 1.0,
  });

  final Widget child;
  final double intensity;

  @override
  Widget build(BuildContext context) {
    final primary = context.colors.primary;
    final tokens = context.hecwaColors;
    final isDark = context.isDark;
    final mint = Color.lerp(primary, const Color(0xFF5EEAD4), 0.55)!;

    return Stack(
      children: [
        Positioned.fill(child: ColoredBox(color: tokens.canvas)),
        Positioned(
          top: -110,
          left: -70,
          child: IgnorePointer(
            child: Container(
              width: 340,
              height: 340,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    primary.withValues(
                      alpha: (isDark ? 0.22 : 0.16) * intensity,
                    ),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: 90,
          right: -95,
          child: IgnorePointer(
            child: Container(
              width: 320,
              height: 320,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    mint.withValues(alpha: (isDark ? 0.18 : 0.19) * intensity),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          bottom: -120,
          left: 30,
          child: IgnorePointer(
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    primary.withValues(
                      alpha: (isDark ? 0.14 : 0.11) * intensity,
                    ),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Iconic 4-point luminous Hecwa Emerald-Teal Sparkle emblem (inspired by modern
/// minimal AI interfaces, colored exclusively in Hecwa's emerald-mint-cyan palette).
class HecwaSparkleMark extends StatefulWidget {
  const HecwaSparkleMark({
    super.key,
    this.size = 38,
    this.animate = true,
    this.spinning = false,
  });

  final double size;
  final bool animate;
  final bool spinning;

  @override
  State<HecwaSparkleMark> createState() => _HecwaSparkleMarkState();
}

class _HecwaSparkleMarkState extends State<HecwaSparkleMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3800),
  );
  bool _running = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant HecwaSparkleMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spinning != widget.spinning) {
      _ctrl.duration = Duration(milliseconds: widget.spinning ? 1600 : 3800);
      _sync(restart: true);
    } else if (oldWidget.animate != widget.animate) {
      _sync();
    }
  }

  void _sync({bool restart = false}) {
    final allow = widget.animate && shouldRunAmbientMotion(context);
    if (allow && (!_running || restart)) {
      _running = true;
      _ctrl.repeat();
    } else if (!allow && _running) {
      _running = false;
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = context.colors.primary;
    final isDark = context.isDark;
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final t = _ctrl.value;
            final angle = widget.spinning ? t * math.pi * 2 : 0.0;
            final pulse = 1.0 + math.sin(t * math.pi * 2) * 0.045;
            return Transform.rotate(
              angle: angle,
              child: Transform.scale(
                scale: pulse,
                child: CustomPaint(
                  painter: _HecwaSparklePainter(
                    phase: t * math.pi * 2,
                    primary: primary,
                    isDark: isDark,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _HecwaSparklePainter extends CustomPainter {
  const _HecwaSparklePainter({
    required this.phase,
    required this.primary,
    required this.isDark,
  });

  final double phase;
  final Color primary;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(size.width, size.height) * 0.46;

    // Subtle soft bloom behind sparkle
    canvas.drawCircle(
      Offset(cx, cy),
      r * 1.12,
      Paint()
        ..shader =
            RadialGradient(
              colors: [
                const Color(0xFF34D399).withValues(alpha: isDark ? 0.24 : 0.16),
                Colors.transparent,
              ],
            ).createShader(
              Rect.fromCircle(center: Offset(cx, cy), radius: r * 1.12),
            ),
    );

    final path = Path()
      ..moveTo(cx, cy - r)
      ..cubicTo(
        cx + r * 0.08,
        cy - r * 0.22,
        cx + r * 0.22,
        cy - r * 0.08,
        cx + r,
        cy,
      )
      ..cubicTo(
        cx + r * 0.22,
        cy + r * 0.08,
        cx + r * 0.08,
        cy + r * 0.22,
        cx,
        cy + r,
      )
      ..cubicTo(
        cx - r * 0.08,
        cy + r * 0.22,
        cx - r * 0.22,
        cy + r * 0.08,
        cx - r,
        cy,
      )
      ..cubicTo(
        cx - r * 0.22,
        cy - r * 0.08,
        cx - r * 0.08,
        cy - r * 0.22,
        cx,
        cy - r,
      )
      ..close();

    final shift = math.sin(phase) * 0.25;
    final shader = SweepGradient(
      startAngle: -math.pi / 2 + shift,
      colors: [
        const Color(0xFF6EE7B7), // luminous mint
        const Color(0xFF38BDF8), // clinical cyan
        primary, // Hecwa emerald
        const Color(0xFF14B8A6), // vivid teal
        const Color(0xFF6EE7B7),
      ],
      stops: const [0.0, 0.26, 0.52, 0.78, 1.0],
    ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: r));

    canvas.drawPath(path, Paint()..shader = shader);

    // Crisp luminous inner starlight core
    canvas.drawCircle(
      Offset(cx, cy),
      r * 0.20,
      Paint()
        ..shader =
            RadialGradient(
              colors: [
                Colors.white.withValues(alpha: isDark ? 0.55 : 0.40),
                Colors.transparent,
              ],
            ).createShader(
              Rect.fromCircle(center: Offset(cx, cy), radius: r * 0.20),
            ),
    );
  }

  @override
  bool shouldRepaint(covariant _HecwaSparklePainter old) =>
      old.phase != phase || old.primary != primary || old.isDark != isDark;
}

/// Clean Gemini-inspired bottom horizon glow canvas that adapts gracefully to
/// both Light Mode (clean alabaster + soft mint bottom bloom) and Dark Mode
/// (pure obsidian + deep luminous emerald-teal horizon rising from the bottom).
class HecwaHorizonGlow extends StatefulWidget {
  const HecwaHorizonGlow({
    super.key,
    required this.child,
    this.intensity = 1.0,
    this.levelListenable,
    this.readLevel,
  });

  final Widget child;
  final double intensity;
  final Listenable? levelListenable;
  final double Function()? readLevel;

  @override
  State<HecwaHorizonGlow> createState() => _HecwaHorizonGlowState();
}

class _HecwaHorizonGlowState extends State<HecwaHorizonGlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );
  bool _running = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final allow = shouldRunAmbientMotion(context);
    if (allow && !_running) {
      _running = true;
      _ctrl.repeat(reverse: true);
    } else if (!allow && _running) {
      _running = false;
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final primary = context.colors.primary;
    final bg = isDark ? const Color(0xFF070A09) : const Color(0xFFF8FAF9);
    final listenable = widget.levelListenable != null
        ? Listenable.merge([_ctrl, widget.levelListenable!])
        : _ctrl;

    return ColoredBox(
      color: bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: listenable,
                builder: (context, _) {
                  final raw = widget.readLevel?.call() ?? 0.0;
                  final voice = raw.isFinite ? raw.clamp(0.0, 1.0) : 0.0;
                  final pulse =
                      (_ctrl.value * 0.14 + voice * 0.28) * widget.intensity;
                  final glowAlpha = isDark
                      ? (0.34 + pulse).clamp(0.0, 0.72)
                      : (0.24 + pulse * 0.7).clamp(0.0, 0.52);
                  final secondaryAlpha = isDark
                      ? (0.18 + pulse * 0.5).clamp(0.0, 0.45)
                      : (0.14 + pulse * 0.4).clamp(0.0, 0.36);

                  return DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(
                          math.sin(_ctrl.value * math.pi) * 0.12,
                          1.08,
                        ),
                        radius: 1.05 + voice * 0.18,
                        colors: isDark
                            ? [
                                const Color(0xFF10B981)
                                    .withValues(alpha: glowAlpha),
                                const Color(0xFF0D9488)
                                    .withValues(alpha: secondaryAlpha),
                                const Color(0xFF064E3B).withValues(alpha: 0.14),
                                Colors.transparent,
                              ]
                            : [
                                primary.withValues(alpha: glowAlpha * 0.75),
                                const Color(0xFF5EEAD4)
                                    .withValues(alpha: secondaryAlpha),
                                const Color(0xFFCCFBF1).withValues(alpha: 0.25),
                                Colors.transparent,
                              ],
                        stops: const [0.0, 0.34, 0.66, 1.0],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

/// Signature Gemini-Live-style center glowing horizon pill orb in Hecwa's
/// emerald-mint-cyan theme. Pulses smoothly with live audio levels and acts as
/// the primary tap target to start, cancel, or end a live conversation.
class HecwaLivePillOrb extends StatefulWidget {
  const HecwaLivePillOrb({
    super.key,
    required this.active,
    required this.connecting,
    required this.onTap,
    required this.semanticsLabel,
    this.levelListenable,
    this.readLevel,
    this.width = 96,
    this.height = 54,
  });

  final bool active;
  final bool connecting;
  final VoidCallback onTap;
  final String semanticsLabel;
  final Listenable? levelListenable;
  final double Function()? readLevel;
  final double width;
  final double height;

  @override
  State<HecwaLivePillOrb> createState() => _HecwaLivePillOrbState();
}

class _HecwaLivePillOrbState extends State<HecwaLivePillOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );
  bool _running = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant HecwaLivePillOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connecting != widget.connecting ||
        oldWidget.active != widget.active) {
      _ctrl.duration = Duration(
        milliseconds: widget.connecting ? 1200 : (widget.active ? 2000 : 3200),
      );
      _sync(restart: true);
    }
  }

  void _sync({bool restart = false}) {
    final allow = shouldRunAmbientMotion(context);
    if (allow && (!_running || restart)) {
      _running = true;
      _ctrl.repeat(reverse: true);
    } else if (!allow && _running) {
      _running = false;
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = context.colors.primary;
    final listenable = widget.levelListenable != null
        ? Listenable.merge([_ctrl, widget.levelListenable!])
        : _ctrl;

    return Semantics(
      button: true,
      label: widget.semanticsLabel,
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedBuilder(
          animation: listenable,
          builder: (context, _) {
            final raw = widget.readLevel?.call() ?? 0.0;
            final level = raw.isFinite ? raw.clamp(0.0, 1.0) : 0.0;
            final t = _ctrl.value;
            final glowSpread = widget.active
                ? (10 + level * 16 + t * 5)
                : (6 + t * 4);
            final horizonShift = widget.active ? (0.45 - level * 0.25) : 0.62;

            return Container(
              width: widget.width,
              height: widget.height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.height / 2),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF10B981).withValues(
                      alpha: widget.active ? (0.45 + level * 0.30) : 0.28,
                    ),
                    blurRadius: glowSpread + 8,
                    offset: const Offset(0, 4),
                  ),
                ],
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.0, horizonShift.clamp(0.2, 0.72), 0.86, 1.0],
                  colors: [
                    const Color(0xFF060A09),
                    Color.lerp(
                      const Color(0xFF06251F),
                      primary,
                      widget.active ? (0.28 + level * 0.30) : 0.16,
                    )!,
                    Color.lerp(
                      primary,
                      const Color(0xFF34D399),
                      0.45 + t * 0.25,
                    )!,
                    Color.lerp(
                      const Color(0xFF6EE7B7),
                      const Color(0xFFBAE6FD),
                      0.35 + t * 0.30,
                    )!,
                  ],
                ),
                border: Border.all(
                  color: const Color(0xFF6EE7B7)
                      .withValues(alpha: widget.active ? 0.55 : 0.28),
                  width: 1.0,
                ),
              ),
              child: widget.connecting
                  ? const Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                    )
                  : null,
            );
          },
        ),
      ),
    );
  }
}

/// Circular pixel orb with a clipped, layered light field and 137 voice-reactive
/// pixels. Its silhouette stays still while the color and pixels move inside it.
class HecwaPixelOrb extends StatefulWidget {
  const HecwaPixelOrb({
    super.key,
    this.size = 152,
    this.mode = HecwaOrbMode.idle,
    this.levelListenable,
    this.readLevel,
  });

  final double size;
  final HecwaOrbMode mode;
  final Listenable? levelListenable;
  final double Function()? readLevel;

  @override
  State<HecwaPixelOrb> createState() => _HecwaPixelOrbState();
}

class _HecwaPixelOrbState extends State<HecwaPixelOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );
  bool _running = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant HecwaPixelOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode) {
      _controller.duration = switch (widget.mode) {
        HecwaOrbMode.speaking => const Duration(milliseconds: 3600),
        HecwaOrbMode.thinking => const Duration(milliseconds: 3200),
        HecwaOrbMode.listening => const Duration(milliseconds: 4800),
        HecwaOrbMode.idle => const Duration(seconds: 7),
      };
      _syncTicker(restart: true);
    }
  }

  void _syncTicker({bool restart = false}) {
    final allow =
        widget.mode != HecwaOrbMode.idle && shouldRunAmbientMotion(context);
    if (allow && (!_running || restart)) {
      _running = true;
      _controller.repeat();
    } else if (!allow && _running) {
      _running = false;
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final listenable = widget.levelListenable != null
        ? Listenable.merge([_controller, widget.levelListenable!])
        : _controller;

    final child = RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: listenable,
          builder: (context, _) {
            final rawLevel = widget.readLevel?.call() ?? 0.0;
            final level = rawLevel.isFinite ? rawLevel.clamp(0.0, 1.0) : 0.0;
            return CustomPaint(
              painter: _HecwaPixelOrbPainter(
                progress: _controller.value,
                mode: widget.mode,
                level: level,
                isDark: isDark,
              ),
            );
          },
        ),
      ),
    );

    return Semantics(label: 'Hecwa voice activity', child: child);
  }
}

class _Pixel2dNode {
  const _Pixel2dNode({
    required this.ix,
    required this.iy,
    required this.nx,
    required this.ny,
    required this.dist,
    required this.colPhase,
  });

  final int ix;
  final int iy;
  final double nx;
  final double ny;
  final double dist;
  final double colPhase;
}

/// Precomputed 2D circular pixel grid: ix, iy in -6..6 with ix^2 + iy^2 <= 41.5
/// produces exactly 137 small crisp 2D pixels (cleanly inside 100..150).
final List<_Pixel2dNode> _hecwa2dPixelNodes = List.unmodifiable(() {
  const maxIdx = 6;
  const radiusSq = 41.5;
  final nodes = <_Pixel2dNode>[];
  for (var iy = -maxIdx; iy <= maxIdx; iy++) {
    for (var ix = -maxIdx; ix <= maxIdx; ix++) {
      if (ix * ix + iy * iy <= radiusSq) {
        final nx = ix / maxIdx;
        final ny = iy / maxIdx;
        final dist = math.sqrt(nx * nx + ny * ny).clamp(0.0, 1.0);
        final colPhase = (ix + maxIdx) * 0.52;
        nodes.add(
          _Pixel2dNode(
            ix: ix,
            iy: iy,
            nx: nx,
            ny: ny,
            dist: dist,
            colPhase: colPhase,
          ),
        );
      }
    }
  }
  return nodes;
}());

class _HecwaPixelOrbPainter extends CustomPainter {
  _HecwaPixelOrbPainter({
    required this.progress,
    required this.mode,
    required this.level,
    required this.isDark,
  });

  final double progress;
  final HecwaOrbMode mode;
  final double level;
  final bool isDark;

  static const _lightStops = <Color>[
    Color(0xFF047857), // deep emerald
    Color(0xFF0D9488), // teal
    Color(0xFF0EA5E9), // sky cyan
    Color(0xFF6366F1), // indigo accent
    Color(0xFF10B981), // vivid Hecwa emerald
  ];

  static const _darkStops = <Color>[
    Color(0xFF10B981), // bright emerald
    Color(0xFF34D399), // mint
    Color(0xFF38BDF8), // bright cyan
    Color(0xFF818CF8), // soft indigo
    Color(0xFF2DD4BF), // aqua teal
  ];

  static Color _sampleCyclicGradient(List<Color> stops, double t) {
    final n = stops.length;
    var wrapped = t % 1.0;
    if (wrapped < 0) wrapped += 1.0;
    final scaled = wrapped * n;
    final idx = scaled.floor() % n;
    final next = (idx + 1) % n;
    final localT = scaled - scaled.floor();
    return Color.lerp(stops[idx], stops[next], localT)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final minSide = math.min(size.width, size.height);
    // Keep clean margin inside the square so vertical up/down talk motion never clips.
    final circleRadius = minSide * 0.38;
    final pixelStep = circleRadius / 6.0;
    final basePixelSide = (pixelStep * 0.68).clamp(3.0, 10.0);
    final tau = progress * math.pi * 2.0;
    final stops = isDark ? _darkStops : _lightStops;

    final disc = Rect.fromCircle(center: center, radius: circleRadius);
    final backdrop = Paint()
      ..shader = RadialGradient(
        center: Alignment(
          math.sin(tau * 0.7) * 0.34,
          math.cos(tau * 0.8) * 0.28,
        ),
        radius: 1.05,
        colors: isDark
            ? const [Color(0xFF115E59), Color(0xFF092C31)]
            : const [Color(0xFFCCFBF1), Color(0xFF0F766E)],
      ).createShader(disc);
    canvas.drawCircle(center, circleRadius, backdrop);
    canvas.save();
    canvas.clipPath(Path()..addOval(disc));

    if (mode != HecwaOrbMode.idle) {
      final lightA = Offset(
        center.dx + math.sin(tau) * circleRadius * 0.38,
        center.dy + math.cos(tau * 1.2) * circleRadius * 0.34,
      );
      final lightB = Offset(
        center.dx - math.cos(tau * 0.8) * circleRadius * 0.42,
        center.dy - math.sin(tau * 1.3) * circleRadius * 0.38,
      );
      canvas.drawCircle(
        lightA,
        circleRadius * 0.95,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  const Color(0xFF67E8F9).withValues(alpha: 0.40),
                  Colors.transparent,
                ],
              ).createShader(
                Rect.fromCircle(center: lightA, radius: circleRadius * 0.95),
              ),
      );
      canvas.drawCircle(
        lightB,
        circleRadius * 0.92,
        Paint()
          ..shader =
              RadialGradient(
                colors: [
                  const Color(0xFFA5B4FC).withValues(alpha: 0.30),
                  Colors.transparent,
                ],
              ).createShader(
                Rect.fromCircle(center: lightB, radius: circleRadius * 0.92),
              ),
      );
    }

    // Smooth speech drive when AI is talking.
    final speakingEnvelope =
        0.52 +
        0.34 *
            (0.5 + 0.5 * math.sin(tau * 5.0)) *
            (0.65 + 0.35 * math.cos(tau * 3.0 + 0.6));
    final voiceDrive = switch (mode) {
      HecwaOrbMode.speaking =>
        math.max(level, speakingEnvelope).clamp(0.0, 1.0),
      HecwaOrbMode.listening => level.clamp(0.0, 1.0),
      HecwaOrbMode.thinking => 0.55,
      HecwaOrbMode.idle => 0.0,
    };

    final fillPaint = Paint()..style = PaintingStyle.fill;
    final maxBounceY = pixelStep * 1.45;

    for (var i = 0; i < _hecwa2dPixelNodes.length; i++) {
      final node = _hecwa2dPixelNodes[i];

      // Strictly 2D still X position (zero rotation, zero floating).
      final px = center.dx + node.nx * circleRadius;
      var py = center.dy + node.ny * circleRadius;
      var sizeScale = 1.0;

      // Vertical up-and-down motion ONLY when talking / listening / thinking.
      if (mode == HecwaOrbMode.speaking) {
        final colWave =
            math.sin(tau * 6.0 + node.colPhase) *
            (0.68 + 0.32 * math.cos(tau * 3.0 + node.ny * 2.0));
        final edgeScale = 1.0 - node.dist * 0.24;
        py += colWave * maxBounceY * voiceDrive * edgeScale;
        sizeScale = (0.86 + 0.32 * colWave.abs() * voiceDrive).clamp(
          0.78,
          1.28,
        );
      } else if (mode == HecwaOrbMode.listening && voiceDrive > 0.03) {
        final colWave = math.sin(tau * 4.0 + node.colPhase);
        py +=
            colWave *
            (pixelStep * 0.95) *
            voiceDrive *
            (1.0 - node.dist * 0.28);
        sizeScale = (0.94 + 0.18 * colWave.abs() * voiceDrive).clamp(
          0.88,
          1.16,
        );
      } else if (mode == HecwaOrbMode.thinking) {
        final wave = math.sin(tau * 3.0 - node.nx * 3.2);
        py += wave * (pixelStep * 0.62) * (1.0 - node.dist * 0.25);
        sizeScale = (0.92 + 0.16 * wave.abs()).clamp(0.86, 1.12);
      }

      // Two crossing color waves create depth without moving the outer circle.
      final gradCoord =
          (node.nx * 0.55 + node.ny * 0.45) * 0.48 +
          progress +
          math.sin(tau * 1.7 + node.ny * 4.5) * 0.045;
      var color = _sampleCyclicGradient(stops, gradCoord);
      final shimmer = mode == HecwaOrbMode.idle
          ? 0.0
          : (0.5 + 0.5 * math.sin(tau * 2.0 - node.nx * 5.0 + node.ny * 3.0)) *
                0.18;
      color = Color.lerp(color, Colors.white, shimmer)!;

      // Gentle highlight on active talk peaks for crisp readability.
      if (voiceDrive > 0.1 && mode == HecwaOrbMode.speaking) {
        final boost = ((sizeScale - 0.92).clamp(0.0, 0.36) * 0.65);
        color = Color.lerp(color, Colors.white, boost)!;
      }

      final side = basePixelSide * sizeScale;
      final rect = Rect.fromCenter(
        center: Offset(px, py),
        width: side,
        height: side,
      );
      fillPaint.color = color;
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(side * 0.26)),
        fillPaint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HecwaPixelOrbPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.mode != mode ||
      oldDelegate.level != level ||
      oldDelegate.isDark != isDark;
}
