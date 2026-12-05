// Raw sensor readings se classify hone wale human-readable Context States aur Policy Modes

// Motion classification states (accelerometer / linear acceleration se)
enum MotionState {
  still('Still'),
  walking('Walking'),
  violentShake('Violent Shake'),
  severeImpact('Severe Impact');

  final String label;
  const MotionState(this.label);
}

// Ambient noise classification states (<38dB quiet, >75dB noisy, >85dB scream)
enum NoiseState {
  quiet('Quiet (<38 dB)'),
  normal('Normal'),
  noisy('Noisy (>75 dB)'),
  screamSpike('Scream Spike (>85 dB)');

  final String label;
  const NoiseState(this.label);
}

// Battery & power classification states (critical <=15%, low <=30%, healthy, charging)
enum PowerState {
  healthy('Healthy'),
  low('Low'),
  critical('Critical (<=15%)'),
  charging('Charging');

  final String label;
  const PowerState(this.label);
}

// Network quality classification states (Wi-Fi vs Metered vs Weak vs Offline)
enum NetworkState {
  fastWifi('Fast Wi-Fi'),
  meteredCellular('Metered Cellular'),
  weak('Weak Signal'),
  offline('Offline');

  final String label;
  const NetworkState(this.label);
}

// Priority 1 se 5 tak ContextOS ke 5 Execution Policies (1 = Highest Priority)
enum PolicyMode {
  distressStealthSos(1, 'DISTRESS_STEALTH_SOS', 'Distress Stealth SOS'),
  survivalEco(2, 'SURVIVAL_ECO', 'Survival Eco'),
  commuteNoisy(3, 'COMMUTE_NOISY', 'Commute Noisy'),
  quietDiscreet(4, 'QUIET_DISCREET', 'Quiet Discreet'),
  balanced(5, 'BALANCED', 'Balanced');

  final int priority;
  final String codeName;
  final String displayName;
  const PolicyMode(this.priority, this.codeName, this.displayName);
}

// Sliding-window + hysteresis classifier ka final combined output object
class ClassifiedContext {
  final MotionState motion;
  final NoiseState noise;
  final PowerState power;
  final NetworkState network;
  final bool sustainedScream;
  final bool isSimulated;

  const ClassifiedContext({
    this.motion = MotionState.still,
    this.noise = NoiseState.normal,
    this.power = PowerState.healthy,
    this.network = NetworkState.offline,
    this.sustainedScream = false,
    this.isSimulated = false,
  });

  // Value equality: ValueNotifier tabhi UI rebuild karega jab koi context sach me badle
  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ClassifiedContext &&
            motion == other.motion &&
            noise == other.noise &&
            power == other.power &&
            network == other.network &&
            sustainedScream == other.sustainedScream &&
            isSimulated == other.isSimulated;
  }

  @override
  int get hashCode =>
      Object.hash(motion, noise, power, network, sustainedScream, isSimulated);
}

// Dart se Kotlin native hardware ko wapas bheja jaane wala 2-way feedback config packet
class AdaptiveConfig {
  final bool
  lowPowerSensors; // true => SENSOR_DELAY_NORMAL (5Hz Eco), false => UI (60Hz)
  final bool noiseLowPower; // true => 480ms duty cycle, false => 180ms
  final String gpsMode; // "high", "balanced", "eco", ya "off"
  final int tickerIntervalMs; // 1000ms (normal/SOS) ya 2500ms (Eco)

  const AdaptiveConfig({
    this.lowPowerSensors = false,
    this.noiseLowPower = false,
    this.gpsMode = 'balanced',
    this.tickerIntervalMs = 1000,
  });

  // Kotlin ContextBridgeManager.updateAdaptiveConfig ke exact matching keys banata hai
  Map<String, dynamic> toMap() {
    return {
      'lowPowerSensors': lowPowerSensors,
      'noiseLowPower': noiseLowPower,
      'gpsMode': gpsMode,
      'tickerIntervalMs': tickerIntervalMs,
    };
  }

  // Duplicate MethodChannel calls rokne ke liye value equality check
  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AdaptiveConfig &&
            lowPowerSensors == other.lowPowerSensors &&
            noiseLowPower == other.noiseLowPower &&
            gpsMode == other.gpsMode &&
            tickerIntervalMs == other.tickerIntervalMs;
  }

  @override
  int get hashCode =>
      Object.hash(lowPowerSensors, noiseLowPower, gpsMode, tickerIntervalMs);
}

// Active Context se generate hone wali complete OS Execution Policy + UI/Resource rules
class ExecutionPolicy {
  final PolicyMode mode;
  final String reason;
  final List<String> activeRules;
  final bool oledBlackTheme;
  final bool stealthBlackScreen;
  final bool pauseAnimations;
  final bool deferHeavyUploads;
  final bool muteAudioAlerts;
  final String hapticPattern; // "sos", "commute", "quiet", ya "none"
  final AdaptiveConfig hardwareConfig;

  const ExecutionPolicy({
    required this.mode,
    required this.reason,
    required this.activeRules,
    required this.oledBlackTheme,
    required this.stealthBlackScreen,
    required this.pauseAnimations,
    required this.deferHeavyUploads,
    required this.muteAudioAlerts,
    required this.hapticPattern,
    required this.hardwareConfig,
  });

