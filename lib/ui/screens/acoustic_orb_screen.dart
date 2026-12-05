import 'dart:math' as math;
import 'dart:ui' show FontFeature, PointMode;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../engine/context_os_controller.dart';
import '../../models/context_models.dart';
import '../../models/sensor_snapshot.dart';
import '../../theme/context_theme.dart';
import '../widget/sparkline_painter.dart';

// Full-screen pure-black 3D dotted particle voice visualizer + GPS & adaptive sound panel
class AcousticOrbScreen extends StatefulWidget {
  final ContextOsController controller;

  const AcousticOrbScreen({super.key, required this.controller});

  @override
  State<AcousticOrbScreen> createState() => _AcousticOrbScreenState();
}

class _AcousticOrbScreenState extends State<AcousticOrbScreen>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<_OrbFrameState> _frameNotifier = ValueNotifier(
    const _OrbFrameState(),
  );

  // Precomputed 3D dot cloud (calculated once -> zero per-frame allocation)
  late final List<_OrbParticle> _particles = _generateParticles();

  double _spinAngle = 0.0;
  double _wavePhase = 0.0;
  Duration _lastElapsed = Duration.zero;
  double _displayDb = 32.0;
  double _smoothedEnergy = 0.02;
  double _sessionPeakDb = 0.0;
  double _userYaw = 0.0;
  double _userPitch = 0.16;

  @override
  void initState() {
    super.initState();
    final initial = widget.controller.snapshotNotifier.value.noise;
    if (initial.hasPermission) {
      _displayDb = initial.decibels;
      _sessionPeakDb = initial.peakDecibels;
      _smoothedEnergy = _dbToEnergy(_displayDb);
    }
    _ticker = createTicker(_onTick)..start();
  }

  // Maps dB nonlinearly so quiet room noise (25-38 dB) stays calm & steady, while speech/screams bloom
  static double _dbToEnergy(double db) {
    if (db <= 38.0) {
      return ((db - 25.0) / 13.0).clamp(0.0, 1.0) * 0.08;
    }
    if (db <= 62.0) {
      return 0.08 + ((db - 38.0) / 24.0) * 0.26;
    }
    if (db <= 75.0) {
      return 0.34 + ((db - 62.0) / 13.0) * 0.31;
    }
    if (db <= 85.0) {
      return 0.65 + ((db - 75.0) / 10.0) * 0.21;
    }
    return (0.86 + ((db - 85.0) / 15.0) * 0.14).clamp(0.86, 1.0);
  }

  void _onTick(Duration elapsed) {
    final dt = (_lastElapsed == Duration.zero)
        ? 0.016
        : ((elapsed - _lastElapsed).inMicroseconds / 1000000.0).clamp(
            0.001,
            0.05,
          );
    _lastElapsed = elapsed;

    final noise = widget.controller.snapshotNotifier.value.noise;
    final targetDb = noise.hasPermission
        ? math.max(noise.decibels, noise.peakDecibels * 0.88)
        : 30.0;

    if (noise.hasPermission && noise.peakDecibels > _sessionPeakDb) {
      _sessionPeakDb = noise.peakDecibels;
    }

    // Gentle damping in quiet range (<55 dB) avoids 25-35 dB jitter; fast attack on loud spikes
    final dbLerp = targetDb > _displayDb
        ? (targetDb > 55.0 ? 0.16 : 0.06)
        : 0.05;
    _displayDb += (targetDb - _displayDb) * dbLerp;

    final targetEnergy = _dbToEnergy(_displayDb);
    final energyLerp = targetEnergy > _smoothedEnergy ? 0.15 : 0.06;
    _smoothedEnergy += (targetEnergy - _smoothedEnergy) * energyLerp;

    // Continuous phase accumulation eliminates sudden jumps when dB changes
    _spinAngle += dt * (0.03 + _smoothedEnergy * 0.42);
    _wavePhase += dt * (0.28 + _smoothedEnergy * 2.25);

    _frameNotifier.value = _OrbFrameState(
      spinAngle: _spinAngle,
      wavePhase: _wavePhase,
      energy: _smoothedEnergy,
      yaw: _userYaw,
      pitch: _userPitch,
    );
  }

  void _resetOrientation() {
    _userYaw = 0.0;
    _userPitch = 0.16;
  }

  Future<void> _copyCoordinates(LocationData loc) async {
    if (loc.latitude == null || loc.longitude == null) return;
    final coords =
        '${loc.latitude!.toStringAsFixed(5)}, ${loc.longitude!.toStringAsFixed(5)}';
    await Clipboard.setData(ClipboardData(text: coords));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Copied $coords'),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frameNotifier.dispose();
    super.dispose();
  }

  static List<_OrbParticle> _generateParticles() {
    final rng = math.Random(42);
    final list = <_OrbParticle>[];
    const shellCount = 1320;
    const haloCount = 280;
    final goldenAngle = math.pi * (3.0 - math.sqrt(5.0));

    for (var i = 0; i < shellCount; i++) {
      final t = (i + 0.5) / shellCount;
      final y = 1.0 - 2.0 * t;
      final radiusAtY = math.sqrt(math.max(0.0, 1.0 - y * y));
      final theta = goldenAngle * i + (rng.nextDouble() - 0.5) * 0.16;

      list.add(
        _OrbParticle(
          ux: math.cos(theta) * radiusAtY,
          uy: y,
          uz: math.sin(theta) * radiusAtY,
          shellScale: 0.92 + rng.nextDouble() * 0.13,
          phase: rng.nextDouble() * math.pi * 2,
          isHalo: false,
        ),
      );
    }

    for (var i = 0; i < haloCount; i++) {
      final z = rng.nextDouble() * 2.0 - 1.0;
      final a = rng.nextDouble() * math.pi * 2;
      final r = math.sqrt(math.max(0.0, 1.0 - z * z));
      list.add(
        _OrbParticle(
          ux: math.cos(a) * r,
          uy: z,
          uz: math.sin(a) * r,
          shellScale: 1.04 + rng.nextDouble() * 0.16,
          phase: rng.nextDouble() * math.pi * 2,
          isHalo: true,
        ),
      );
    }

    return list;
  }

  static Color _noiseAccent(NoiseState state) => switch (state) {
    NoiseState.screamSpike => ContextTheme.crimson,
    NoiseState.noisy => ContextTheme.ochre,
    NoiseState.quiet => ContextTheme.taupe,
    NoiseState.normal => ContextTheme.sage,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: const Text(
          'Acoustic & GPS',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        actions: [
          ValueListenableBuilder<ClassifiedContext>(
            valueListenable: widget.controller.contextNotifier,
            builder: (context, ctx, _) {
              final accent = _noiseAccent(ctx.noise);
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
                      ctx.noise.label,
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
            // Interactive 3D Particle Sphere (swipe to orbit, double-tap to center)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onDoubleTap: _resetOrientation,
                onPanUpdate: (details) {
                  _userYaw += details.delta.dx * 0.008;
                  _userPitch = (_userPitch + details.delta.dy * 0.006).clamp(
                    -1.1,
                    1.1,
                  );
                },
                child: Center(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _AcousticOrbPainter(
                        particles: _particles,
                        frameListenable: _frameNotifier,
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // Bottom Instrumentation Deck (Acoustic threshold bar + GPS details + quick controls)
            _BottomTelemetryDeck(
              controller: widget.controller,
              sessionPeakDb: _sessionPeakDb,
              onResetPeak: () => setState(() => _sessionPeakDb = 0.0),
              onCopyCoords: _copyCoordinates,
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomTelemetryDeck extends StatelessWidget {
  final ContextOsController controller;
  final double sessionPeakDb;
  final VoidCallback onResetPeak;
  final Future<void> Function(LocationData loc) onCopyCoords;

  const _BottomTelemetryDeck({
    required this.controller,
    required this.sessionPeakDb,
    required this.onResetPeak,
    required this.onCopyCoords,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller.snapshotNotifier,
        controller.contextNotifier,
        controller.policyNotifier,
        controller.autoSosEnabledNotifier,
      ]),
      builder: (context, _) {
        final snap = controller.snapshotNotifier.value;
        final ctx = controller.contextNotifier.value;
        final policy = controller.policyNotifier.value;
        final autoSos = controller.autoSosEnabledNotifier.value;
        final noise = snap.noise;
        final loc = snap.location;

        final accent = _AcousticOrbScreenState._noiseAccent(ctx.noise);
        final hasFix = loc.latitude != null && loc.longitude != null;

        return Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
          decoration: const BoxDecoration(
            color: ContextTheme.surfaceOled,
            border: Border(top: BorderSide(color: ContextTheme.hairlineOled)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!noise.hasPermission || !loc.hasPermission)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: controller.requestPermissions,
                      child: const Text('Grant Mic & GPS Permissions'),
                    ),
                  ),
                ),

              // Live numeric dB readout + Peak + Policy summary
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    noise.hasPermission
                        ? noise.decibels.toStringAsFixed(1)
                        : '--',
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                      color: ContextTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 5),
                  const Text(
                    'dB',
                    style: TextStyle(
                      fontSize: 13,
                      color: ContextTheme.textMuted,
                    ),
                  ),
                  const Spacer(),
                  GestureDetector(
                    onTap: onResetPeak,
                    child: Text(
                      noise.hasPermission
                          ? 'Peak ${noise.peakDecibels.toStringAsFixed(1)} · '
                                'Max ${sessionPeakDb.toStringAsFixed(1)}'
                          : noise.status,
                      style: const TextStyle(
                        fontSize: 12,
                        fontFeatures: [FontFeature.tabularFigures()],
                        color: ContextTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Threshold meter (38 dB Quiet | 75 dB Noisy | 85 dB Scream)
              _ThresholdMeterBar(
                decibels: noise.hasPermission ? noise.decibels : 25.0,
                accent: accent,
              ),
              const SizedBox(height: 8),

              if (noise.hasPermission)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ValueListenableBuilder<List<double>>(
                    valueListenable: controller.noiseHistoryNotifier,
                    builder: (context, values, _) => SparklineChart(
                      values: values,
                      color: accent,
                      height: 24,
                      minValue: 20,
                      maxValue: 105,
                    ),
                  ),
                ),

              const Divider(height: 1),
              const SizedBox(height: 10),

              // Structured GPS & Adaptive Policy strip
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Location',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: ContextTheme.textMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          hasFix
                              ? '${loc.latitude!.toStringAsFixed(4)}, ${loc.longitude!.toStringAsFixed(4)}'
                              : (loc.hasPermission ? 'Searching' : 'Blocked'),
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
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Accuracy',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: ContextTheme.textMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          loc.accuracyMeters != null
                              ? '±${loc.accuracyMeters!.round()}m'
                              : loc.provider,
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
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'GPS Mode',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: ContextTheme.textMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${loc.gpsMode} · ${policy.muteAudioAlerts ? "Muted" : "Audio"}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (hasFix)
                    TextButton(
                      onPressed: () => onCopyCoords(loc),
                      child: const Text('Copy Coords'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              const Divider(height: 1),
              const SizedBox(height: 6),

              // Auto-SOS Scream Guard Toggle
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Auto-SOS Scream Guard',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Starts 5s alert if sustained scream (>=82.5 dB, 1.5s+)',
                          style: TextStyle(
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

class _ThresholdMeterBar extends StatelessWidget {
  final double decibels;
  final Color accent;

  const _ThresholdMeterBar({required this.decibels, required this.accent});

  @override
  Widget build(BuildContext context) {
    final norm = ((decibels - 25.0) / 80.0).clamp(0.0, 1.0);
    // Exact normalized positions on 25..105 dB scale: Quiet 38, Noisy 75, Scream 85
    const markerFractions = [0.1625, 0.625, 0.75];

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
                    color: ContextTheme.hairlineOled,
                    borderRadius: BorderRadius.circular(3),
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
                      color: Colors.black.withValues(alpha: 0.75),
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
              '25 dB',
              style: TextStyle(fontSize: 10, color: ContextTheme.textMuted),
            ),
            Text(
              '38 Quiet',
              style: TextStyle(fontSize: 10, color: ContextTheme.textMuted),
            ),
            Text(
              '75 Noisy',
              style: TextStyle(fontSize: 10, color: ContextTheme.textMuted),
            ),
            Text(
              '85+ SOS',
              style: TextStyle(fontSize: 10, color: ContextTheme.textMuted),
            ),
          ],
        ),
      ],
    );
  }
}

class _OrbParticle {
  final double ux;
  final double uy;
  final double uz;
  final double shellScale;
  final double phase;
  final bool isHalo;

  const _OrbParticle({
    required this.ux,
    required this.uy,
    required this.uz,
    required this.shellScale,
    required this.phase,
    required this.isHalo,
  });
}

class _OrbFrameState {
  final double spinAngle;
  final double wavePhase;
  final double energy;
  final double yaw;
  final double pitch;

  const _OrbFrameState({
    this.spinAngle = 0.0,
    this.wavePhase = 0.0,
    this.energy = 0.02,
    this.yaw = 0.0,
    this.pitch = 0.16,
  });
}

class _AcousticOrbPainter extends CustomPainter {
  final List<_OrbParticle> particles;
  final ValueNotifier<_OrbFrameState> frameListenable;

  final List<Offset> _backSlate = [];
  final List<Offset> _coolRim = [];
  final List<Offset> _coolHighlight = [];
  final List<Offset> _midRose = [];
  final List<Offset> _warmOchre = [];
  final List<Offset> _hotCrimson = [];
  final List<Offset> _emberCrest = [];

  static final Paint _pBackSlate = Paint()
    ..color = const Color(0xFF4E5661).withValues(alpha: 0.22)
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 1.2;

  static final Paint _pCoolRim = Paint()
    ..color = const Color(0xFF94A0B0).withValues(alpha: 0.58)
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 1.7;

  static final Paint _pCoolHighlight = Paint()
    ..color = const Color(0xFFE4E4E7).withValues(alpha: 0.88)
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 2.0;

  static final Paint _pMidRose = Paint()
    ..color = const Color(0xFFB88378).withValues(alpha: 0.70)
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 1.9;

  static final Paint _pWarmOchre = Paint()
    ..color = const Color(0xFFD9874D).withValues(alpha: 0.86)
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 2.2;

  static final Paint _pHotCrimson = Paint()
    ..color = const Color(0xFFDF4949).withValues(alpha: 0.90)
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 2.3;

  static final Paint _pEmberCrest = Paint()
    ..color = const Color(0xFFF2AA63).withValues(alpha: 0.96)
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 2.6;

  _AcousticOrbPainter({
    required this.particles,
    required this.frameListenable,
  }) : super(repaint: frameListenable);

  @override
  void paint(Canvas canvas, Size size) {
    final f = frameListenable.value;
    final wp = f.wavePhase;
    final energy = f.energy;

    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final baseR = math.min(size.width, size.height) * 0.35;

    final rotY = f.spinAngle + f.yaw;
    final rotX = f.pitch;
    final cosY = math.cos(rotY);
    final sinY = math.sin(rotY);
    final cosX = math.cos(rotX);
    final sinX = math.sin(rotX);

    _backSlate.clear();
    _coolRim.clear();
    _coolHighlight.clear();
    _midRose.clear();
    _warmOchre.clear();
    _hotCrimson.clear();
    _emberCrest.clear();

    for (var i = 0; i < particles.length; i++) {
      final p = particles[i];

      final rx0 = p.ux * cosY - p.uz * sinY;
      final rz0 = p.ux * sinY + p.uz * cosY;
      final ry = p.uy * cosX - rz0 * sinX;
      final rz = p.uy * sinX + rz0 * cosX;

      // Uses continuous integrated wavePhase so changing dB never causes phase jumps
      final w1 =
          math.sin(rx0 * 3.8 + wp + p.phase * 0.14) *
          math.cos(ry * 3.4 - wp * 0.72);
      final w2 = math.sin(rz * 5.0 - wp * 1.15 + rx0 * 2.1) * 0.52;
      final wave = w1 + w2;

      final radialAmp = p.isHalo
          ? (0.014 + energy * 0.25)
          : (0.018 + energy * 0.19);
      final pinch = wave * (0.018 + energy * 0.11);

      final px = rx0 + ry * pinch;
      final py = ry - rx0 * pinch;
      final r = baseR * p.shellScale * (1.0 + wave * radialAmp);

      final persp = 2.6 / (2.6 - rz * 0.72);
      final screenPt = Offset(cx + px * r * persp, cy + py * r * persp);

      if (rz < -0.22) {
        _backSlate.add(screenPt);
        continue;
      }

      final heat = (py * 0.55 + 0.30) + (wave * 0.22) + (energy * 0.42);

      if (heat > 0.94 && wave > 0.42) {
        _emberCrest.add(screenPt);
      } else if (heat > 0.74) {
        _hotCrimson.add(screenPt);
      } else if (heat > 0.52) {
        _warmOchre.add(screenPt);
      } else if (heat > 0.32) {
        _midRose.add(screenPt);
      } else if (wave > 0.38 || (px * px + py * py) > 0.78) {
        _coolHighlight.add(screenPt);
      } else {
        _coolRim.add(screenPt);
      }
    }

    canvas.drawPoints(PointMode.points, _backSlate, _pBackSlate);
    canvas.drawPoints(PointMode.points, _coolRim, _pCoolRim);
    canvas.drawPoints(PointMode.points, _coolHighlight, _pCoolHighlight);
    canvas.drawPoints(PointMode.points, _midRose, _pMidRose);
    canvas.drawPoints(PointMode.points, _warmOchre, _pWarmOchre);
    canvas.drawPoints(PointMode.points, _hotCrimson, _pHotCrimson);
    canvas.drawPoints(PointMode.points, _emberCrest, _pEmberCrest);
  }

  @override
  bool shouldRepaint(covariant _AcousticOrbPainter oldDelegate) =>
      oldDelegate.particles != particles ||
      oldDelegate.frameListenable != frameListenable;
}
