import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../engine/context_os_controller.dart';
import '../../models/context_models.dart';
import '../../theme/context_theme.dart';

// Full-screen pure-black radial motion, fall, snatch, and crash guard visualizer
class MotionMonitorScreen extends StatefulWidget {
  final ContextOsController controller;

  const MotionMonitorScreen({super.key, required this.controller});

  @override
  State<MotionMonitorScreen> createState() => _MotionMonitorScreenState();
}

class _MotionMonitorScreenState extends State<MotionMonitorScreen>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<_MotionFrameState> _frameNotifier = ValueNotifier(
    const _MotionFrameState(),
  );

  Duration _lastElapsed = Duration.zero;
  double _wavePhase = 0.0;
  double _displayMag = 0.0;
  double _displayPeak = 0.0;
  double _smoothedEnergy = 0.02;
  double _sessionMaxMs2 = 0.0;

  @override
  void initState() {
    super.initState();
    final initial = widget.controller.snapshotNotifier.value.motion;
    _displayMag = initial.magnitudeMs2;
    _displayPeak = initial.peakWindowMs2;
    _sessionMaxMs2 = initial.peakWindowMs2;
    _smoothedEnergy = _forceToEnergy(
      math.max(_displayMag, _displayPeak * 0.85),
    );
    _ticker = createTicker(_onTick)..start();
  }

  // Maps real linear acceleration (m/s^2) nonlinearly to calm idle vs impact burst
  static double _forceToEnergy(double force) {
    if (force <= 0.6) {
      return (force / 0.6).clamp(0.0, 1.0) * 0.06;
    }
    if (force <= 6.0) {
      return 0.06 + ((force - 0.6) / 5.4) * 0.28;
    }
    if (force <= 12.5) {
      return 0.34 + ((force - 6.0) / 6.5) * 0.26;
    }
    if (force <= 26.0) {
      return 0.60 + ((force - 12.5) / 13.5) * 0.28;
    }
    return (0.88 + ((force - 26.0) / 10.0) * 0.12).clamp(0.88, 1.0);
  }

  void _onTick(Duration elapsed) {
    final dt = (_lastElapsed == Duration.zero)
        ? 0.016
        : ((elapsed - _lastElapsed).inMicroseconds / 1000000.0).clamp(
            0.001,
            0.05,
          );
    _lastElapsed = elapsed;

    final m = widget.controller.snapshotNotifier.value.motion;
    if (m.peakWindowMs2 > _sessionMaxMs2) {
      _sessionMaxMs2 = m.peakWindowMs2;
    }

    final targetMag = m.magnitudeMs2;
    final targetPeak = m.peakWindowMs2;

    final magLerp = targetMag > _displayMag
        ? (targetMag > 3.0 ? 0.22 : 0.08)
        : 0.10;
    final peakLerp = targetPeak > _displayPeak ? 0.26 : 0.06;
    _displayMag += (targetMag - _displayMag) * magLerp;
    _displayPeak += (targetPeak - _displayPeak) * peakLerp;

    final combined = math.max(_displayMag, _displayPeak * 0.82);
    final targetEnergy = _forceToEnergy(combined);
    final energyLerp = targetEnergy > _smoothedEnergy ? 0.20 : 0.07;
    _smoothedEnergy += (targetEnergy - _smoothedEnergy) * energyLerp;

    // Continuous phase accumulation prevents jumps on fluctuating m/s^2 readings
    _wavePhase += dt * (0.45 + _smoothedEnergy * 2.6);

    _frameNotifier.value = _MotionFrameState(
      wavePhase: _wavePhase,
      mag: _displayMag,
      peak: _displayPeak,
      energy: _smoothedEnergy,
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frameNotifier.dispose();
    super.dispose();
  }

  static Color _motionAccent(MotionState state) => switch (state) {
    MotionState.severeImpact || MotionState.violentShake => ContextTheme.crimson,
    MotionState.walking => ContextTheme.ochre,
    MotionState.still => ContextTheme.bone,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: const Text(
          'Motion & Impact',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        actions: [
          ValueListenableBuilder<ClassifiedContext>(
            valueListenable: widget.controller.contextNotifier,
            builder: (context, ctx, _) {
              final accent = _motionAccent(ctx.motion);
              return Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      ctx.motion.label,
                      style: const TextStyle(
                        fontSize: 12,
                        color: ContextTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Quiet centered top line inspired by reference precision aesthetic
            ValueListenableBuilder<bool>(
              valueListenable: widget.controller.autoSosEnabledNotifier,
              builder: (context, armed, _) {
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 6,
                  ),
                  child: Text(
                    armed
                        ? 'Crash, fall & snatch guard armed — 26.0 m/s²'
                        : 'Automatic impact SOS guard paused',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: ContextTheme.textSecondary,
                    ),
                  ),
                );
              },
            ),

            // Centerpiece: Precision Radial Starburst Dial + Center Numeric Hub
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _RadialMotionDialPainter(
                      frameListenable: _frameNotifier,
                    ),
                  ),
                ),
              ),
            ),

            // Symmetrical twin telemetry pods + bottom impact deck
            _MotionBottomDeck(
              controller: widget.controller,
              sessionMaxMs2: _sessionMaxMs2,
              onResetMax: () => setState(() => _sessionMaxMs2 = 0.0),
            ),
          ],
        ),
      ),
    );
  }
}

