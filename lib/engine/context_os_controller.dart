import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/context_models.dart';
import '../models/sensor_snapshot.dart';
import '../services/native_context_service.dart';
import 'benchmark_runner.dart';
import 'context_classifier.dart';
import 'policy_engine.dart';
import 'smart_sync_queue.dart';
import 'sos_controller.dart';

// Saare engines aur Kotlin bridge ko jodne wala central coordinator (ValueNotifier minimal rebuilds ke sath)
class ContextOsController {
  final NativeContextService native = NativeContextService();
  final ContextClassifier _classifier = ContextClassifier();
  final PolicyEngine policyEngine = const PolicyEngine();
  final SmartSyncQueue syncQueue = SmartSyncQueue();
  late final SosController sosController = SosController(native);
  final BenchmarkRunner benchmarkRunner = BenchmarkRunner();

  // Granular ValueNotifiers: sirf wahi widget rebuild hota hai jiska data badla ho
  final ValueNotifier<SensorSnapshot> snapshotNotifier = ValueNotifier(
    const SensorSnapshot(),
  );
  final ValueNotifier<SensorSnapshot> rawSnapshotNotifier = ValueNotifier(
    const SensorSnapshot(),
  );
  final ValueNotifier<ClassifiedContext> contextNotifier = ValueNotifier(
    const ClassifiedContext(),
  );
  final ValueNotifier<ExecutionPolicy> policyNotifier = ValueNotifier(
    ExecutionPolicy.forMode(PolicyMode.balanced),
  );
  final ValueNotifier<SimulationOverrides> simulationNotifier = ValueNotifier(
    const SimulationOverrides(),
  );

  // Tab 1 live waveform charts ke liye max 24 points ki bounded histories
  final ValueNotifier<List<double>> maHistoryNotifier = ValueNotifier(const []);
  final ValueNotifier<List<double>> noiseHistoryNotifier = ValueNotifier(
    const [],
  );
  final ValueNotifier<List<double>> motionHistoryNotifier = ValueNotifier(
    const [],
  );
  // Notification/Haptic tester (Tab 2) ka live result status message
  final ValueNotifier<String?> alertFeedbackNotifier = ValueNotifier(null);
  // Severe Impact (>=26 m/s^2) aur Sustained Scream (>=1.5s) Auto-SOS guard toggle
  final ValueNotifier<bool> autoSosEnabledNotifier = ValueNotifier(true);
  // Background Foreground Service protection toggle (Android 14+ SpecialUse/Mic/Location FGS)
  final ValueNotifier<bool> backgroundGuardEnabledNotifier = ValueNotifier(true);
  // Pending deep-link screen triggered by tapping Acoustic / Motion tiles in Home Screen Widget
  final ValueNotifier<String?> pendingWidgetScreenNotifier = ValueNotifier(null);

  StreamSubscription<SensorSnapshot>? _streamSub;
  bool _initialized = false;

  // Startup par saved queue/SOS logs load karta hai aur Kotlin EventChannel stream start karta hai
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    sosController.addListener(_syncBackgroundState);
    await Future.wait([
      syncQueue.load(),
      sosController.load(),
      refreshBackgroundGuardStatus(),
    ]);

    // Stream ke pehle event se pehle hi initial hardware snapshot turant load karo
    final initial = await native.getSnapshot();
    _evaluatePipeline(initial);
    _syncBackgroundState();
    await consumeAndHandleWidgetAction();

