import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_core.dart';
import '../core/theme.dart';
import '../services/usage_store.dart' show Bucket;

class GraphSeries {
  const GraphSeries(this.values, this.color);
  final List<double> values;
  final Color color;
}

/// A filled line graph of the last [history] samples. With [maxY] set (for example 100 for a
/// percentage) the scale is fixed, otherwise it grows and shrinks with the data (never below [minTop]).
class LineGraph extends StatelessWidget {
  const LineGraph({super.key, required this.series, this.maxY, this.minTop = 1, this.height, this.label, this.history = 60, this.limit});
  final List<GraphSeries> series;
  final double? maxY;
  final double minTop;
  final double? height; // null: fill the space it is given (inside a card)
  final String Function(double)? label;
  final int history;
  final double? limit; // draws a dashed line where an alert starts (same unit as the values)

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height ?? double.infinity, width: double.infinity,
    child: CustomPaint(painter: _GraphPainter(series, maxY, minTop, label, history, context.pal, limit)),
  );
}

class _GraphPainter extends CustomPainter {
  _GraphPainter(this.series, this.maxY, this.minTop, this.label, this.history, this.p, this.limit);
  final List<GraphSeries> series;
  final double? maxY;
  final double minTop;
  final String Function(double)? label;
  final int history;
  final Pal p;
  final double? limit;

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

    final lim = limit;
    if (lim != null && lim < top) {
      final y = yOf(lim);
      final dash = Paint()..color = p.bad.withValues(alpha: 0.75)..strokeWidth = 1.2;
      for (var x = 0.0; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, size.width), y), dash);
      }
      final lt = TextPainter(
        text: TextSpan(text: 'limit ${lim.round()}%', style: TextStyle(fontSize: 10, color: p.bad)),
        textDirection: TextDirection.ltr,
      )..layout();
      lt.paint(canvas, Offset(size.width - lt.width, y - lt.height - 1));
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
      final line = _smooth(pts);
      final fill = Path.from(line)
        ..lineTo(pts.last.dx, baseline)
        ..lineTo(pts.first.dx, baseline)
        ..close();
      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [s.color.withAlpha(90), s.color.withAlpha(6)],
          ).createShader(Rect.fromLTWH(0, padTop, size.width, h)),
      );
      canvas.drawPath(line, Paint()..color = s.color..style = PaintingStyle.stroke..strokeWidth = 2..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round);
      canvas.drawCircle(pts.last, 7, Paint()..color = s.color.withValues(alpha: 0.18));
      canvas.drawCircle(pts.last, 4, Paint()..color = p.panel);
      canvas.drawCircle(pts.last, 2.6, Paint()..color = s.color);
    }
  }

  /// A line through [pts] with the corners rounded off.
  static Path _smooth(List<Offset> pts) {
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length - 1; i++) {
      final mid = Offset((pts[i].dx + pts[i + 1].dx) / 2, (pts[i].dy + pts[i + 1].dy) / 2);
      path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    return path;
  }

  @override
  bool shouldRepaint(_GraphPainter o) => true;
}

/// The look of a [UsageBar]: a row of small segments that light up from the left.
enum UsageBarStyle { squares, dots, blocks, pills, ticks }

/// A segmented bar. The lit segments fade from a dim tone up to the full colour at the end of the fill,
/// and the unlit ones stay dim. Colour follows the value (green, amber, red) unless [color] is given.
/// [style] picks the segment shape; leave it out to use [defaultStyle].
class UsageBar extends StatelessWidget {
  const UsageBar(this.value, {super.key, this.height = 8, this.color, this.style});
  final double value, height;
  final Color? color;
  final UsageBarStyle? style;

  /// The shape every bar uses unless it is given its own [style]. Change this one line to restyle the whole app.
  static UsageBarStyle defaultStyle = UsageBarStyle.pills;

  /// Tall shapes need some room to read as blocks, pills or ticks, so they never get thinner than this.
  static double _minHeight(UsageBarStyle s) => switch (s) {
    UsageBarStyle.squares || UsageBarStyle.dots => 8,
    _ => 12,
  };

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final v = value.clamp(0.0, 100.0).toDouble();
    final c = color ?? (v < 60 ? p.good : (v < 85 ? p.warn : p.bad));
    final st = style ?? defaultStyle;
    final h = math.max(height, _minHeight(st));

