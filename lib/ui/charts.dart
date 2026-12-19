import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_core.dart';
import '../core/theme.dart';

class GraphSeries {
  const GraphSeries(this.values, this.color);
  final List<double> values;
  final Color color;
}

/// A filled line graph of the last [history] samples. With [maxY] set (for example 100 for a
/// percentage) the scale is fixed, otherwise it grows and shrinks with the data (never below [minTop]).
class LineGraph extends StatelessWidget {
  const LineGraph({super.key, required this.series, this.maxY, this.minTop = 1, this.height = 96, this.label, this.history = 60});
  final List<GraphSeries> series;
  final double? maxY;
  final double minTop, height;
  final String Function(double)? label;
  final int history;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height, width: double.infinity,
        child: CustomPaint(painter: _GraphPainter(series, maxY, minTop, label, history, context.pal)),
      );
}

class _GraphPainter extends CustomPainter {
  _GraphPainter(this.series, this.maxY, this.minTop, this.label, this.history, this.p);
  final List<GraphSeries> series;
  final double? maxY;
  final double minTop;
  final String Function(double)? label;
  final int history;
  final Pal p;

  double _top() {
    final fixed = maxY;
    if (fixed != null) return fixed;
    var peak = minTop;
    for (final s in series) {
      for (final v in s.values) {
        if (v > peak) peak = v;
      }
    }
    final scale = math.pow(10, (math.log(peak) / math.ln10).floor()).toDouble();
    final n = peak / scale;
    final step = n <= 1 ? 1.0 : (n <= 2 ? 2.0 : (n <= 5 ? 5.0 : 10.0));
    return step * scale;
  }

  @override
  void paint(Canvas canvas, Size size) {
    const padTop = 14.0, padBottom = 2.0;
    final top = _top();
    final h = size.height - padTop - padBottom;
    double yOf(double v) => padTop + h * (1 - (v / top).clamp(0.0, 1.0).toDouble());

    final grid = Paint()..color = Color.lerp(p.panel, p.line, 0.9)!..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = padTop + h * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final text = label != null ? label!(top) : top.round().toString();
    final tp = TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontSize: 10, color: p.muted)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, const Offset(0, 0));

    for (final s in series) {
      final n = s.values.length;
      if (n < 2) continue;
      final pts = [
        for (var i = 0; i < n; i++) Offset(size.width * (history - n + i) / (history - 1), yOf(s.values[i])),
      ];
      final baseline = padTop + h;
      final fill = Path()..moveTo(pts.first.dx, baseline);
      for (final o in pts) {
        fill.lineTo(o.dx, o.dy);
      }
      fill.lineTo(pts.last.dx, baseline);
      fill.close();
      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [s.color.withAlpha(90), s.color.withAlpha(6)],
          ).createShader(Rect.fromLTWH(0, padTop, size.width, h)),
      );
      final line = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final o in pts.skip(1)) {
        line.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(line, Paint()..color = s.color..style = PaintingStyle.stroke..strokeWidth = 2..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round);
      canvas.drawCircle(pts.last, 4, Paint()..color = p.panel);
      canvas.drawCircle(pts.last, 2.6, Paint()..color = s.color);
    }
  }

  @override
  bool shouldRepaint(_GraphPainter o) => true;
}

/// A thin horizontal bar. Colour follows the value (green, amber, red) unless [color] is given.
class UsageBar extends StatelessWidget {
  const UsageBar(this.value, {super.key, this.height = 8, this.color});
  final double value, height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final v = value.clamp(0.0, 100.0).toDouble();
    final c = color ?? (v < 60 ? p.good : (v < 85 ? p.warn : p.bad));
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: Container(
        height: height, color: p.line,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: v / 100),
          duration: motion(400), curve: Curves.easeOutCubic,
          builder: (_, f, __) => FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: f, child: Container(color: c)),
        ),
      ),
    );
  }
}

/// A coloured dot with a label, for graph legends.
class LegendDot extends StatelessWidget {
  const LegendDot(this.color, this.text, {super.key});
  final Color color;
  final String text;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: color)),
        const SizedBox(width: 6),
        Text(text, style: TextStyle(fontSize: 12, color: context.pal.muted)),
      ]);
}
