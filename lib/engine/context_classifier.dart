import '../models/context_models.dart';
import '../models/sensor_snapshot.dart';

// O(1) fixed circular ring buffer: har sample par loop/list-shift ke bina sliding average deta hai
class _SlidingWindow {
  final int capacity;
  final List<double> _slots;
  int _index = 0;
  int _count = 0;
  double _sum = 0.0;

  _SlidingWindow(this.capacity) : _slots = List<double>.filled(capacity, 0.0);

  // Nayi reading daal kar instant sliding-window average return karta hai
  double push(double value) {
    if (_count == capacity) {
      _sum -= _slots[_index];
    } else {
      _count++;
    }
    _slots[_index] = value;
    _sum += value;
    _index = (_index + 1) % capacity;
    return _sum / _count;
  }

  // Simulator slider ya mic-off reset par purani window ko ek value par seed karta hai
  void seed(double value) {
    _slots.fillRange(0, capacity, value);
    _index = 0;
    _count = capacity;
    _sum = value * capacity;
  }
}

// Raw SensorSnapshot ko sliding-window smoothing + hysteresis ke sath ClassifiedContext me badalta hai
class ContextClassifier {
  // Hysteresis memory: pichhli classified states yaad rakhta hai taaki threshold border par flicker na ho
  // O(1) 5-sample smoothing windows (motion aur noise jitter hatane ke liye)
  final _SlidingWindow _motionWindow = _SlidingWindow(5);
  final _SlidingWindow _noiseWindow = _SlidingWindow(5);

  // Hysteresis aur debounce state memory taaki threshold borders par policies flicker na karein
  PowerState _lastPower = PowerState.healthy;
  MotionState _lastMotion = MotionState.still;
  NoiseState _lastNoise = NoiseState.normal;
  NoiseState _pendingNoise = NoiseState.normal;
  int _noiseConfirmCount = 0;
  int _shakeHoldTicks = 0;
  int? _screamStartMs;
  bool _wasSimulated = false;

  // Raw snapshot ko classify karta hai (isSimulated=true par demo sliders 0ms instant respond karte hain)
  ClassifiedContext classify(
    SensorSnapshot snapshot, {
    bool isSimulated = false,
  }) {
    // Stage Simulator off hote hi synthetic window memory turant flush karo
    if (_wasSimulated && !isSimulated) {
      _motionWindow.seed(snapshot.motion.magnitudeMs2);
      _noiseWindow.seed(snapshot.noise.decibels);
      _lastMotion = MotionState.still;
      _lastNoise = NoiseState.normal;
      _pendingNoise = NoiseState.normal;
      _noiseConfirmCount = 0;
      _shakeHoldTicks = 0;
      _screamStartMs = null;
    }
    _wasSimulated = isSimulated;

    final power = _classifyPower(snapshot.power);
    final network = _classifyNetwork(snapshot.network);

    final motion = _classifyMotion(snapshot.motion, isSimulated: isSimulated);
    final noise = _classifyNoise(snapshot.noise, isSimulated: isSimulated);
    final sustainedScream = _classifySustainedScream(
      snapshot.noise,
      snapshot.timestampMs,
      isSimulated: isSimulated,
    );

    return ClassifiedContext(
      motion: motion,
      noise: noise,
      power: power,
      network: network,
      sustainedScream: sustainedScream,
      isSimulated: isSimulated,
    );
  }

  // Power classifier with hysteresis: critical <=15% (exit >=18%), low <=30% (exit >=33%)
  PowerState _classifyPower(PowerData power) {
    // Charger lagte hi turant charging state active (no delay)
    if (power.isCharging) {
      _lastPower = PowerState.charging;
      return _lastPower;
    }

    final pct = power.batteryPercent;
    if (pct <= 15 || (_lastPower == PowerState.critical && pct < 18)) {
      _lastPower = PowerState.critical;
    } else if (pct <= 30 || (_lastPower == PowerState.low && pct < 33)) {
      _lastPower = PowerState.low;
    } else {
      _lastPower = PowerState.healthy;
    }
    return _lastPower;
  }

  // Network classifier: offline -> weak/unvalidated -> metered cellular -> fast Wi-Fi
  NetworkState _classifyNetwork(NetworkData net) {
    if (!net.isConnected || net.transport == 'offline') {
      return NetworkState.offline;
    }
    if (net.isWeakSignal || !net.isValidated) {
      return NetworkState.weak;
    }
    if (net.isMetered || net.transport == 'cellular') {
      return NetworkState.meteredCellular;
    }
    return NetworkState.fastWifi;
  }