    return Semantics(
      label: 'Usage',
      value: '${v.round()}%',
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: c),
        duration: motion(400),
        curve: Curves.easeOut,
        builder: (_, animColor, __) => TweenAnimationBuilder<double>(
          tween: Tween<double>(end: v / 100),
          duration: motion(400),
          curve: Curves.easeOutCubic,
          builder: (_, f, __) => SizedBox(
            width: double.infinity, // full-width track, no matter the parent
            height: h,
            child: CustomPaint(painter: _SegmentPainter(st, f, animColor ?? c, p.line)),
          ),
        ),
      ),
    );
  }
}

class _SegmentPainter extends CustomPainter {
  _SegmentPainter(this.style, this.fill, this.color, this.track);
  final UsageBarStyle style;
  final double fill; // 0 to 1
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final (double w, double gap) = switch (style) {
      UsageBarStyle.squares || UsageBarStyle.dots => (h, h * 0.55),
      UsageBarStyle.blocks || UsageBarStyle.pills => (h * 0.34, h * 0.17),
      UsageBarStyle.ticks => (math.max(2.0, h * 0.12), h * 0.5),
    };
    final radius = switch (style) {
      UsageBarStyle.squares => math.min(2.0, w * 0.25),
      UsageBarStyle.dots || UsageBarStyle.pills => w / 2,
      UsageBarStyle.blocks || UsageBarStyle.ticks => 1.0,
    };

    final n = math.max(6, ((size.width + gap) / (w + gap)).floor());
    final step = n > 1 ? (size.width - w) / (n - 1) : 0.0; // spreads the segments over the full width
    final lit = fill * n; // how many segments are lit, the last one possibly part way
    final paint = Paint()..isAntiAlias = true;

    for (var i = 0; i < n; i++) {
      final along = n > 1 ? i / (n - 1) : 0.0;
      final off = Color.lerp(track, color, 0.10 + 0.14 * along)!; // dim, a touch lighter towards the right
      final ramp = lit <= 1 ? 1.0 : (i / (lit - 1)).clamp(0.0, 1.0).toDouble();
      final on = Color.lerp(track, color, 0.35 + 0.65 * ramp)!; // dim at the left, full colour at the end of the fill
      final amount = (lit - i).clamp(0.0, 1.0).toDouble();
      paint.color = Color.lerp(off, on, amount)!;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(i * step, 0, w, h), Radius.circular(radius)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SegmentPainter o) => o.style != style || o.fill != fill || o.color != color || o.track != track;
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


/// Bars for history: one per hour or day. The bar is the average, the small cap is the highest reading.
/// Hover a bar to read its numbers.
class BucketChart extends StatefulWidget {
  const BucketChart({
    super.key, required this.buckets, required this.color, required this.format, required this.title, required this.xLabel,
    this.maxY, this.limit, this.height,
  });
  final List<Bucket> buckets;
  final Color color;
  final String Function(double) format; // 94 -> "94%", 1500000 -> "1.4 MB/s"
  final String Function(Bucket) title; // "Today 14:00"
  final String Function(int index) xLabel; // '' for bars without a label
  final double? maxY, limit;
  final double? height; // null: fill the space it is given (inside a card)

  @override
  State<BucketChart> createState() => _BucketChartState();
}

class _BucketChartState extends State<BucketChart> {
  int? hover;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return LayoutBuilder(builder: (context, box) {
      final n = widget.buckets.length;
      return MouseRegion(
        onHover: (e) {
          final i = (e.localPosition.dx / box.maxWidth * n).floor();
          final next = i >= 0 && i < n ? i : null;
          if (next != hover) setState(() => hover = next);
        },
        onExit: (_) => setState(() => hover = null),
        child: SizedBox(
          height: widget.height ?? double.infinity, width: double.infinity,
          child: CustomPaint(painter: _BucketPainter(widget, hover, p)),
        ),
      );
    });
  }
}

class _BucketPainter extends CustomPainter {
  _BucketPainter(this.w, this.hover, this.p);
  final BucketChart w;
  final int? hover;
  final Pal p;

