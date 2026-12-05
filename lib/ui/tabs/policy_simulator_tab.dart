import 'package:flutter/material.dart';

import '../../engine/context_os_controller.dart';
import '../../engine/policy_engine.dart';
import '../../theme/context_theme.dart';

// Tab 3: Policy Conflict Inspector + Stage Demo Override Sliders & Presets
class PolicySimulatorTab extends StatelessWidget {
  final ContextOsController controller;

  const PolicySimulatorTab({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        _SimulatorPresetsCard(controller: controller),
        const SizedBox(height: 12),
        _PriorityInspectorCard(controller: controller),
        const SizedBox(height: 12),
        _OverrideSlidersCard(controller: controller),
      ],
    );
  }
}

class _SimulatorPresetsCard extends StatelessWidget {
  final ContextOsController controller;

  const _SimulatorPresetsCard({required this.controller});

  static const _presets = <({String label, SimulationOverrides overrides})>[
    (
      label: 'Balanced (P5)',
      overrides: SimulationOverrides(
        enabled: true,
        batteryPercent: 85,
        isCharging: false,
        noiseDb: 48,
        shakeMs2: 0.3,
        networkPreset: 'wifi',
      ),
    ),
    (
      label: 'Quiet (P4)',
      overrides: SimulationOverrides(
        enabled: true,
        batteryPercent: 80,
        isCharging: false,
        noiseDb: 30,
        shakeMs2: 0.1,
        networkPreset: 'wifi',
      ),
    ),
    (
      label: 'Commute (P3)',
      overrides: SimulationOverrides(
        enabled: true,
        batteryPercent: 72,
        isCharging: false,
        noiseDb: 80,
        shakeMs2: 2.6,
        networkPreset: 'cellular',
      ),
    ),
    (
      label: 'Eco (P2)',
      overrides: SimulationOverrides(
        enabled: true,
        batteryPercent: 10,
        isCharging: false,
        noiseDb: 52,
        shakeMs2: 0.2,
        networkPreset: 'weak',
      ),
    ),
    (
      label: 'SOS Conflict (P1>P2)',
      overrides: SimulationOverrides(
        enabled: true,
        batteryPercent: 10,
        isCharging: false,
        noiseDb: 90,
        shakeMs2: 15.0,
        networkPreset: 'weak',
      ),
    ),
    (
      label: 'Copy Accident Impact',
      overrides: SimulationOverrides(
        enabled: true,
        batteryPercent: 64,
        isCharging: false,
        noiseDb: 89,
        shakeMs2: 29.0,
        networkPreset: 'weak',
      ),
    ),
    (
      label: 'Phone Snatch + Run',
      overrides: SimulationOverrides(
        enabled: true,
        batteryPercent: 58,
        isCharging: false,
        noiseDb: 78,
        shakeMs2: 27.5,
        networkPreset: 'cellular',
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SimulationOverrides>(
      valueListenable: controller.simulationNotifier,
      builder: (context, sim, _) {
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'Stage Overrides',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    if (sim.enabled)
                      TextButton(
                        onPressed: controller.resetSimulation,
                        child: const Text('Reset'),
                      ),
                    Switch(
                      value: sim.enabled,
                      onChanged: (val) => controller.updateSimulation(
                        sim.copyWith(enabled: val),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  sim.enabled
                      ? 'Synthetic overrides active — tap Reset to return to real sensors'
                      : 'Live hardware active · Tap a preset or Copy Accident below to test safely',
                  style: const TextStyle(
                    fontSize: 12,
                    color: ContextTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in _presets)
                      ActionChip(
                        avatar: preset.label.startsWith('Copy') ||
                                preset.label.startsWith('Phone Snatch')
                            ? const Icon(
                                Icons.bolt_rounded,
                                size: 15,
                                color: ContextTheme.crimson,
                              )
                            : null,
                        onPressed: () =>
                            controller.updateSimulation(preset.overrides),
                        label: Text(preset.label),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PriorityInspectorCard extends StatelessWidget {
  final ContextOsController controller;

  const _PriorityInspectorCard({required this.controller});

  @override
  Widget build(BuildContext context) {
    final merged = Listenable.merge([
      controller.contextNotifier,
      controller.snapshotNotifier,
      controller.sosController,
      controller.autoSosEnabledNotifier,
    ]);

    return ListenableBuilder(
      listenable: merged,
      builder: (context, _) {
        final rules = controller.policyEngine.inspectAllRules(
          controller.contextNotifier.value,
          controller.snapshotNotifier.value,
          manualPanicActive: controller.sosController.isDistressRunning,
          autoSosEnabled: controller.autoSosEnabledNotifier.value,
        );

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Priority Rules',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                for (var i = 0; i < rules.length; i++) ...[
                  if (i > 0) const Divider(height: 16),
                  _RuleStatusRow(rule: rules[i]),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RuleStatusRow extends StatelessWidget {
  final PolicyRuleStatus rule;

  const _RuleStatusRow({required this.rule});

  @override
  Widget build(BuildContext context) {
    final accent = ContextTheme.accentFor(rule.mode);
    final (String stateText, Color stateColor) = rule.isWinner
        ? ('Active', accent)
        : (rule.matched
              ? ('Overridden', ContextTheme.ochre)
              : ('Idle', ContextTheme.textMuted));

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 24,
          child: Text(
            'P${rule.mode.priority}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: rule.isWinner ? accent : ContextTheme.textMuted,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                rule.mode.displayName,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: rule.isWinner ? FontWeight.w700 : FontWeight.w500,
                  color: rule.isWinner
                      ? ContextTheme.textPrimary
                      : ContextTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${rule.triggerRule} · ${rule.detail}',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: ContextTheme.textMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          stateText,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: stateColor,
          ),
        ),
      ],
    );
  }
}

class _OverrideSlidersCard extends StatelessWidget {
  final ContextOsController controller;

  const _OverrideSlidersCard({required this.controller});

  static const _networkOptions = <({String? key, String label})>[
    (key: null, label: 'Real'),
    (key: 'wifi', label: 'Wi-Fi'),
    (key: 'cellular', label: '4G'),
    (key: 'weak', label: 'Weak'),
    (key: 'offline', label: 'Offline'),
  ];

  @override
  Widget build(BuildContext context) {
    final merged = Listenable.merge([
      controller.simulationNotifier,
      controller.rawSnapshotNotifier,
    ]);

    return ListenableBuilder(
      listenable: merged,
      builder: (context, _) {
        final sim = controller.simulationNotifier.value;
        final raw = controller.rawSnapshotNotifier.value;

        final battery = (sim.batteryPercent ?? raw.power.batteryPercent)
            .toDouble()
            .clamp(1.0, 100.0);
        final charging = sim.isCharging ?? raw.power.isCharging;
        final noiseDb = (sim.noiseDb ?? raw.noise.decibels).clamp(25.0, 100.0);
        final shake = (sim.shakeMs2 ?? raw.motion.peakWindowMs2).clamp(
          0.0,
          35.0,
        );

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Sensor Sliders',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Battery · ${battery.round()}%',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const Text(
                      'Charging',
                      style: TextStyle(
                        fontSize: 12,
                        color: ContextTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Switch(
                      value: charging,
                      onChanged: (v) => controller.updateSimulation(
                        sim.copyWith(enabled: true, isCharging: v),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: battery,
                  min: 1,
                  max: 100,
                  divisions: 99,
                  onChanged: (v) => controller.updateSimulation(
                    sim.copyWith(enabled: true, batteryPercent: v.round()),
                  ),
                ),
                Text(
                  'Ambient Noise · ${noiseDb.toStringAsFixed(0)} dB (<38 quiet, >75 noisy, >85 scream)',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Slider(
                  value: noiseDb,
                  min: 25,
                  max: 100,
                  divisions: 75,
                  onChanged: (v) => controller.updateSimulation(
                    sim.copyWith(enabled: true, noiseDb: v),
                  ),
                ),
                Text(
                  'Motion Force · ${shake.toStringAsFixed(1)} m/s² (>=1.2 walk, >=12.5 shake, >=26 impact)',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Slider(
                  value: shake,
                  min: 0,
                  max: 35,
                  divisions: 70,
                  onChanged: (v) => controller.updateSimulation(
                    sim.copyWith(enabled: true, shakeMs2: v),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Network',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final opt in _networkOptions)
                      ChoiceChip(
                        label: Text(opt.label),
                        selected: sim.networkPreset == opt.key,
                        onSelected: (_) => controller.updateSimulation(
                          sim.copyWith(
                            enabled: true,
                            networkPreset: opt.key,
                            clearNetwork: opt.key == null,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
