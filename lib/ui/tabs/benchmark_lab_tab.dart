import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../engine/benchmark_runner.dart';
import '../../engine/context_os_controller.dart';
import '../../theme/context_theme.dart';
import '../widget/sparkline_painter.dart';

// Tab 4: Automated 30s A/B Benchmark Runner + Before-vs-After Comparison Charts
class BenchmarkLabTab extends StatelessWidget {
  final ContextOsController controller;

  const BenchmarkLabTab({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.benchmarkRunner,
      builder: (context, _) {
        final runner = controller.benchmarkRunner;
        final result = runner.lastResult;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            _RunnerControlCard(controller: controller, runner: runner),
            if (result != null) ...[
              const SizedBox(height: 12),
              _BenchmarkComparisonCard(result: result),
            ],
            Padding(
              padding: const EdgeInsets.only(top: 28, bottom: 8),
              child: Column(
                children: [
                  const Text(
                    'made by ABHISHEK',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.4,
                      color: ContextTheme.textMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  InkWell(
                    onTap: () async {
                      const url =
                          'https://www.linkedin.com/in/abhishek-231065266/';
                      final opened = await controller.native.openExternalUrl(
                        url,
                      );
                      if (!opened && context.mounted) {
                        await Clipboard.setData(const ClipboardData(text: url));
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('LinkedIn link copied.'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      }
                    },
                    borderRadius: BorderRadius.circular(6),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              'https://www.linkedin.com/in/abhishek-231065266/',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: ContextTheme.bone,
                                decoration: TextDecoration.underline,
                                decorationColor: ContextTheme.bone,
                              ),
                            ),
                          ),
                          SizedBox(width: 4),
                          Icon(
                            Icons.open_in_new_rounded,
                            size: 13,
                            color: ContextTheme.bone,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RunnerControlCard extends StatelessWidget {
  final ContextOsController controller;
  final BenchmarkRunner runner;

  const _RunnerControlCard({required this.controller, required this.runner});

  @override
  Widget build(BuildContext context) {
    final isAdaptive = runner.phase == BenchmarkPhase.adaptivePolicy;
    final phaseColor = isAdaptive ? ContextTheme.sage : ContextTheme.ochre;

    final phaseLabel = switch (runner.phase) {
      BenchmarkPhase.idle => 'Ready',
      BenchmarkPhase.baseline => 'Phase A · Baseline (60Hz)',
      BenchmarkPhase.adaptivePolicy => 'Phase B · ContextOS Eco',
      BenchmarkPhase.completed => 'Completed',
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  '30s A/B Benchmark',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text(
                  runner.isRunning
                      ? '${runner.elapsedSeconds} / ${BenchmarkRunner.totalDurationSec}s'
                      : phaseLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: runner.isRunning
                        ? phaseColor
                        : ContextTheme.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              runner.isRunning
                  ? phaseLabel
                  : '15s unthrottled baseline followed by 15s Survival Eco.',
              style: const TextStyle(
                fontSize: 12,
                color: ContextTheme.textSecondary,
              ),
            ),
            if (runner.isRunning) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: runner.progress,
                  minHeight: 4,
                  color: phaseColor,
                  backgroundColor: Theme.of(context).dividerColor,
                ),
              ),
              const SizedBox(height: 10),
              SparklineChart(
                values: runner.liveTimeline,
                color: phaseColor,
                height: 44,
                minValue: 0,
              ),
            ] else ...[
              const SizedBox(height: 6),
              const Text(
                'Unplug charger for hardware mA readings.',
                style: TextStyle(fontSize: 11.5, color: ContextTheme.textMuted),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: runner.isRunning
                  ? OutlinedButton(
                      onPressed: controller.cancelBenchmark,
                      child: const Text('Cancel'),
                    )
                  : FilledButton(
                      onPressed: controller.startBenchmark,
                      child: const Text('Run 30s Benchmark'),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BenchmarkComparisonCard extends StatelessWidget {
  final BenchmarkResult result;

  const _BenchmarkComparisonCard({required this.result});

  @override
  Widget build(BuildContext context) {
    final base = result.baseline;
    final ctx = result.contextOs;

    final allMa = <double>[...base.maTimeline, ...ctx.maTimeline, 10.0];
    final sharedMaxMa = allMa.reduce(math.max) * 1.1;

    final mADelta = result.currentSavingsPercent;
    final wakeupDrop = result.wakeupReductionPercent;
    final deferredKb = result.bytesSaved ~/ 1024;

    final summary = [
      (
        'Avg mA',
        '${mADelta >= 0 ? "-" : "+"}${mADelta.abs().toStringAsFixed(1)}%',
        mADelta >= 0 ? ContextTheme.sage : ContextTheme.ochre,
      ),
      (
        'Wakeups',
        '${wakeupDrop >= 0 ? "-" : "+"}${wakeupDrop.abs().toStringAsFixed(1)}%',
        wakeupDrop >= 0 ? ContextTheme.sage : ContextTheme.ochre,
      ),
      ('Held', '$deferredKb KB', ContextTheme.bone),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Comparison',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Theme.of(context).dividerColor),
              ),
              child: Row(
                children: [
                  for (var i = 0; i < summary.length; i++) ...[
                    if (i > 0)
                      Container(
                        width: 1,
                        height: 48,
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
                              summary[i].$1,
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: ContextTheme.textMuted,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              summary[i].$2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                                color: summary[i].$3,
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
            const SizedBox(height: 14),
            _MetricCompareBar(
              label: 'Avg Current (mA)',
              baselineValue: base.avgCurrentMa,
              contextValue: ctx.avgCurrentMa,
              unit: 'mA',
            ),
            const SizedBox(height: 12),
            _MetricCompareBar(
              label: 'Wakeups / min',
              baselineValue: base.wakeupsPerMin,
              contextValue: ctx.wakeupsPerMin,
              unit: '/min',
            ),
            const SizedBox(height: 12),
            _MetricCompareBar(
              label: 'Deferred Data',
              baselineValue: base.bytesDeferred / 1024.0,
              contextValue: ctx.bytesDeferred / 1024.0,
              unit: 'KB',
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Baseline (60Hz)',
                        style: TextStyle(
                          fontSize: 11,
                          color: ContextTheme.ochre,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SparklineChart(
                        values: base.maTimeline,
                        color: ContextTheme.ochre,
                        height: 36,
                        minValue: 0,
                        maxValue: sharedMaxMa,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'ContextOS Eco',
                        style: TextStyle(
                          fontSize: 11,
                          color: ContextTheme.sage,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SparklineChart(
                        values: ctx.maTimeline,
                        color: ContextTheme.sage,
                        height: 36,
                        minValue: 0,
                        maxValue: sharedMaxMa,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCompareBar extends StatelessWidget {
  final String label;
  final double baselineValue;
  final double contextValue;
  final String unit;

  const _MetricCompareBar({
    required this.label,
    required this.baselineValue,
    required this.contextValue,
    required this.unit,
  });

  @override
  Widget build(BuildContext context) {
    final maxVal = math.max(1.0, math.max(baselineValue, contextValue));
    final baseFactor = (baselineValue / maxVal).clamp(0.0, 1.0);
    final ctxFactor = (contextValue / maxVal).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 5),
        _BarTrack(
          tag: 'Base',
          valueText: '${baselineValue.toStringAsFixed(1)} $unit',
          factor: baseFactor,
          color: ContextTheme.ochre,
        ),
        const SizedBox(height: 4),
        _BarTrack(
          tag: 'Eco',
          valueText: '${contextValue.toStringAsFixed(1)} $unit',
          factor: ctxFactor,
          color: ContextTheme.sage,
        ),
      ],
    );
  }
}

class _BarTrack extends StatelessWidget {
  final String tag;
  final String valueText;
  final double factor;
  final Color color;

  const _BarTrack({
    required this.tag,
    required this.valueText,
    required this.factor,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 34,
          child: Text(
            tag,
            style: const TextStyle(
              fontSize: 11,
              color: ContextTheme.textMuted,
            ),
          ),
        ),
        Expanded(
          child: Container(
            height: 5,
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: Theme.of(context).dividerColor,
              borderRadius: BorderRadius.circular(3),
            ),
            child: FractionallySizedBox(
              widthFactor: factor,
              child: Container(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 72,
          child: Text(
            valueText,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}
