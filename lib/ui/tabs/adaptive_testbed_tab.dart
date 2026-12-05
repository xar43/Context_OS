import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../engine/context_os_controller.dart';
import '../../engine/smart_sync_queue.dart';
import '../../engine/sos_controller.dart';
import '../../models/context_models.dart';
import '../../theme/context_theme.dart';

// Tab 2: Adaptive Testbed (Workload throttling, Smart Sync Queue, Haptics & Safety SOS)
class AdaptiveTestbedTab extends StatelessWidget {
  final ContextOsController controller;

  const AdaptiveTestbedTab({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        _AdaptiveWorkloadCard(controller: controller),
        const SizedBox(height: 12),
        _SmartSyncQueueCard(controller: controller),
        const SizedBox(height: 12),
        _AlertTesterCard(controller: controller),
        const SizedBox(height: 12),
        _WomenSafetyCard(controller: controller),
      ],
    );
  }
}

class _AdaptiveWorkloadCard extends StatelessWidget {
  final ContextOsController controller;

  const _AdaptiveWorkloadCard({required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller.policyNotifier,
        controller.snapshotNotifier,
      ]),
      builder: (context, _) {
        final policy = controller.policyNotifier.value;
        final snap = controller.snapshotNotifier.value;
        final cfg = policy.hardwareConfig;

        final cells = [
          ('GPS Mode', snap.location.gpsMode),
          ('UI Anim', policy.pauseAnimations ? 'Paused' : '60Hz'),
          ('Sensors', cfg.lowPowerSensors ? 'Eco 5Hz' : 'UI 60Hz'),
        ];

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'Adaptive Workload',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    _AdaptivePulseIndicator(paused: policy.pauseAnimations),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Theme.of(context).dividerColor),
                  ),
                  child: Row(
                    children: [
                      for (var i = 0; i < cells.length; i++) ...[
                        if (i > 0)
                          Container(
                            width: 1,
                            height: 44,
                            color: Theme.of(context).dividerColor,
                          ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  cells[i].$1,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: ContextTheme.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  cells[i].$2,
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
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AdaptivePulseIndicator extends StatefulWidget {
  final bool paused;

  const _AdaptivePulseIndicator({required this.paused});

  @override
  State<_AdaptivePulseIndicator> createState() =>
      _AdaptivePulseIndicatorState();
}

class _AdaptivePulseIndicatorState extends State<_AdaptivePulseIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    if (!widget.paused) {
      _anim.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant _AdaptivePulseIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.paused != oldWidget.paused) {
      if (widget.paused) {
        _anim.stop();
      } else {
        _anim.repeat(reverse: true);
      }
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.paused ? ContextTheme.sage : ContextTheme.textSecondary;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.paused)
          Icon(Icons.pause_rounded, size: 14, color: color)
        else
          FadeTransition(
            opacity: Tween<double>(begin: 0.25, end: 1.0).animate(_anim),
            child: Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
        const SizedBox(width: 5),
        Text(
          widget.paused ? 'Paused' : 'Running',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _SmartSyncQueueCard extends StatelessWidget {
  final ContextOsController controller;

  const _SmartSyncQueueCard({required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        controller.syncQueue,
        controller.policyNotifier,
      ]),
      builder: (context, _) {
        final queue = controller.syncQueue;
        final policy = controller.policyNotifier.value;
        final pendingKb = queue.pendingBytes ~/ 1024;
        final totalDeferredKb = queue.totalBytesDeferred ~/ 1024;

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'Smart Sync Queue',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    if (queue.jobs.isNotEmpty)
                      IconButton(
                        onPressed: queue.clearAll,
                        tooltip: 'Clear Queue',
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: ContextTheme.textMuted,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  policy.deferHeavyUploads
                      ? 'Deferring uploads until Wi-Fi + charging'
                      : 'Immediate background sync active',
                  style: const TextStyle(
                    fontSize: 12,
                    color: ContextTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '$pendingKb KB pending · $totalDeferredKb KB total deferred',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    fontFeatures: [FontFeature.tabularFigures()],
                    color: ContextTheme.textMuted,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: controller.enqueueTestWorkload,
                        child: const Text('Enqueue 1 MB'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: queue.deferredJobs.isEmpty
                          ? null
                          : queue.flushAll,
                      child: const Text('Flush'),
                    ),
                  ],
                ),
                if (queue.jobs.isNotEmpty) ...[
                  const Divider(height: 20),
                  for (final job in queue.jobs.take(4)) _SyncJobRow(job: job),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SyncJobRow extends StatelessWidget {
  final SyncJob job;

  const _SyncJobRow({required this.job});

  @override
  Widget build(BuildContext context) {
    final isDeferred = job.status == 'deferred';
    final statusColor = isDeferred ? ContextTheme.ochre : ContextTheme.sage;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${job.title} · ${job.sizeKb} KB',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                color: ContextTheme.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            isDeferred ? 'Deferred' : 'Synced',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: statusColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _AlertTesterCard extends StatelessWidget {
  final ContextOsController controller;

  const _AlertTesterCard({required this.controller});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ExecutionPolicy>(
      valueListenable: controller.policyNotifier,
      builder: (context, policy, _) {
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Alert & Haptics',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  'Audio ${policy.muteAudioAlerts ? "muted" : "on"} · '
                  'Pattern: ${policy.hapticPattern}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: ContextTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: controller.testAdaptiveAlert,
                    child: const Text('Test Haptic Alert'),
                  ),
                ),
                ValueListenableBuilder<String?>(
                  valueListenable: controller.alertFeedbackNotifier,
                  builder: (context, feedback, _) {
                    if (feedback == null) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        feedback,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: ContextTheme.textMuted,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _WomenSafetyCard extends StatelessWidget {
  final ContextOsController controller;

  const _WomenSafetyCard({required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.sosController,
      builder: (context, _) {
        final sos = controller.sosController;

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'Distress Shield',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    if (sos.incidents.isNotEmpty)
                      IconButton(
                        onPressed: sos.clearIncidents,
                        tooltip: 'Clear Logs',
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: ContextTheme.textMuted,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  '5s haptic guard -> SIM SMS + 0-tap Live Message on snatch, crash, or scream.',
                  style: TextStyle(
                    fontSize: 12,
                    color: ContextTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                _GuardianContactEditor(sos: sos),
                const SizedBox(height: 10),
                ValueListenableBuilder<bool>(
                  valueListenable: controller.backgroundGuardEnabledNotifier,
                  builder: (context, bgOn, _) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: Theme.of(context).dividerColor,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            bgOn
                                ? Icons.verified_user_outlined
                                : Icons.shield_outlined,
                            size: 18,
                            color: bgOn
                                ? ContextTheme.sage
                                : ContextTheme.textMuted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Background Guard (24/7)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  bgOn
                                      ? 'Active even when minimized or closed'
                                      : 'Paused — runs only while app is open',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: ContextTheme.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch.adaptive(
                            value: bgOn,
                            onChanged: controller.setBackgroundGuardEnabled,
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final pinned = await controller.native
                          .requestPinHomeWidget();
                      if (!pinned && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Long-press Home Screen -> Widgets -> ContextOS to place widget.',
                            ),
                            duration: Duration(seconds: 3),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.widgets_outlined, size: 17),
                    label: const Text('Add Home Screen Widget'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: sos.isDistressRunning
                        ? null
                        : controller.triggerManualSos,
                    style: FilledButton.styleFrom(
                      backgroundColor: ContextTheme.crimson,
                      foregroundColor: Colors.white,
                    ),
                    child: Text(
                      sos.phase == SosPhase.countdown
                          ? 'Countdown (${sos.secondsRemaining}s)...'
                          : (sos.isStealthActive
                                ? 'Stealth Active'
                                : 'Trigger Message SOS'),
                    ),
                  ),
                ),
                if (sos.incidents.isNotEmpty) ...[
                  const Divider(height: 20),
                  for (final log in sos.incidents.take(3))
                    _IncidentLogRow(incident: log),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _IncidentLogRow extends StatelessWidget {
  final SosIncident incident;

  const _IncidentLogRow({required this.incident});

  @override
  Widget build(BuildContext context) {
    final dt = DateTime.fromMillisecondsSinceEpoch(incident.timestampMs);
    final timeStr =
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final gpsStr = incident.latitude != null && incident.longitude != null
        ? '${incident.latitude!.toStringAsFixed(4)}, ${incident.longitude!.toStringAsFixed(4)}'
        : 'GPS unavailable';

    final statusLabel = SosController.formatStatusTag(incident.smsStatus);
    final leadTag = statusLabel.isEmpty ? 'SOS Logged' : statusLabel;

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        '$leadTag · $gpsStr · $timeStr — ${incident.reason}',
        style: const TextStyle(
          fontSize: 11.5,
          fontFeatures: [FontFeature.tabularFigures()],
          color: ContextTheme.textMuted,
        ),
      ),
    );
  }
}

// Persistent Trusted Guardian phone input + Auto-SMS permission prompt
class _GuardianContactEditor extends StatefulWidget {
  final SosController sos;

  const _GuardianContactEditor({required this.sos});

  @override
  State<_GuardianContactEditor> createState() => _GuardianContactEditorState();
}

class _GuardianContactEditorState extends State<_GuardianContactEditor> {
  late final TextEditingController _ctrl;
  late final AppLifecycleListener _lifecycleListener;
  String _lastSynced = '';
  bool _copiedLink = false;

  @override
  void initState() {
    super.initState();
    _lastSynced = widget.sos.guardianContact;
    _ctrl = TextEditingController(text: _lastSynced);
    // Settings app se wapas aate hi SEND_SMS grant state auto-refresh karta hai
    _lifecycleListener = AppLifecycleListener(
      onResume: widget.sos.refreshPermissions,
    );
  }

  @override
  void didUpdateWidget(covariant _GuardianContactEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final persisted = widget.sos.guardianContact;
    if (persisted != _lastSynced && _ctrl.text == _lastSynced) {
      _lastSynced = persisted;
      _ctrl.text = persisted;
    }
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    await widget.sos.setGuardianContact(_ctrl.text);
    _lastSynced = widget.sos.guardianContact;
    if (widget.sos.hasGuardianContact && !widget.sos.smsPermissionGranted) {
      await widget.sos.requestSmsPermission();
    }
  }

  Future<void> _copyLiveLink() async {
    final url = widget.sos.liveAlertUrl;
    if (url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    setState(() => _copiedLink = true);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Guardian alert link copied — share via WhatsApp/SMS.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sos = widget.sos;
    final hasContact = sos.hasGuardianContact;
    final (badgeText, badgeColor) = switch ((
      sos.lastSmsOsBlocked,
      sos.smsPermissionGranted,
    )) {
      (true, _) => ('Live Link Active', ContextTheme.sage),
      (false, true) => ('SIM + Live Ready', ContextTheme.sage),
      _ => ('Allow Auto-SMS', ContextTheme.ochre),
    };

    final feedbackOk =
        sos.lastSmsFeedback.startsWith('Delivered') ||
        sos.lastSmsFeedback.startsWith('Auto-SMS dispatched') ||
        sos.lastSmsFeedback.startsWith('Live Alert pushed') ||
        sos.lastSmsFeedback.startsWith('Webhook HTTP');

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Trusted Guardian',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              GestureDetector(
                onTap: sos.smsPermissionGranted
                    ? null
                    : sos.requestSmsPermission,
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ctrl,
                  keyboardType: TextInputType.phone,
                  style: const TextStyle(
                    fontSize: 13,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '+91 98XXXXXXXX',
                    hintStyle: const TextStyle(
                      fontSize: 12,
                      color: ContextTheme.textMuted,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(
                        color: Theme.of(context).dividerColor,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: ContextTheme.bone),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(onPressed: _save, child: const Text('Save')),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Theme.of(context).dividerColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '0-Tap Live Alert Link (No API Key)',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: ContextTheme.bone,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  sos.liveAlertUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontFeatures: [FontFeature.tabularFigures()],
                    color: ContextTheme.sage,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Share this link once with your guardian (open in browser or ntfy app -> Subscribe) for instant 0-tap SOS alerts + GPS, even if OS blocks SIM SMS.',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: ContextTheme.textMuted,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _copyLiveLink,
                        child: Text(_copiedLink ? 'Copied' : 'Copy Link'),
                      ),
                    ),
                    if (hasContact) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: sos.sendGuardianInviteSms,
                          child: const Text('Invite via SMS'),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (hasContact) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                if (!sos.smsPermissionGranted)
                  Expanded(
                    child: OutlinedButton(
                      onPressed: sos.smsDeniedAttempt
                          ? sos.openAppSettings
                          : sos.requestSmsPermission,
                      child: Text(
                        sos.smsDeniedAttempt
                            ? 'Open App Settings'
                            : 'Allow Auto-SMS',
                      ),
                    ),
                  ),
                if (!sos.smsPermissionGranted) const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: sos.sendTestSms,
                    child: const Text('Send Test Alert'),
                  ),
                ),
              ],
            ),
            if (!sos.smsPermissionGranted && sos.smsDeniedAttempt)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'Android 13+: App Info ➔ ⋮ (top-right) ➔ Allow restricted settings ➔ Permissions ➔ SMS.',
                  style: TextStyle(fontSize: 11, color: ContextTheme.ochre),
                ),
              ),
            const SizedBox(height: 4),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Auto-open SMS app if OS blocks',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: ContextTheme.textSecondary,
                    ),
                  ),
                ),
                Switch.adaptive(
                  value: sos.autoOpenComposerOnBlock,
                  onChanged: sos.setAutoOpenComposerOnBlock,
                ),
              ],
            ),
          ],
          if (sos.lastSmsFeedback.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      sos.lastSmsFeedback,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: feedbackOk
                            ? ContextTheme.sage
                            : ContextTheme.textSecondary,
                      ),
                    ),
                  ),
                  if (hasContact && !feedbackOk)
                    TextButton(
                      onPressed: sos.openFallbackSms,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(0, 24),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        'Open SMS',
                        style: TextStyle(fontSize: 11),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