    _streamSub = native.snapshotStream.listen(_evaluatePipeline);
  }

  // Har sensor tick par poora pipeline: Override -> Classify -> Policy -> Kotlin Feedback -> Actions
  void _evaluatePipeline(SensorSnapshot rawSnap) {
    rawSnapshotNotifier.value = rawSnap;

    // 1) Agar Stage Demo Sliders ON hain toh synthetic override apply karo
    final sim = simulationNotifier.value;
    final effectiveSnap = sim.applyTo(rawSnap);
    snapshotNotifier.value = effectiveSnap;

    // 2) Latest real GPS coordinates SOS controller me sync rakho
    sosController.updateLatestCoordinates(
      rawSnap.location.latitude,
      rawSnap.location.longitude,
    );

    // 3) Sliding-window + hysteresis se raw numbers ko Context States me badlo
    final classified = _classifier.classify(
      effectiveSnap,
      isSimulated: sim.enabled,
    );
    contextNotifier.value = classified;

    // 4) Benchmark Phase B me real SURVIVAL_ECO verify karo, warna normal priority resolver chalao
    final policy = benchmarkRunner.phase == BenchmarkPhase.adaptivePolicy
        ? ExecutionPolicy.forMode(
            PolicyMode.survivalEco,
            reason: 'Benchmark ContextOS Eco Phase (Real Hardware Throttling)',
          )
        : policyEngine.resolve(
            classified,
            effectiveSnap,
            manualPanicActive: sosController.isDistressRunning,
            autoSosEnabled: autoSosEnabledNotifier.value,
            forceBaselineMode: benchmarkRunner.phase == BenchmarkPhase.baseline,
          );
    policyNotifier.value = policy;

    // 5) Closed-loop Kotlin feedback (deduplicated inside NativeContextService)
    native.updateAdaptiveConfig(policy.hardwareConfig);
    _syncBackgroundState();

    // 6) Auto-actions: Wi-Fi+Charging par queue flush aur automatic Distress SOS 5s guard
    syncQueue.checkAutoFlush(classified, policy);
    if (policy.mode == PolicyMode.distressStealthSos &&
        !sosController.isDistressRunning &&
        !benchmarkRunner.isRunning) {
      sosController.startCountdown(reason: policy.reason, isManual: false);
    }

    // 7) Live Tab 1 waveforms update karo
    _appendPoint(maHistoryNotifier, effectiveSnap.power.currentMa);
    _appendPoint(noiseHistoryNotifier, effectiveSnap.noise.decibels);
    _appendPoint(motionHistoryNotifier, effectiveSnap.motion.magnitudeMs2);
  }

  // DRY helper: waveform lists ko 24 points par capped rakhta hai
  void _appendPoint(ValueNotifier<List<double>> notifier, double value) {
    final prev = notifier.value;
    notifier.value = prev.length >= 24
        ? [...prev.sublist(1), value]
        : [...prev, value];
  }

  // Tab 3 Simulator sliders badalte hi 0ms lag me pipeline dubara evaluate karta hai
  void updateSimulation(SimulationOverrides next) {
    simulationNotifier.value = next;
    _evaluatePipeline(rawSnapshotNotifier.value);
  }

  void resetSimulation() {
    updateSimulation(const SimulationOverrides());
  }

  void setAutoSosEnabled(bool enabled) {
    if (autoSosEnabledNotifier.value == enabled) return;
    autoSosEnabledNotifier.value = enabled;
    _evaluatePipeline(rawSnapshotNotifier.value);
    _syncBackgroundState();
  }

  /// Starts or stops the persistent Android Foreground Service for background protection.
  Future<void> setBackgroundGuardEnabled(bool enabled) async {
    backgroundGuardEnabledNotifier.value = enabled;
    await native.setBackgroundMonitoring(enabled);
    _syncBackgroundState();
  }

  Future<void> refreshBackgroundGuardStatus() async {
    final enabled = await native.getBackgroundMonitoringStatus();
    if (backgroundGuardEnabledNotifier.value != enabled) {
      backgroundGuardEnabledNotifier.value = enabled;
    }
  }

  /// Executes any pending SOS, Enable-Guard, or Screen route intent sent from the Home Screen Widget.
  Future<String?> consumeAndHandleWidgetAction() async {
    final action = await native.consumePendingWidgetAction();
    if (action == 'trigger_sos') {
      triggerManualSos();
    } else if (action == 'enable_guard') {
      await setBackgroundGuardEnabled(true);
    } else if (action == 'open_acoustic' || action == 'open_motion') {
      pendingWidgetScreenNotifier.value = action;
    }
    return action;
  }

  void _syncBackgroundState() {
    native.syncBackgroundSosConfig(
      phone: sosController.guardianContact,
      ntfyTopic: sosController.ntfyTopic,
      webhookUrl: sosController.webhookUrl,
      autoSosEnabled: autoSosEnabledNotifier.value,
      modeLabel: policyNotifier.value.mode.displayName,
    );
  }

  // Tab 2 ya Top Bar se Manual Panic SOS trigger karta hai
  void triggerManualSos() {
    sosController.startCountdown(
      reason: 'Manual Women Safety SOS Shield triggered',
      isManual: true,
    );
    _evaluatePipeline(rawSnapshotNotifier.value);
  }

  // Tab 2 Alert Tester: active policy ke hisaab se haptic bajata hai aur audio mute status batata hai
  Future<void> testAdaptiveAlert() async {
    final policy = policyNotifier.value;
    final vibrated = await native.triggerHaptic(policy.hapticPattern);
    final hapticStatus = vibrated
        ? '${policy.hapticPattern} haptic fired'
        : 'haptic simulated';
    final audioStatus = policy.muteAudioAlerts
        ? 'Audio MUTED'
        : 'Audio Chime ON';
    alertFeedbackNotifier.value =
        '${policy.mode.codeName}: $audioStatus + $hapticStatus';
  }

  // Tab 2 Smart Sync Queue me naya heavy workload item daalta hai
  Future<void> enqueueTestWorkload({
    String title = 'Telemetry & Media Batch',
    int sizeKb = 1024,
  }) async {
    await syncQueue.enqueueUpload(
      title: title,
      sizeKb: sizeKb,
      policy: policyNotifier.value,
    );
  }

  // Tab 4 Automated 30s A/B Benchmark (15s Baseline vs 15s ContextOS Eco) shuru karta hai
  void startBenchmark() {
    benchmarkRunner.start(
      getSnapshot: () => rawSnapshotNotifier.value,
      getDeferredBytes: () => syncQueue.totalBytesDeferred,
      onSwitchPhase: (_) async => _evaluatePipeline(rawSnapshotNotifier.value),
      onRunWorkloadUpload: (step) => syncQueue.enqueueUpload(
        title: 'Benchmark Payload #$step',
        sizeKb: 512,
        policy: policyNotifier.value,
      ),
    );
  }

  void cancelBenchmark() {
    benchmarkRunner.cancel(
      onReset: (_) async => _evaluatePipeline(rawSnapshotNotifier.value),
    );
  }

  // Native Mic + GPS popup dikhakar fresh hardware snapshot refresh karta hai
  Future<PermissionStatus> requestPermissions() async {
    final status = await native.requestRuntimePermissions();
    final fresh = await native.getSnapshot();
    _evaluatePipeline(fresh);
    return status;
  }

  // App close par saare streams, notifiers aur timers cleanly release karta hai (zero leak)
  void dispose() {
    sosController.removeListener(_syncBackgroundState);
    _streamSub?.cancel();
    syncQueue.dispose();
    sosController.dispose();
    benchmarkRunner.dispose();
    snapshotNotifier.dispose();
    rawSnapshotNotifier.dispose();
    contextNotifier.dispose();
    policyNotifier.dispose();
    simulationNotifier.dispose();
    maHistoryNotifier.dispose();
    noiseHistoryNotifier.dispose();
    motionHistoryNotifier.dispose();
    alertFeedbackNotifier.dispose();
    autoSosEnabledNotifier.dispose();
    backgroundGuardEnabledNotifier.dispose();
    pendingWidgetScreenNotifier.dispose();
  }
}
