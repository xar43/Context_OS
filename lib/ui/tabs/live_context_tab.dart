import 'package:flutter/material.dart';

import '../../engine/context_os_controller.dart';
import '../../models/context_models.dart';
import '../../models/sensor_snapshot.dart';
import '../../theme/context_theme.dart';
import '../screens/acoustic_orb_screen.dart';
import '../screens/motion_monitor_screen.dart';
import '../widget/sparkline_painter.dart';

// Tab 1: Live Context Dashboard (Policy Summary + Context Matrix + Hardware Telemetry)
class LiveContextTab extends StatelessWidget {
  final ContextOsController controller;

  const LiveContextTab({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        ValueListenableBuilder<SensorSnapshot>(
          valueListenable: controller.snapshotNotifier,
          builder: (context, snap, _) {
            final missingMic = !snap.noise.hasPermission;
            final missingGps = !snap.location.hasPermission;
            if (!missingMic && !missingGps) return const SizedBox.shrink();

            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _PermissionBanner(
                missingMic: missingMic,
                missingGps: missingGps,
                onGrantPressed: controller.requestPermissions,
              ),
            );
          },
        ),
        ValueListenableBuilder<ExecutionPolicy>(
          valueListenable: controller.policyNotifier,
          builder: (context, policy, _) {
            return ValueListenableBuilder<ClassifiedContext>(
              valueListenable: controller.contextNotifier,
              builder: (context, ctx, _) => _ActivePolicyCard(
                policy: policy,
                isSimulated: ctx.isSimulated,
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        ValueListenableBuilder<ClassifiedContext>(
          valueListenable: controller.contextNotifier,
          builder: (context, ctx, _) => _ClassifiedContextMatrix(classified: ctx),
        ),
        const SizedBox(height: 12),
        _QuickVisualMonitorsBar(controller: controller),
        const SizedBox(height: 16),
        _LiveTelemetrySection(controller: controller),
      ],
    );
  }
}

class _PermissionBanner extends StatelessWidget {
  final bool missingMic;
  final bool missingGps;
  final VoidCallback onGrantPressed;

  const _PermissionBanner({
    required this.missingMic,
    required this.missingGps,
    required this.onGrantPressed,
  });

  @override
  Widget build(BuildContext context) {
    final missing = [
      if (missingMic) 'Microphone',
      if (missingGps) 'Location',
    ].join(' & ');

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            const Icon(
              Icons.info_outline_rounded,
              size: 19,
              color: ContextTheme.ochre,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '$missing access needed for live dB and GPS.',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: ContextTheme.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: onGrantPressed, child: const Text('Allow')),
          ],
        ),
      ),
    );
  }
}

class _ActivePolicyCard extends StatelessWidget {
  final ExecutionPolicy policy;
  final bool isSimulated;

  const _ActivePolicyCard({required this.policy, required this.isSimulated});

