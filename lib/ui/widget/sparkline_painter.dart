import 'dart:math' as math;

import 'package:flutter/material.dart';

// Lightweight muted waveform painter for telemetry and A/B benchmark charts
class SparklineChart extends StatelessWidget {
  final List<double> values;
  final Color color;
  final double height;
  final double? minValue;
  final double? maxValue;

  const SparklineChart({
    super.key,
    required this.values,
    required this.color,
    this.height = 38,
    this.minValue,
    this.maxValue,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _SparklinePainter(
            values: values,
            color: color,
            minValue: minValue,
            maxValue: maxValue,
          ),
        ),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;
  final double? minValue;
  final double? maxValue;

  const _SparklinePainter({
    required this.values,
    required this.color,
    this.minValue,
    this.maxValue,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final baseLine = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 1),
      Offset(size.width, size.height - 1),
      baseLine,
    );

    if (values.length < 2) return;

    final rawMin = minValue ?? values.reduce(math.min);
    final rawMax = maxValue ?? values.reduce(math.max);
    final span = math.max(1.0, rawMax - rawMin);

    final linePath = Path();
    final fillPath = Path();
    final stepX = size.width / (values.length - 1);

    late Offset lastPoint;
    for (var i = 0; i < values.length; i++) {
      final norm = ((values[i] - rawMin) / span).clamp(0.0, 1.0);
      final x = i * stepX;
      final y = size.height - 4 - (norm * (size.height - 8));
      final pt = Offset(x, y);
      lastPoint = pt;

      if (i == 0) {
        linePath.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        linePath.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }

    fillPath.lineTo(lastPoint.dx, size.height);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withValues(alpha: 0.12), color.withValues(alpha: 0.0)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, strokePaint);

    canvas.drawCircle(lastPoint, 2.3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.minValue != minValue ||
        oldDelegate.maxValue != maxValue ||
        !_listEquals(oldDelegate.values, values);
  }

  bool _listEquals(List<double> a, List<double> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
