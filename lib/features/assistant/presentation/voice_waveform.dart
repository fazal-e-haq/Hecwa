import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A bounded envelope of actual microphone levels. Only the paint layer updates.
class VoiceLevels extends ChangeNotifier {
  final samples = List<double>.filled(22, 0);
  void add(double level) {
    samples.setRange(0, samples.length - 1, samples, 1);
    samples.last = level.isFinite ? level.clamp(0, 1) : 0;
    notifyListeners();
  }

  void reset() {
    samples.fillRange(0, samples.length, 0);
    notifyListeners();
  }
}

class VoiceWaveform extends StatelessWidget {
  const VoiceWaveform({
    super.key,
    required this.levels,
    this.unmetered = false,
  });
  final VoiceLevels levels;
  final bool unmetered;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Microphone listening',
      child: SizedBox(
        height: 25,
        width: 78,
        child: MediaQuery.disableAnimationsOf(context)
            ? const Icon(Icons.mic, size: 18)
            : RepaintBoundary(
                child: unmetered
                    ? _ListeningActivity(levels: levels)
                    : CustomPaint(
                        painter: _WavePainter(
                          levels,
                          Theme.of(context).colorScheme.primary,
                        ),
                      ),
              ),
      ),
    );
  }
}

// Browser dictation exposes words but does not expose the microphone level.
class _ListeningActivity extends StatefulWidget {
  const _ListeningActivity({required this.levels});
  final VoiceLevels levels;
  @override
  State<_ListeningActivity> createState() => _ListeningActivityState();
}

class _ListeningActivityState extends State<_ListeningActivity>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();
  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _WavePainter(
      widget.levels,
      Theme.of(context).colorScheme.primary,
      _motion,
    ),
  );
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.levels, this.color, [this.motion])
    : super(repaint: motion ?? levels);
  final Animation<double>? motion;
  final VoiceLevels levels;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / levels.samples.length;
    final paint = Paint()
      ..color = color
      ..strokeWidth = math.min(3, step * .58)
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < levels.samples.length; i++) {
      final x = step * (i + .5);
      final cycle = motion?.value;
      final level = cycle == null
          ? levels.samples[i]
          : .12 +
                .45 *
                    math
                        .sin((i / levels.samples.length - cycle) * 2 * math.pi)
                        .abs();
      final half = 1 + level * (size.height / 2 - 2);
      canvas.drawLine(
        Offset(x, size.height / 2 - half),
        Offset(x, size.height / 2 + half),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.color != color || old.levels != levels || old.motion != motion;
}
