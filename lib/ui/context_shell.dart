import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine/context_os_controller.dart';
import '../engine/policy_engine.dart';
import '../engine/sos_controller.dart';
import '../models/context_models.dart';
import '../theme/context_theme.dart';
import 'screens/acoustic_orb_screen.dart';
import 'screens/motion_monitor_screen.dart';
import 'tabs/adaptive_testbed_tab.dart';
import 'tabs/benchmark_lab_tab.dart';
import 'tabs/live_context_tab.dart';
import 'tabs/policy_simulator_tab.dart';

// 4-Tab App Shell + Global 5s SOS Countdown Overlay + Stealth Dim Black Screen + Delivery Popup
class ContextShell extends StatefulWidget {
  final ContextOsController controller;
  final VoidCallback? onReplayIntro;

  const ContextShell({
    super.key,
    required this.controller,
    this.onReplayIntro,
  });

  @override
  State<ContextShell> createState() => _ContextShellState();
}

class _ContextShellState extends State<ContextShell> {
  int _tabIndex = 0;
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onResume: _handleResume,
    );
    widget.controller.pendingWidgetScreenNotifier.addListener(_handleWidgetRoute);
    WidgetsBinding.instance.addPostFrameCallback((_) => _handleWidgetRoute());
  }

  Future<void> _handleResume() async {
    await widget.controller.refreshBackgroundGuardStatus();
    await widget.controller.consumeAndHandleWidgetAction();
  }

  void _handleWidgetRoute() {
    if (!mounted) return;
    final route = widget.controller.pendingWidgetScreenNotifier.value;
    if (route == null) return;
    widget.controller.pendingWidgetScreenNotifier.value = null;

    setState(() => _tabIndex = 0);
    final nav = Navigator.of(context);
    nav.popUntil((r) => r.isFirst);
    if (route == 'open_acoustic') {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => AcousticOrbScreen(controller: widget.controller),
        ),
      );
    } else if (route == 'open_motion') {
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => MotionMonitorScreen(controller: widget.controller),
        ),
      );
    }
  }

  @override
  void dispose() {
    widget.controller.pendingWidgetScreenNotifier.removeListener(_handleWidgetRoute);
    _lifecycleListener.dispose();
    super.dispose();
  }

  late final List<Widget> _tabs = [
    LiveContextTab(controller: widget.controller),
    AdaptiveTestbedTab(controller: widget.controller),
    PolicySimulatorTab(controller: widget.controller),
    BenchmarkLabTab(controller: widget.controller),
  ];

  static const _destinations = <NavigationDestination>[
    NavigationDestination(
      icon: Icon(Icons.radar_outlined),
      selectedIcon: Icon(Icons.radar_rounded),
      label: 'Live',
    ),
    NavigationDestination(
      icon: Icon(Icons.tune_outlined),
      selectedIcon: Icon(Icons.tune_rounded),
      label: 'Testbed',
    ),
    NavigationDestination(
      icon: Icon(Icons.science_outlined),
      selectedIcon: Icon(Icons.science_rounded),
      label: 'Simulator',
    ),
    NavigationDestination(
      icon: Icon(Icons.speed_outlined),
      selectedIcon: Icon(Icons.speed_rounded),
      label: 'Benchmark',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final sos = widget.controller.sosController;

    return ListenableBuilder(
      listenable: sos,
      builder: (context, _) {
        return PopScope(
          canPop: !sos.isStealthActive,
          child: Stack(
            children: [
              Scaffold(
                appBar: _buildAppBar(),
                body: IndexedStack(index: _tabIndex, children: _tabs),
                bottomNavigationBar: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Divider(height: 1),
                    NavigationBar(
                      selectedIndex: _tabIndex,
                      onDestinationSelected: (idx) =>
                          setState(() => _tabIndex = idx),
                      destinations: _destinations,
                    ),
                  ],
                ),
              ),
              if (sos.phase == SosPhase.countdown)
                _SosCountdownOverlay(sos: sos),
              if (sos.phase == SosPhase.activeStealth)
                _StealthSosOverlay(sos: sos),
              if (sos.activePopup != null)
                _SosDispatchPopupCard(sos: sos, popup: sos.activePopup!),
            ],
          ),
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      titleSpacing: 16,
      bottom: const PreferredSize(
        preferredSize: Size.fromHeight(1),
        child: Divider(height: 1),
      ),
      title: Row(
        children: [
          const Text(
            'ContextOS',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(width: 10),
          ValueListenableBuilder<ExecutionPolicy>(
            valueListenable: widget.controller.policyNotifier,
            builder: (context, policy, _) {
              final accent = ContextTheme.accentFor(policy.mode);
              return Flexible(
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
                    Flexible(
                      child: Text(
                        'P${policy.mode.priority} ${policy.mode.displayName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: ContextTheme.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
      actions: [
        ValueListenableBuilder<SimulationOverrides>(
          valueListenable: widget.controller.simulationNotifier,
          builder: (context, sim, _) {
            if (!sim.enabled) return const SizedBox.shrink();
            return TextButton(
              onPressed: widget.controller.resetSimulation,
              child: const Text(
                'Sim Off',
                style: TextStyle(color: ContextTheme.ochre),
              ),
            );
          },
        ),
        if (widget.onReplayIntro != null)
          IconButton(
            onPressed: widget.onReplayIntro,
            tooltip: 'Project Intro',
            icon: const Icon(
              Icons.info_outline_rounded,
              size: 20,
              color: ContextTheme.textSecondary,
            ),
          ),
        IconButton(
          onPressed: widget.controller.sosController.isDistressRunning
              ? null
              : widget.controller.triggerManualSos,
          tooltip: 'Trigger SOS',
          icon: const Icon(
            Icons.sos_rounded,
            size: 21,
            color: ContextTheme.crimson,
          ),
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}

// 5-second false-alarm cancel guard overlay
class _SosCountdownOverlay extends StatelessWidget {
  final SosController sos;

  const _SosCountdownOverlay({required this.sos});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.90),
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: ContextTheme.surfaceDark,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: ContextTheme.crimson),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.shield_outlined,
                    color: ContextTheme.crimson,
                    size: 36,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'SOS in ${sos.secondsRemaining}s',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                      color: ContextTheme.crimson,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    sos.activeReason,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      color: ContextTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    sos.hasGuardianContact
                        ? 'Alert target: ${sos.guardianContact} (+ Live Link)'
                        : 'Alert target: Live Guardian Link',
                    style: const TextStyle(
                      fontSize: 12,
                      color: ContextTheme.textMuted,
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: sos.cancelCountdown,
                      child: const Text('Cancel Alert'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Pure black #000000 Stealth screen with minimal low-glare typography
class _StealthSosOverlay extends StatelessWidget {
  final SosController sos;

  const _StealthSosOverlay({required this.sos});

  @override
  Widget build(BuildContext context) {
    final dimText = Colors.white.withValues(alpha: 0.28);
    final latestSmsStatus = sos.incidents.isNotEmpty
        ? sos.incidents.first.smsStatus
        : 'none';
    final autoDelivered = SosController.isAutoDeliveredStatus(latestSmsStatus);
    final simDelivered =
        latestSmsStatus == 'auto_sent' ||
        latestSmsStatus == 'auto_and_cloud_sent';
    final statusTag = SosController.formatStatusTag(latestSmsStatus);
    final targetSuffix = sos.hasGuardianContact
        ? ' to ${sos.guardianContact}'
        : '';
    final smsSummary = autoDelivered
        ? '$statusTag$targetSuffix'
        : (sos.hasGuardianContact
              ? 'Message fallback ready · ${statusTag.isEmpty ? 'tap below' : statusTag}'
              : 'Emergency alert logged');

    return Material(
      color: Colors.black,
      child: SizedBox.expand(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.shield_outlined, size: 36, color: dimText),
                const SizedBox(height: 12),
                Text(
                  'Stealth SOS Active',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: dimText,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  smsSummary,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: dimText),
                ),
                if (sos.hasGuardianContact && !simDelivered) ...[
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: sos.openFallbackSms,
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: dimText),
                      foregroundColor: dimText,
                    ),
                    child: const Text('Open Maps SMS'),
                  ),
                ],
                const SizedBox(height: 20),
                OutlinedButton(
                  onPressed: sos.deactivateStealth,
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: dimText),
                    foregroundColor: dimText,
                  ),
                  child: const Text('Exit Stealth'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Impossible-to-miss confirmation popup shown whenever an SOS message is sent or blocked.
class _SosDispatchPopupCard extends StatelessWidget {
  final SosController sos;
  final SosDispatchPopupEvent popup;

  const _SosDispatchPopupCard({required this.sos, required this.popup});

  @override
  Widget build(BuildContext context) {
    final accent = popup.delivered ? ContextTheme.sage : ContextTheme.crimson;
    final simDelivered =
        popup.combinedStatus == 'auto_sent' ||
        popup.combinedStatus == 'auto_and_cloud_sent';

    return Material(
      color: Colors.black.withValues(alpha: 0.78),
      child: GestureDetector(
        onTap: sos.dismissPopup,
        behavior: HitTestBehavior.opaque,
        child: Center(
          child: GestureDetector(
            onTap: () {},
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 380),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFF141416),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: accent, width: 1.4),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      popup.delivered
                          ? Icons.check_circle_rounded
                          : Icons.error_outline_rounded,
                      color: accent,
                      size: 38,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      popup.title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      popup.detail,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: ContextTheme.textSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (sos.hasGuardianContact && !simDelivered) ...[
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: () {
                            sos.dismissPopup();
                            sos.openFallbackSms();
                          },
                          child: const Text('Open Pre-filled SMS'),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: sos.buildSosMessage()),
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('SOS message copied.'),
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            },
                            child: const Text('Copy Text'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            onPressed: sos.dismissPopup,
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: Colors.black,
                            ),
                            child: const Text('OK'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
