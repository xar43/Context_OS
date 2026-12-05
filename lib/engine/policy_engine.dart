import '../models/context_models.dart';
import '../models/sensor_snapshot.dart';

// Tab 3 (Policy & Simulator) ke Stage Demo Override Sliders ka data store karta hai
class SimulationOverrides {
  final bool enabled;
  final int? batteryPercent;
  final bool? isCharging;
  final double? noiseDb;
  final double? shakeMs2;
  final String? networkPreset; // 'wifi', 'cellular', 'weak', 'offline'

  const SimulationOverrides({
    this.enabled = false,
    this.batteryPercent,
    this.isCharging,
    this.noiseDb,
    this.shakeMs2,
    this.networkPreset,
  });

  // Real hardware SensorSnapshot par sirf active simulator overrides apply karta hai
  SensorSnapshot applyTo(SensorSnapshot raw) {
    if (!enabled) return raw;

    final nextPower = raw.power.copyWith(
      batteryPercent: batteryPercent,
      isCharging: isCharging,
    );

    // Simulated dB ke sath isActive=true karte hain taaki quiet/noisy/scream test ho sake
    final nextNoise = noiseDb != null
        ? raw.noise.copyWith(
            decibels: noiseDb,
            peakDecibels: noiseDb,
            isActive: true,
            status: 'simulated',
          )
        : raw.noise;

    final nextMotion = shakeMs2 != null
        ? raw.motion.copyWith(magnitudeMs2: shakeMs2, peakWindowMs2: shakeMs2)
        : raw.motion;

    // Network preset ke hisaab se synthetic NetworkData swap karta hai (null par real network rakhta hai)
    final nextNetwork = switch (networkPreset) {
      'wifi' => const NetworkData(
        transport: 'wifi',
        isConnected: true,
        isValidated: true,
        isMetered: false,
        downstreamKbps: 50000,
        isWeakSignal: false,
        rssiDbm: -52,
      ),
      'cellular' => const NetworkData(
        transport: 'cellular',
        isConnected: true,
        isValidated: true,
        isMetered: true,
        downstreamKbps: 18000,
        isWeakSignal: false,
      ),
      'weak' => const NetworkData(
        transport: 'wifi',
        isConnected: true,
        isValidated: false,
        isMetered: false,
        downstreamKbps: 420,
        isWeakSignal: true,
        rssiDbm: -86,
      ),
      'offline' => const NetworkData(
        transport: 'offline',
        isConnected: false,
        isValidated: false,
        isMetered: false,
        downstreamKbps: 0,
        isWeakSignal: true,
      ),
      _ => raw.network,
    };

    return raw.copyWith(
      power: nextPower,
      noise: nextNoise,
      motion: nextMotion,
      network: nextNetwork,
    );
  }

  SimulationOverrides copyWith({
    bool? enabled,
    int? batteryPercent,
    bool? isCharging,
    double? noiseDb,
    double? shakeMs2,
    String? networkPreset,
    bool clearNetwork = false,
  }) {
    return SimulationOverrides(
      enabled: enabled ?? this.enabled,
      batteryPercent: batteryPercent ?? this.batteryPercent,
      isCharging: isCharging ?? this.isCharging,
      noiseDb: noiseDb ?? this.noiseDb,
      shakeMs2: shakeMs2 ?? this.shakeMs2,
      networkPreset: clearNetwork
          ? null
          : (networkPreset ?? this.networkPreset),
    );
  }
}

// Tab 3 Priority Inspector ke liye har ek rule ka match & winner status store karta hai
class PolicyRuleStatus {
  final PolicyMode mode;
  final String triggerRule;
  final bool matched;
  final bool isWinner;
  final String detail;

  const PolicyRuleStatus({
    required this.mode,
    required this.triggerRule,
    required this.matched,
    required this.isWinner,
    required this.detail,
  });
}

// Priority 1 se 5 conflict resolver: multiple rules match hone par highest priority policy chunta hai
class PolicyEngine {
  const PolicyEngine();

  // DRY shared detector for real-world hardware auto-SOS triggers
  String? _autoDistressReason(
    ClassifiedContext context,
    SensorSnapshot snapshot, {
    required bool autoSosEnabled,
  }) {
    if (!autoSosEnabled) return null;
    if (context.motion == MotionState.severeImpact) {
      return 'Severe Impact / Crash / Snatch (${snapshot.motion.peakWindowMs2.toStringAsFixed(1)} m/s² >= 26)';
    }
    if (context.motion == MotionState.violentShake &&
        context.noise == NoiseState.screamSpike) {
      return 'Violent struggle (${snapshot.motion.peakWindowMs2.toStringAsFixed(1)} m/s²) + Scream (${snapshot.noise.peakDecibels.toStringAsFixed(0)} dB)';
    }
    if (context.sustainedScream) {
      return 'Sustained Scream (${snapshot.noise.decibels.toStringAsFixed(0)} dB for 1.5s+)';
    }
    return null;
  }

