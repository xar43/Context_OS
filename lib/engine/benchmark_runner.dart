import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/sensor_snapshot.dart';

import 'dart:math' as math;

// 30s Automated A/B Benchmark ke 4 lifecycle stages
enum BenchmarkPhase { idle, baseline, adaptivePolicy, completed }

// Ek 15s phase (Baseline ya ContextOS) ke real hardware measurements store karta hai
class PhaseStats {
  final double avgCurrentMa;
  final double peakCurrentMa;
  final double wakeupsPerMin;
  final int bytesDeferred;
  final List<double> maTimeline;

  const PhaseStats({
    this.avgCurrentMa = 0.0,
    this.peakCurrentMa = 0.0,
    this.wakeupsPerMin = 0.0,
    this.bytesDeferred = 0,
    this.maTimeline = const [],
  });
}

// 30s A/B test ka final Before-vs-After comparison packet (Tab 4 Charts ke liye)
class BenchmarkResult {
  final PhaseStats baseline;
  final PhaseStats contextOs;
  final int completedAtMs;

  const BenchmarkResult({
    required this.baseline,
    required this.contextOs,
    required this.completedAtMs,
  });

  // Real BatteryManager mA drain me % farq (positive => ContextOS ne bijli bachayi!)
  double get currentSavingsPercent {
    if (baseline.avgCurrentMa <= 0.1) return 0.0;
    return ((baseline.avgCurrentMa - contextOs.avgCurrentMa) /
            baseline.avgCurrentMa) *
        100.0;
  }

  // Hardware sensor wakeups/min me % kami (SENSOR_DELAY_UI vs NORMAL)
  double get wakeupReductionPercent {
    if (baseline.wakeupsPerMin <= 0.1) return 0.0;
    return ((baseline.wakeupsPerMin - contextOs.wakeupsPerMin) /
            baseline.wakeupsPerMin) *
        100.0;
  }

  int get bytesSaved => contextOs.bytesDeferred;
}

// 30s Automated A/B Benchmark (15s Baseline Mode vs 15s ContextOS Policy Mode) chalata hai
class BenchmarkRunner extends ChangeNotifier {
  static const int phaseDurationSec = 15;
  static const int totalDurationSec = phaseDurationSec * 2;

  BenchmarkPhase _phase = BenchmarkPhase.idle;
  int _elapsedSeconds = 0;
  BenchmarkResult? _lastResult;
  Timer? _timer;
  // Har 15s phase ke start counters aur live mA readings store karne ke liye buffers
  int _phaseStartEventCount = 0;
  int _phaseStartDeferredBytes = 0;
  final List<double> _currentSamples = [];
  PhaseStats? _baselineStats;

  List<double> get liveTimeline => List.unmodifiable(_currentSamples);

  BenchmarkPhase get phase => _phase;
  int get elapsedSeconds => _elapsedSeconds;
  bool get isRunning =>
      _phase == BenchmarkPhase.baseline ||
      _phase == BenchmarkPhase.adaptivePolicy;
  double get progress =>
      isRunning ? (_elapsedSeconds / totalDurationSec).clamp(0.0, 1.0) : 0.0;
  BenchmarkResult? get lastResult => _lastResult;