  // Motion classifier with O(1) sliding window + hysteresis + severe crash/impact (>=26 m/s^2)
  MotionState _classifyMotion(MotionData motion, {required bool isSimulated}) {
    // Simulator sliders par smoothing bypass karke 0ms instant feedback dikhao
    if (isSimulated) {
      final simVal = motion.peakWindowMs2;
      _motionWindow.seed(simVal);
      if (simVal >= 26.0) {
        _lastMotion = MotionState.severeImpact;
      } else if (simVal >= 12.5) {
        _lastMotion = MotionState.violentShake;
      } else if (simVal >= 1.2) {
        _lastMotion = MotionState.walking;
      } else {
        _lastMotion = MotionState.still;
      }
      _shakeHoldTicks = 0;
      return _lastMotion;
    }

    final smoothedMag = _motionWindow.push(motion.magnitudeMs2);
    final peak = motion.peakWindowMs2;

    // Severe Impact (~2.65g+ crash, hard fall, snatch) par zero delay SOS detection
    if (peak >= 26.0 || smoothedMag >= 24.0) {
      _lastMotion = MotionState.severeImpact;
      _shakeHoldTicks = 3;
      return _lastMotion;
    }

    // Violent shake (>=12.5 m/s^2) par 0ms trigger + 2-tick hold
    if (peak >= 12.5 || smoothedMag >= 11.5) {
      _lastMotion = MotionState.violentShake;
      _shakeHoldTicks = 2;
      return _lastMotion;
    }
    if ((_lastMotion == MotionState.violentShake ||
            _lastMotion == MotionState.severeImpact) &&
        (_shakeHoldTicks > 0 || peak >= 9.0)) {
      if (_shakeHoldTicks > 0) _shakeHoldTicks--;
      _lastMotion = MotionState.violentShake;
      return _lastMotion;
    }

    // Walking hysteresis: >=1.2 m/s^2 (ya peak >=2.3) par enter, <0.7 & <1.4 par exit
    if (smoothedMag >= 1.2 || peak >= 2.3) {
      _lastMotion = MotionState.walking;
    } else if (_lastMotion == MotionState.walking &&
        (smoothedMag >= 0.7 || peak >= 1.4)) {
      _lastMotion = MotionState.walking;
    } else {
      _lastMotion = MotionState.still;
    }
    return _lastMotion;
  }

  // Noise classifier with O(1) sliding window + asymmetric hysteresis + 2-tick debounce
  NoiseState _classifyNoise(NoiseData noise, {required bool isSimulated}) {
    // Agar real mic off/permission missing hai toh kabhi false "quiet" trigger na karo
    if (!isSimulated && !noise.isActive) {
      _noiseWindow.seed(42.0);
      _lastNoise = NoiseState.normal;
      _pendingNoise = NoiseState.normal;
      _noiseConfirmCount = 0;
      return _lastNoise;
    }

    // Demo sliders par exact threshold bina kisi delay ke apply karo
    if (isSimulated) {
      final db = noise.decibels;
      _noiseWindow.seed(db);
      final peak = noise.peakDecibels;
      if (peak > 85.0 || db > 85.0) {
        _lastNoise = NoiseState.screamSpike;
      } else if (db > 75.0) {
        _lastNoise = NoiseState.noisy;
      } else if (db < 38.0) {
        _lastNoise = NoiseState.quiet;
      } else {
        _lastNoise = NoiseState.normal;
      }
      _pendingNoise = _lastNoise;
      _noiseConfirmCount = 0;
      return _lastNoise;
    }

    final smoothedDb = _noiseWindow.push(noise.decibels);
    final peakDb = noise.peakDecibels;

    // Scream spike (>85 dB) par zero debounce delay: turant emergency pakdo
    if (peakDb > 85.0 ||
        smoothedDb > 85.0 ||
        (_lastNoise == NoiseState.screamSpike && peakDb > 81.0)) {
      _lastNoise = NoiseState.screamSpike;
      _pendingNoise = NoiseState.screamSpike;
      _noiseConfirmCount = 0;
      return _lastNoise;
    }

    // Hysteresis deadbands: Noisy (>75 enter, <=71 exit) | Quiet (<38 enter, >=41 exit)
    final NoiseState candidate;
    if (smoothedDb > 75.0 ||
        (_lastNoise == NoiseState.noisy && smoothedDb > 71.0)) {
      candidate = NoiseState.noisy;
    } else if (smoothedDb < 38.0 ||
        (_lastNoise == NoiseState.quiet && smoothedDb < 41.0)) {
      candidate = NoiseState.quiet;
    } else {
      candidate = NoiseState.normal;
    }

    // 2-sample debounce: ek chhoti khansi ya door knock par policy na badle
    if (candidate == _lastNoise) {
      _pendingNoise = candidate;
      _noiseConfirmCount = 0;
    } else if (candidate == _pendingNoise) {
      _noiseConfirmCount++;
      if (_noiseConfirmCount >= 2) {
        _lastNoise = candidate;
        _noiseConfirmCount = 0;
      }
    } else {
      _pendingNoise = candidate;
      _noiseConfirmCount = 1;
    }
    return _lastNoise;
  }

  // Sustained scream detector: 1.5s+ loud distress (>=82.5 dB / >=85 peak) rejects brief claps
  bool _classifySustainedScream(
    NoiseData noise,
    int timestampMs, {
    required bool isSimulated,
  }) {
    if (isSimulated) {
      _screamStartMs = null;
      return noise.decibels >= 86.0 || noise.peakDecibels >= 86.0;
    }
    if (!noise.isActive) {
      _screamStartMs = null;
      return false;
    }

    final nowMs =
        timestampMs > 0 ? timestampMs : DateTime.now().millisecondsSinceEpoch;
    if (noise.decibels >= 82.5 || noise.peakDecibels >= 85.0) {
      _screamStartMs ??= nowMs;
      return (nowMs - _screamStartMs!) >= 1500;
    }
    if (noise.decibels < 76.0 && noise.peakDecibels < 80.0) {
      _screamStartMs = null;
      return false;
    }
    return _screamStartMs != null && (nowMs - _screamStartMs!) >= 1500;
  }
}