  // ClassifiedContext se final ExecutionPolicy resolve karta hai (1 > 2 > 3 > 4 > 5)
  ExecutionPolicy resolve(
    ClassifiedContext context,
    SensorSnapshot snapshot, {
    bool manualPanicActive = false,
    bool autoSosEnabled = true,
    bool forceBaselineMode = false,
  }) {
    // Tab 4 Benchmark Lab ke 15s Baseline phase me unthrottled Balanced reference mode chalate hain
    if (forceBaselineMode) {
      return ExecutionPolicy.forMode(
        PolicyMode.balanced,
        reason: 'Benchmark Baseline Mode (Unthrottled 60Hz reference)',
      );
    }

    // Priority 1: Severe Impact / Sustained Scream / Shake+Scream / Manual SOS
    final autoReason = _autoDistressReason(
      context,
      snapshot,
      autoSosEnabled: autoSosEnabled,
    );
    if (manualPanicActive || autoReason != null) {
      return ExecutionPolicy.forMode(
        PolicyMode.distressStealthSos,
        reason: manualPanicActive
            ? 'Manual Distress SOS Panic triggered'
            : autoReason,
      );
    }

    // Priority 2: Survival Eco (<=15% critical battery ya weak/offline network)
    final criticalPower = context.power == PowerState.critical;
    final badNetwork =
        context.network == NetworkState.weak ||
        context.network == NetworkState.offline;
    if (criticalPower || badNetwork) {
      final reasons = <String>[];
      if (criticalPower) {
        reasons.add(
          'Battery critical (${snapshot.power.batteryPercent}% <= 15%)',
        );
      }
      if (badNetwork) {
        reasons.add('Network ${context.network.label}');
      }
      return ExecutionPolicy.forMode(
        PolicyMode.survivalEco,
        reason: reasons.join(' + '),
      );
    }

    // Priority 3: Commute Noisy (Walking + >75 dB)
    if (context.motion == MotionState.walking &&
        (context.noise == NoiseState.noisy ||
            context.noise == NoiseState.screamSpike)) {
      return ExecutionPolicy.forMode(
        PolicyMode.commuteNoisy,
        reason:
            'Walking + Loud noise (${snapshot.noise.decibels.toStringAsFixed(0)} dB)',
      );
    }

    // Priority 4: Quiet Discreet (Still + <38 dB)
    if (context.motion == MotionState.still &&
        context.noise == NoiseState.quiet) {
      return ExecutionPolicy.forMode(
        PolicyMode.quietDiscreet,
        reason:
            'Still + Quiet environment (${snapshot.noise.decibels.toStringAsFixed(0)} dB)',
      );
    }

    // Priority 5: Default Balanced
    return ExecutionPolicy.forMode(PolicyMode.balanced);
  }

  // Tab 3 Priority Inspector ke liye saare 5 rules ka live status (Winner vs Overridden) deta hai
  List<PolicyRuleStatus> inspectAllRules(
    ClassifiedContext context,
    SensorSnapshot snapshot, {
    bool manualPanicActive = false,
    bool autoSosEnabled = true,
  }) {
    final autoReason = _autoDistressReason(
      context,
      snapshot,
      autoSosEnabled: autoSosEnabled,
    );
    final criticalPower = context.power == PowerState.critical;
    final badNetwork =
        context.network == NetworkState.weak ||
        context.network == NetworkState.offline;
    final commuteMatch =
        context.motion == MotionState.walking &&
        (context.noise == NoiseState.noisy ||
            context.noise == NoiseState.screamSpike);
    final quietMatch =
        context.motion == MotionState.still &&
        context.noise == NoiseState.quiet;

    // Ek single table me 5 priority rules loop karte hain (zero duplicate code!)
    final specs = <({PolicyMode mode, String rule, bool matched, String detail})>[
      (
        mode: PolicyMode.distressStealthSos,
        rule: 'Impact >=26 m/s², Sustained Scream, Shake+Scream, or Manual',
        matched: manualPanicActive || autoReason != null,
        detail: manualPanicActive
            ? 'Manual Panic Active'
            : (autoReason ??
                  'Motion: ${context.motion.label} | Peak: ${snapshot.noise.peakDecibels.toStringAsFixed(0)} dB${autoSosEnabled ? "" : " (Guard off)"}'),
      ),
      (
        mode: PolicyMode.survivalEco,
        rule: 'Battery <= 15% OR Network Weak/Offline',
        matched: criticalPower || badNetwork,
        detail:
            'Battery: ${snapshot.power.batteryPercent}% | Net: ${context.network.label}',
      ),
      (
        mode: PolicyMode.commuteNoisy,
        rule: 'Walking + Loud Noise (>75 dB)',
        matched: commuteMatch,
        detail:
            'Motion: ${context.motion.label} | Noise: ${snapshot.noise.decibels.toStringAsFixed(0)} dB',
      ),
      (
        mode: PolicyMode.quietDiscreet,
        rule: 'Still + Quiet (<38 dB)',
        matched: quietMatch,
        detail:
            'Motion: ${context.motion.label} | Noise: ${snapshot.noise.decibels.toStringAsFixed(0)} dB',
      ),
      (
        mode: PolicyMode.balanced,
        rule: 'Default Fallback (Healthy & Normal)',
        matched: true,
        detail: 'Always ready as default policy',
      ),
    ];

    // Pehli matching rule jeet jati hai; baaki matching rules "Overridden" dikhengi
    var winnerFound = false;
    final results = <PolicyRuleStatus>[];
    for (final spec in specs) {
      final winner = spec.matched && !winnerFound;
      if (winner) winnerFound = true;
      results.add(
        PolicyRuleStatus(
          mode: spec.mode,
          triggerRule: spec.rule,
          matched: spec.matched,
          isWinner: winner,
          detail: spec.detail,
        ),
      );
    }
    return results;
  }
}