  // 30s A/B Benchmark shuru karta hai (callbacks se Kotlin policy aur test workload trigger hote hain)
  void start({
    required SensorSnapshot Function() getSnapshot,
    required int Function() getDeferredBytes,
    required Future<void> Function(bool adaptiveOn) onSwitchPhase,
    required Future<void> Function(int stepIndex) onRunWorkloadUpload,
  }) {
    if (isRunning) return;

    _timer?.cancel();
    _phase = BenchmarkPhase.baseline;
    _elapsedSeconds = 0;
    _lastResult = null;
    _baselineStats = null;
    _currentSamples.clear();

    // Phase A start hone se pehle real motion eventCount aur deferred bytes baseline note karo
    final initialSnap = getSnapshot();
    _phaseStartEventCount = initialSnap.motion.eventCount;
    _phaseStartDeferredBytes = getDeferredBytes();
    notifyListeners();

    // Sabse pehle Phase A (15s Baseline Unthrottled Mode) active karo
    onSwitchPhase(false);

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!isRunning) {
        timer.cancel();
        return;
      }
      _elapsedSeconds++;
      _onTick(
        timer: timer,
        getSnapshot: getSnapshot,
        getDeferredBytes: getDeferredBytes,
        onSwitchPhase: onSwitchPhase,
        onRunWorkloadUpload: onRunWorkloadUpload,
      );
    });
  }

  // Har 1 second par live mA record karta hai, test uploads chalata hai, aur t=15 / t=30 par phase badalta hai
  void _onTick({
    required Timer timer,
    required SensorSnapshot Function() getSnapshot,
    required int Function() getDeferredBytes,
    required Future<void> Function(bool adaptiveOn) onSwitchPhase,
    required Future<void> Function(int stepIndex) onRunWorkloadUpload,
  }) {
    final snap = getSnapshot();
    _currentSamples.add(snap.power.currentMa);

    // Dono 15s phases me bilkul barabar 3 workload uploads trigger karte hain (fair A/B test!)
    final phaseSecond = _phase == BenchmarkPhase.baseline
        ? _elapsedSeconds
        : (_elapsedSeconds - phaseDurationSec);
    if (phaseSecond == 3 || phaseSecond == 7 || phaseSecond == 11) {
      onRunWorkloadUpload(phaseSecond);
    }

    // t = 15s: Phase A (Baseline) finish karke Phase B (ContextOS Eco Policy) start karo
    if (_phase == BenchmarkPhase.baseline &&
        _elapsedSeconds >= phaseDurationSec) {
      _baselineStats = _buildStats(snap, getDeferredBytes());
      _phase = BenchmarkPhase.adaptivePolicy;
      _currentSamples.clear();
      _phaseStartEventCount = snap.motion.eventCount;
      _phaseStartDeferredBytes = getDeferredBytes();
      onSwitchPhase(true);
      notifyListeners();
      return;
    }

    // t = 30s: Phase B finish karke final Before-vs-After BenchmarkResult save karo
    if (_phase == BenchmarkPhase.adaptivePolicy &&
        _elapsedSeconds >= totalDurationSec) {
      final contextStats = _buildStats(snap, getDeferredBytes());
      _lastResult = BenchmarkResult(
        baseline: _baselineStats ?? const PhaseStats(),
        contextOs: contextStats,
        completedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      _phase = BenchmarkPhase.completed;
      timer.cancel();
      _timer = null;
      // Normal live adaptive evaluation wapas restore karo
      onSwitchPhase(false);
      notifyListeners();
      return;
    }

    notifyListeners();
  }

  // DRY Helper: Phase A aur Phase B dono ke liye avg mA, peak mA, wakeups/min, aur deferred bytes nikalta hai
  PhaseStats _buildStats(SensorSnapshot endSnap, int deferredNow) {
    final samples = List<double>.from(_currentSamples);
    final avgMa = samples.isEmpty
        ? 0.0
        : samples.reduce((a, b) => a + b) / samples.length;
    final peakMa = samples.isEmpty ? 0.0 : samples.reduce(math.max);

    final deltaEvents = math.max(
      0,
      endSnap.motion.eventCount - _phaseStartEventCount,
    );
    // 15s window me mile real hardware wakeups ko per-minute rate (* 4) me badlo
    final wakeupsPerMin = deltaEvents * (60.0 / phaseDurationSec);
    final deferredBytes = math.max(0, deferredNow - _phaseStartDeferredBytes);

    return PhaseStats(
      avgCurrentMa: avgMa,
      peakCurrentMa: peakMa,
      wakeupsPerMin: wakeupsPerMin,
      bytesDeferred: deferredBytes,
      maTimeline: samples,
    );
  }

  // Agar user beech me Benchmark Cancel kare toh timer rok kar normal mode restore karta hai
  void cancel({Future<void> Function(bool adaptiveOn)? onReset}) {
    _timer?.cancel();
    _timer = null;
    _phase = BenchmarkPhase.idle;
    _elapsedSeconds = 0;
    _currentSamples.clear();
    onReset?.call(false);
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