  // Har PolicyMode ke liye ek single preset table (duplicate if/else logic ke bina)
  static const Map<PolicyMode, ExecutionPolicy> _presets = {
    PolicyMode.distressStealthSos: ExecutionPolicy(
      mode: PolicyMode.distressStealthSos,
      reason: 'Violent shake + Scream (>85 dB) ya manual panic trigger',
      activeRules: [
        'Stealth Dim Black screen (screen glare off)',
        'Max GPS accuracy (2s high-frequency tracking)',
        'Non-essential background sync killed',
        '5s haptic cancel countdown -> Guardian GPS Message + Live Alert',
      ],
      oledBlackTheme: true,
      stealthBlackScreen: true,
      pauseAnimations: true,
      deferHeavyUploads: true,
      muteAudioAlerts: true,
      hapticPattern: 'sos',
      hardwareConfig: AdaptiveConfig(
        lowPowerSensors: false,
        noiseLowPower: false,
        gpsMode: 'high',
        tickerIntervalMs: 1000,
      ),
    ),
    PolicyMode.survivalEco: ExecutionPolicy(
      mode: PolicyMode.survivalEco,
      reason: 'Low battery (<=15%) ya Weak/Offline network detected',
      activeRules: [
        'True-Black OLED Theme activated (pixel power save)',
        'Live UI animations paused to cut GPU/CPU draw',
        'Heavy uploads deferred to Smart Sync Queue',
        'Kotlin sensors slowed (SENSOR_DELAY_NORMAL + 2.5s ticker)',
      ],
      oledBlackTheme: true,
      stealthBlackScreen: false,
      pauseAnimations: true,
      deferHeavyUploads: true,
      muteAudioAlerts: false,
      hapticPattern: 'quiet',
      hardwareConfig: AdaptiveConfig(
        lowPowerSensors: true,
        noiseLowPower: true,
        gpsMode: 'eco',
        tickerIntervalMs: 2500,
      ),
    ),
    PolicyMode.commuteNoisy: ExecutionPolicy(
      mode: PolicyMode.commuteNoisy,
      reason: 'Walking motion + noisy surroundings (>75 dB)',
      activeRules: [
        'Audio alerts muted (noisy street/transit)',
        'Strong triple-pulse haptic alerts enabled',
        'High-contrast glanceable alert UI',
        'Balanced network/GPS polling',
      ],
      oledBlackTheme: false,
      stealthBlackScreen: false,
      pauseAnimations: false,
      deferHeavyUploads: false,
      muteAudioAlerts: true,
      hapticPattern: 'commute',
      hardwareConfig: AdaptiveConfig(
        lowPowerSensors: false,
        noiseLowPower: false,
        gpsMode: 'balanced',
        tickerIntervalMs: 1000,
      ),
    ),
    PolicyMode.quietDiscreet: ExecutionPolicy(
      mode: PolicyMode.quietDiscreet,
      reason: 'Phone still + quiet room (<38 dB)',
      activeRules: [
        'Audio alerts silenced for library/meeting',
        'Gentle double-tap haptic for urgent alerts only',
        'Passive eco GPS polling (0 extra radio wakeups)',
      ],
      oledBlackTheme: false,
      stealthBlackScreen: false,
      pauseAnimations: false,
      deferHeavyUploads: false,
      muteAudioAlerts: true,
      hapticPattern: 'quiet',
      hardwareConfig: AdaptiveConfig(
        lowPowerSensors: false,
        noiseLowPower: false,
        gpsMode: 'eco',
        tickerIntervalMs: 1200,
      ),
    ),
    PolicyMode.balanced: ExecutionPolicy(
      mode: PolicyMode.balanced,
      reason: 'Healthy power, stable network & normal environment',
      activeRules: [
        'Full rich adaptive UI & smooth animations',
        'Normal 60Hz UI sensor sampling rate',
        'Instant background upload sync active',
      ],
      oledBlackTheme: false,
      stealthBlackScreen: false,
      pauseAnimations: false,
      deferHeavyUploads: false,
      muteAudioAlerts: false,
      hapticPattern: 'quiet',
      hardwareConfig: AdaptiveConfig(
        lowPowerSensors: false,
        noiseLowPower: false,
        gpsMode: 'balanced',
        tickerIntervalMs: 1000,
      ),
    ),
  };

  // O(1) lookup se active policy deta hai (optional live reason override ke sath)
  factory ExecutionPolicy.forMode(PolicyMode mode, {String? reason}) {
    final base = _presets[mode]!;
    if (reason == null || reason == base.reason) return base;
    return ExecutionPolicy(
      mode: base.mode,
      reason: reason,
      activeRules: base.activeRules,
      oledBlackTheme: base.oledBlackTheme,
      stealthBlackScreen: base.stealthBlackScreen,
      pauseAnimations: base.pauseAnimations,
      deferHeavyUploads: base.deferHeavyUploads,
      muteAudioAlerts: base.muteAudioAlerts,
      hapticPattern: base.hapticPattern,
      hardwareConfig: base.hardwareConfig,
    );
  }

  // ValueNotifier sirf tab UI/Theme rebuild kare jab mode ya reason sach me badle
  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ExecutionPolicy && mode == other.mode && reason == other.reason;
  }

  @override
  int get hashCode => Object.hash(mode, reason);
}