class _MotionBottomDeck extends StatelessWidget {
  final ContextOsController controller;
  final double sessionMaxMs2;
  final VoidCallback onResetMax;

  const _MotionBottomDeck({
    required this.controller,
    required this.sessionMaxMs2,
    required this.onResetMax,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller.snapshotNotifier,
        controller.contextNotifier,
        controller.autoSosEnabledNotifier,
      ]),
      builder: (context, _) {
        final m = controller.snapshotNotifier.value.motion;
        final ctx = controller.contextNotifier.value;
        final autoSos = controller.autoSosEnabledNotifier.value;
        final accent = _MotionMonitorScreenState._motionAccent(ctx.motion);

        final gForce = m.magnitudeMs2 / 9.81;

        return Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
          decoration: const BoxDecoration(
            color: ContextTheme.surfaceOled,
            border: Border(top: BorderSide(color: ContextTheme.hairlineOled)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Twin symmetrical instrumentation pods
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: onResetMax,
                      borderRadius: BorderRadius.circular(10),
                      child: _MetricPod(
                        leftLabel: 'G-Force',
                        leftValue: '${gForce.toStringAsFixed(2)} g',
                        rightLabel: 'Max',
                        rightValue: sessionMaxMs2.toStringAsFixed(1),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _MetricPod(
                      leftLabel: 'Rate',
                      leftValue: m.samplingMode == 'normal' ? 'Eco 5Hz' : '60Hz',
                      rightLabel: 'Wakeups',
                      rightValue: '${m.eventCount}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Proportional threshold scale (Walk 1.2 | Shake 12.5 | Crash/Snatch 26+)
              _MotionThresholdBar(
                forceMs2: math.max(m.magnitudeMs2, m.peakWindowMs2),
                accent: accent,
              ),
              const SizedBox(height: 10),

              const Divider(height: 1),
              const SizedBox(height: 8),

              // Real-world Crash, Fall & Snatch SOS Guard Toggle
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Auto-SOS Impact Guard',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Starts 5s alert at >=26 m/s² crash/drop or shake + scream',
                          style: const TextStyle(
                            fontSize: 11,
                            color: ContextTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Switch(
                    value: autoSos,
                    onChanged: controller.setAutoSosEnabled,
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MetricPod extends StatelessWidget {
  final String leftLabel;
  final String leftValue;
  final String rightLabel;
  final String rightValue;

  const _MetricPod({
    required this.leftLabel,
    required this.leftValue,
    required this.rightLabel,
    required this.rightValue,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ContextTheme.hairlineOled),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  leftLabel,
                  style: const TextStyle(
                    fontSize: 10,
                    color: ContextTheme.textMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  leftValue,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                rightLabel,
                style: const TextStyle(
                  fontSize: 10,
                  color: ContextTheme.textMuted,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                rightValue,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                  color: ContextTheme.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MotionThresholdBar extends StatelessWidget {
  final double forceMs2;
  final Color accent;

  const _MotionThresholdBar({required this.forceMs2, required this.accent});

  @override
  Widget build(BuildContext context) {
    // 0 .. 32 m/s^2 display range; exact marks: Walk 1.2, Shake 12.5, SOS Impact 26.0
    final norm = (forceMs2 / 32.0).clamp(0.0, 1.0);
    const markerFractions = [1.2 / 32.0, 12.5 / 32.0, 26.0 / 32.0];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return Stack(
              children: [
                Container(
                  height: 6,
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(color: ContextTheme.hairlineOled),
                  ),
                  child: FractionallySizedBox(
                    widthFactor: norm,
                    child: Container(
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
                for (final frac in markerFractions)
                  Positioned(
                    left: (width * frac) - 0.5,
                    top: 0,
                    bottom: 0,
                    child: Container(
                      width: 1,
                      color: Colors.white.withValues(alpha: 0.25),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 5),
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '0',
              style: TextStyle(fontSize: 10, color: ContextTheme.textMuted),
            ),
            Text(
              '1.2 Walk',
              style: TextStyle(fontSize: 10, color: ContextTheme.textMuted),
            ),
            Text(
              '12.5 Shake',
              style: TextStyle(fontSize: 10, color: ContextTheme.textMuted),
            ),
            Text(
              '26+ SOS',
              style: TextStyle(fontSize: 10, color: ContextTheme.textMuted),
            ),
          ],
        ),
      ],
    );
  }
}

class _MotionFrameState {
  final double wavePhase;
  final double mag;
  final double peak;
  final double energy;

  const _MotionFrameState({
    this.wavePhase = 0.0,
    this.mag = 0.0,
    this.peak = 0.0,
    this.energy = 0.02,
  });
}

class _RadialMotionDialPainter extends CustomPainter {
  final ValueNotifier<_MotionFrameState> frameListenable;

  static const int _spokeCount = 96;

  _RadialMotionDialPainter({required this.frameListenable})
    : super(repaint: frameListenable);

  @override
  void paint(Canvas canvas, Size size) {
    final f = frameListenable.value;
    final wp = f.wavePhase;
    final energy = f.energy;

    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final center = Offset(cx, cy);
    final outerR = math.min(size.width, size.height) * 0.44;
    final hubR = outerR * 0.44;

    if (outerR <= 24) return;

    // 1) Faint outer precision boundary ring
    final ringPaint = Paint()
      ..color = const Color(0xFF27272B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawCircle(center, outerR, ringPaint);

    // 2) Top calibration gauge arc + center crown tick
    final activeSweep = ((f.peak / 26.0).clamp(0.06, 1.0)) * (math.pi * 0.46);
    final arcRect = Rect.fromCircle(center: center, radius: outerR + 6);
    canvas.drawArc(
      arcRect,
      -math.pi / 2 - activeSweep / 2,
      activeSweep,
      false,
      Paint()
        ..color = _spokeColorForForce(f.peak, 1.0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      Offset(cx, cy - outerR - 11),
      Offset(cx, cy - outerR - 4),
      Paint()
        ..color = ContextTheme.textPrimary
        ..strokeWidth = 1.4,
    );

    // 3) 96 precision radial spokes reacting smoothly to acceleration & wave harmonics
    final spokePaint = Paint()..strokeCap = StrokeCap.round;
    final span = outerR - hubR;
    final maxInwardFraction = 0.24 + energy * 0.68;

    for (var i = 0; i < _spokeCount; i++) {
      final theta = (i / _spokeCount) * math.pi * 2.0 - math.pi / 2.0;
      final harmonic =
          0.5 +
          0.5 *
              math.sin(theta * 5.0 + wp) *
              math.cos(theta * 3.0 - wp * 0.65);

      final reach = span * (0.18 + harmonic * maxInwardFraction);
      final startR = outerR - 2.0;
      final endR = (startR - reach).clamp(hubR + 4.0, startR);

      final cosT = math.cos(theta);
      final sinT = math.sin(theta);

      final intensity = (0.22 + harmonic * (0.25 + energy * 0.53)).clamp(
        0.18,
        1.0,
      );
      spokePaint
        ..color = _spokeColorForForce(f.peak, intensity)
        ..strokeWidth = 0.9 + energy * 0.55;

      canvas.drawLine(
        Offset(cx + cosT * startR, cy + sinT * startR),
        Offset(cx + cosT * endR, cy + sinT * endR),
        spokePaint,
      );
    }

    // 4) Central crisp circular hub with dark floor and thin metallic perimeter
    canvas.drawCircle(center, hubR, Paint()..color = const Color(0xFF0A0A0C));
    canvas.drawCircle(
      center,
      hubR,
      Paint()
        ..color = const Color(0xFF27272B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // 5) Hub typography: Peak micro-label + thin centered numeral + horizontal limit notch
    _drawCenteredText(
      canvas,
      'PEAK ${f.peak.toStringAsFixed(1)}',
      Offset(cx, cy - hubR * 0.44),
      const TextStyle(
        fontSize: 10.5,
        letterSpacing: 0.7,
        fontFeatures: [FontFeature.tabularFigures()],
        color: ContextTheme.textMuted,
      ),
    );

    _drawCenteredText(
      canvas,
      f.mag.toStringAsFixed(1),
      Offset(cx, cy - 2),
      const TextStyle(
        fontSize: 38,
        fontWeight: FontWeight.w300,
        fontFeatures: [FontFeature.tabularFigures()],
        color: ContextTheme.textPrimary,
      ),
    );

    _drawCenteredText(
      canvas,
      'm/s²',
      Offset(cx, cy + hubR * 0.36),
      const TextStyle(fontSize: 11, color: ContextTheme.textMuted),
    );

    // Mini horizontal impact meter inside bottom of hub
    final miniW = hubR * 0.85;
    final miniY = cy + hubR * 0.62;
    canvas.drawLine(
      Offset(cx - miniW / 2, miniY),
      Offset(cx + miniW / 2, miniY),
      Paint()
        ..color = const Color(0xFF27272B)
        ..strokeWidth = 2,
    );
    final fillW = miniW * (f.peak / 26.0).clamp(0.04, 1.0);
    canvas.drawLine(
      Offset(cx - fillW / 2, miniY),
      Offset(cx + fillW / 2, miniY),
      Paint()
        ..color = _spokeColorForForce(f.peak, 0.95)
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
  }

  static Color _spokeColorForForce(double peak, double alpha) {
    if (peak >= 26.0) return ContextTheme.crimson.withValues(alpha: alpha);
    if (peak >= 12.5) return ContextTheme.ochre.withValues(alpha: alpha);
    return ContextTheme.bone.withValues(alpha: alpha * 0.78);
  }

  static void _drawCenteredText(
    Canvas canvas,
    String text,
    Offset center,
    TextStyle style,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _RadialMotionDialPainter oldDelegate) =>
      oldDelegate.frameListenable != frameListenable;
}