  @override
  Widget build(BuildContext context) {
    final accent = ContextTheme.accentFor(policy.mode);
    final cfg = policy.hardwareConfig;

    final specs = [
      policy.oledBlackTheme ? 'OLED Black' : 'Dark UI',
      '${cfg.tickerIntervalMs}ms tick',
      'GPS ${cfg.gpsMode}',
      policy.muteAudioAlerts ? 'Audio muted' : 'Audio on',
      if (policy.deferHeavyUploads) 'Uploads held',
    ].join(' · ');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Priority ${policy.mode.priority}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: ContextTheme.textSecondary,
                  ),
                ),
                const Spacer(),
                if (isSimulated)
                  const Text(
                    'Simulated',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: ContextTheme.ochre,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              policy.mode.displayName,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              policy.reason,
              style: const TextStyle(
                fontSize: 13,
                color: ContextTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              specs,
              style: const TextStyle(
                fontSize: 12,
                color: ContextTheme.textMuted,
              ),
            ),
            const Divider(height: 22),
            for (final rule in policy.activeRules)
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '–',
                      style: TextStyle(
                        fontSize: 13,
                        color: accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        rule,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: ContextTheme.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// Single hairline-divided 2x2 matrix for Motion, Noise, Power, and Network states
class _ClassifiedContextMatrix extends StatelessWidget {
  final ClassifiedContext classified;

  const _ClassifiedContextMatrix({required this.classified});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _MatrixCell(
                  label: 'Motion',
                  value: classified.motion.label,
                  dotColor: _motionColor(classified.motion),
                ),
              ),
              Container(
                width: 1,
                height: 54,
                color: Theme.of(context).dividerColor,
              ),
              Expanded(
                child: _MatrixCell(
                  label: 'Noise',
                  value: classified.noise.label,
                  dotColor: _noiseColor(classified.noise),
                ),
              ),
            ],
          ),
          const Divider(height: 1),
          Row(
            children: [
              Expanded(
                child: _MatrixCell(
                  label: 'Power',
                  value: classified.power.label,
                  dotColor: _powerColor(classified.power),
                ),
              ),
              Container(
                width: 1,
                height: 54,
                color: Theme.of(context).dividerColor,
              ),
              Expanded(
                child: _MatrixCell(
                  label: 'Network',
                  value: classified.network.label,
                  dotColor: _networkColor(classified.network),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static Color _motionColor(MotionState state) => switch (state) {
    MotionState.severeImpact || MotionState.violentShake => ContextTheme.crimson,
    MotionState.walking => ContextTheme.ochre,
    MotionState.still => ContextTheme.textMuted,
  };

  static Color _noiseColor(NoiseState state) => switch (state) {
    NoiseState.screamSpike => ContextTheme.crimson,
    NoiseState.noisy => ContextTheme.ochre,
    NoiseState.quiet => ContextTheme.taupe,
    NoiseState.normal => ContextTheme.sage,
  };

  static Color _powerColor(PowerState state) => switch (state) {
    PowerState.critical => ContextTheme.crimson,
    PowerState.low => ContextTheme.ochre,
    PowerState.charging => ContextTheme.sage,
    PowerState.healthy => ContextTheme.bone,
  };

  static Color _networkColor(NetworkState state) => switch (state) {
    NetworkState.offline => ContextTheme.crimson,
    NetworkState.weak => ContextTheme.ochre,
    NetworkState.meteredCellular => ContextTheme.taupe,
    NetworkState.fastWifi => ContextTheme.sage,
  };
}

class _MatrixCell extends StatelessWidget {
  final String label;
  final String value;
  final Color dotColor;

  const _MatrixCell({
    required this.label,
    required this.value,
    required this.dotColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: ContextTheme.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _LiveTelemetrySection extends StatelessWidget {
  final ContextOsController controller;

  const _LiveTelemetrySection({required this.controller});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SensorSnapshot>(
      valueListenable: controller.snapshotNotifier,
      builder: (context, snap, _) {
        final p = snap.power;
        final net = snap.network;
        final m = snap.motion;
        final noise = snap.noise;
        final loc = snap.location;

        final powerColor = p.isCharging
            ? ContextTheme.sage
            : (p.batteryPercent <= 15 ? ContextTheme.crimson : ContextTheme.bone);

        final netColor = !net.isConnected
            ? ContextTheme.crimson
            : (net.isWeakSignal ? ContextTheme.ochre : ContextTheme.sage);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(left: 2, bottom: 8),
              child: Text(
                'Hardware Telemetry',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: ContextTheme.textSecondary,
                ),
              ),
            ),
            _TelemetryCard(
              title: 'Battery',
              primaryValue: '${p.batteryPercent}%',
              accent: powerColor,
              metrics: [
                ('Draw', '${p.currentMa.toStringAsFixed(0)} mA'),
                ('Temp', '${p.temperatureC.toStringAsFixed(1)} °C'),
                ('State', p.isCharging ? 'Charging' : 'Discharging'),
              ],
              historyNotifier: controller.maHistoryNotifier,
              minChartValue: 0,
            ),
            const SizedBox(height: 10),
            _TelemetryCard(
              title: 'Network',
              primaryValue: net.isConnected ? net.transport : 'Offline',
              accent: netColor,
              subtitle: _formatRadioSubtitle(net),
              metrics: [
                (
                  'Link',
                  net.isValidated
                      ? 'Validated'
                      : (net.isConnected ? 'No Net' : 'Down'),
                ),
                ('Speed', _formatKbps(net.downstreamKbps)),
                ('Plan', net.isMetered ? 'Metered' : 'Unmetered'),
              ],
            ),
            const SizedBox(height: 10),
            _TelemetryCard(
              title: 'Motion',
              primaryValue: '${m.magnitudeMs2.toStringAsFixed(2)} m/s²',
              accent: ContextTheme.ochre,
              subtitle: 'Source: ${m.sensorType}',
              metrics: [
                ('2s Peak', '${m.peakWindowMs2.toStringAsFixed(1)} m/s²'),
                ('Rate', m.samplingMode == 'normal' ? 'Eco 5Hz' : 'UI 60Hz'),
                ('Wakeups', '${m.eventCount}'),
              ],
              historyNotifier: controller.motionHistoryNotifier,
              minChartValue: 0,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MotionMonitorScreen(controller: controller),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _TelemetryCard(
              title: 'Acoustic & GPS',
              primaryValue: noise.hasPermission
                  ? '${noise.decibels.toStringAsFixed(1)} dB'
                  : 'Mic off',
              accent: ContextTheme.taupe,
              subtitle: _formatGpsSubtitle(loc),
              metrics: [
                (
                  'Peak',
                  noise.hasPermission
                      ? '${noise.peakDecibels.toStringAsFixed(1)} dB'
                      : noise.status,
                ),
                ('GPS Mode', loc.gpsMode),
                (
                  'Fix',
                  loc.latitude != null
                      ? 'Locked'
                      : (loc.hasPermission ? 'Searching' : 'Blocked'),
                ),
              ],
              historyNotifier: noise.hasPermission
                  ? controller.noiseHistoryNotifier
                  : null,
              minChartValue: 20,
              maxChartValue: 110,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AcousticOrbScreen(controller: controller),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  static String _formatKbps(int kbps) {
    if (kbps >= 1000) return '${(kbps / 1000).toStringAsFixed(1)} Mbps';
    return '$kbps Kbps';
  }

  static String _formatRadioSubtitle(NetworkData net) {
    if (!net.isConnected) return 'No active radio interface';
    final rssi = net.rssiDbm != null ? '${net.rssiDbm} dBm' : 'RSSI n/a';
    final quality = net.isWeakSignal ? 'Weak signal' : 'Signal steady';
    return '$quality · $rssi';
  }

  static String _formatGpsSubtitle(LocationData loc) {
    if (!loc.hasPermission) return 'Location permission pending';
    if (loc.latitude == null || loc.longitude == null) {
      return 'Provider: ${loc.provider} · awaiting fix';
    }
    final acc = loc.accuracyMeters != null
        ? ' (±${loc.accuracyMeters!.round()}m)'
        : '';
    return '${loc.latitude!.toStringAsFixed(4)}, '
        '${loc.longitude!.toStringAsFixed(4)}$acc · ${loc.provider}';
  }
}

class _TelemetryCard extends StatelessWidget {
  final String title;
  final String primaryValue;
  final Color accent;
  final String? subtitle;
  final List<(String label, String value)> metrics;
  final ValueNotifier<List<double>>? historyNotifier;
  final double? minChartValue;
  final double? maxChartValue;
  final VoidCallback? onTap;

  const _TelemetryCard({
    required this.title,
    required this.primaryValue,
    required this.accent,
    required this.metrics,
    this.subtitle,
    this.historyNotifier,
    this.minChartValue,
    this.maxChartValue,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: ContextTheme.bgDark,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Visual',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.arrow_outward_rounded,
                        size: 11,
                        color: accent,
                      ),
                    ],
                  ),
                ),
              ],
              const Spacer(),
              Text(
                primaryValue,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: accent,
                ),
              ),
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 3),
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                color: ContextTheme.textMuted,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              for (final item in metrics)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.$1,
                        style: const TextStyle(
                          fontSize: 11,
                          color: ContextTheme.textMuted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (historyNotifier != null) ...[
            const SizedBox(height: 10),
            ValueListenableBuilder<List<double>>(
              valueListenable: historyNotifier!,
              builder: (context, values, _) => SparklineChart(
                values: values,
                color: accent,
                height: 34,
                minValue: minChartValue,
                maxValue: maxChartValue,
              ),
            ),
          ],
        ],
      ),
    );

    if (onTap == null) {
      return Card(child: content);
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: content),
    );
  }
}

class _QuickVisualMonitorsBar extends StatelessWidget {
  final ContextOsController controller;

  const _QuickVisualMonitorsBar({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _MonitorShortcutCard(
            icon: Icons.radar_rounded,
            label: 'Motion Dial',
            sublabel: 'Shake / Drop G-Force',
            accent: ContextTheme.ochre,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MotionMonitorScreen(controller: controller),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _MonitorShortcutCard(
            icon: Icons.graphic_eq_rounded,
            label: 'Acoustic Orb',
            sublabel: '3D Sound Particle UI',
            accent: ContextTheme.sage,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AcousticOrbScreen(controller: controller),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MonitorShortcutCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String sublabel;
  final Color accent;
  final VoidCallback onTap;

  const _MonitorShortcutCard({
    required this.icon,
    required this.label,
    required this.sublabel,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: ContextTheme.bgDark,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: accent.withValues(alpha: 0.45)),
                ),
                child: Icon(icon, size: 18, color: accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      sublabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: ContextTheme.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