  @override
  void paint(Canvas canvas, Size size) {
    const padTop = 16.0, padBottom = 18.0;
    final n = w.buckets.length;
    if (n == 0) return;
    final h = size.height - padTop - padBottom;
    var top = w.maxY ?? 0;
    if (w.maxY == null) {
      for (final b in w.buckets) {
        if (b.peak > top) top = b.peak;
      }
      if (top <= 0) top = 1;
      final scale = math.pow(10, (math.log(top) / math.ln10).floor()).toDouble();
      final m = top / scale;
      top = (m <= 1 ? 1.0 : (m <= 2 ? 2.0 : (m <= 5 ? 5.0 : 10.0))) * scale;
    }
    double yOf(double v) => padTop + h * (1 - (v / top).clamp(0.0, 1.0).toDouble());

    final grid = Paint()..color = Color.lerp(p.panel, p.line, 0.9)!..strokeWidth = 1;
    for (var i = 0; i <= 2; i++) {
      final y = padTop + h * i / 2;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    _text(canvas, w.format(top), const Offset(0, 0), 10, p.muted);

    final slot = size.width / n;
    final barW = math.max(2.0, math.min(slot * 0.64, 26.0));
    for (var i = 0; i < n; i++) {
      final b = w.buckets[i];
      final cx = slot * (i + 0.5);
      if (hover == i) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(slot * i + 1, padTop - 2, slot - 2, h + 4), const Radius.circular(6)),
          Paint()..color = p.hover.withValues(alpha: 0.6),
        );
      }
      final lab = w.xLabel(i);
      if (lab.isNotEmpty) _text(canvas, lab, Offset(cx, size.height - padBottom + 4), 10, p.muted, center: true);
      if (b.samples == 0) {
        canvas.drawCircle(Offset(cx, padTop + h - 1), 1.4, Paint()..color = p.line);
        continue;
      }
      final avgY = yOf(b.avg), peakY = yOf(b.peak);
      final over = w.limit != null && b.peak > w.limit!;
      // the lighter column reaches up to the highest reading, the solid bar is the average
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(cx - barW / 2, peakY, cx + barW / 2, padTop + h), const Radius.circular(3)),
        Paint()..color = (over ? p.bad : w.color).withValues(alpha: 0.18),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTRB(cx - barW / 2, avgY, cx + barW / 2, padTop + h), const Radius.circular(3)),
        Paint()..color = w.color,
      );
      canvas.drawLine(Offset(cx - barW / 2, peakY), Offset(cx + barW / 2, peakY),
          Paint()..color = (over ? p.bad : w.color)..strokeWidth = 2);
    }

    final lim = w.limit;
    if (lim != null && lim < top) {
      final y = yOf(lim);
      final dash = Paint()..color = p.bad.withValues(alpha: 0.75)..strokeWidth = 1.2;
      for (var x = 0.0; x < size.width; x += 8) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, size.width), y), dash);
      }
    }

    final hi = hover;
    if (hi != null) {
      final b = w.buckets[hi];
      final text = b.samples == 0 ? '${w.title(b)}: nothing recorded' : '${w.title(b)}: average ${w.format(b.avg)}, highest ${w.format(b.peak)}';
      final tp = TextPainter(text: TextSpan(text: text, style: TextStyle(fontSize: 11.5, color: p.text, fontWeight: FontWeight.w600)), textDirection: TextDirection.ltr)..layout();
      final bx = (slot * (hi + 0.5) - tp.width / 2 - 8).clamp(0.0, math.max(0.0, size.width - tp.width - 16)).toDouble();
      final box = RRect.fromRectAndRadius(Rect.fromLTWH(bx, -2, tp.width + 16, tp.height + 8), const Radius.circular(8));
      canvas.drawRRect(box, Paint()..color = p.raised);
      canvas.drawRRect(box, Paint()..color = p.line..style = PaintingStyle.stroke);
      tp.paint(canvas, Offset(bx + 8, 2));
    }
  }

  void _text(Canvas c, String t, Offset at, double size, Color color, {bool center = false}) {
    final tp = TextPainter(text: TextSpan(text: t, style: TextStyle(fontSize: size, color: color)), textDirection: TextDirection.ltr)..layout();
    tp.paint(c, center ? Offset(at.dx - tp.width / 2, at.dy) : at);
  }

  @override
  bool shouldRepaint(_BucketPainter o) => o.hover != hover || o.w.buckets != w.buckets || o.p != p || o.w.color != w.color || o.w.limit != w.limit;
}
