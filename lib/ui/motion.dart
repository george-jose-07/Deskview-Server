import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../core/app_core.dart';
import '../core/theme.dart';

// Every animation in DeskView lives in this file or answers a click.
// "Reduce motion" in Settings turns all of them into plain, still changes.

/// Plays once, the first time it appears: fades in and settles a few pixels upward.
/// Used by the grid so a page builds up card by card. It never replays when the data refreshes.
class Appear extends StatefulWidget {
  const Appear({super.key, required this.child, this.delay = 0, this.dy = 14});
  final Widget child;
  final int delay; // milliseconds
  final double dy;
  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 460));
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (Prefs.reduceMotion) {
      _c.value = 1;
    } else if (widget.delay <= 0) {
      _c.forward();
    } else {
      _timer = Timer(Duration(milliseconds: widget.delay), () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (_, child) {
          final t = Curves.easeOutCubic.transform(_c.value);
          if (t >= 1) return child!;
          return Opacity(opacity: t, child: Transform.translate(offset: Offset(0, (1 - t) * widget.dy), child: child));
        },
      );
}

/// A number that counts up or down to its new value instead of jumping.
class CountText extends StatelessWidget {
  const CountText(this.value, {super.key, required this.format, this.style, this.ms = 650});
  final double value;
  final String Function(double) format;
  final TextStyle? style;
  final int ms;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween<double>(end: value),
        duration: motion(ms), curve: Curves.easeOutCubic,
        builder: (_, v, __) => Text(format(v), style: style, maxLines: 1, overflow: TextOverflow.clip, softWrap: false),
      );
}

/// A status light. While [active] a ring spreads from it slowly, like a beacon.
class Beacon extends StatefulWidget {
  const Beacon({super.key, required this.active, this.color, this.size = 10});
  final bool active;
  final Color? color;
  final double size;
  @override
  State<Beacon> createState() => _BeaconState();
}

class _BeaconState extends State<Beacon> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(Beacon old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.active && !Prefs.reduceMotion) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final color = widget.color ?? (widget.active ? p.good : p.muted);
    final s = widget.size;
    return SizedBox(
      width: s * 2.6, height: s * 2.6,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          final t = _c.value;
          return Stack(alignment: Alignment.center, children: [
            if (widget.active && !Prefs.reduceMotion)
              Container(
                width: s * (1 + 1.6 * t), height: s * (1 + 1.6 * t),
                decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.35 * (1 - t))),
              ),
            AnimatedContainer(
              duration: motion(240), width: s, height: s,
              decoration: BoxDecoration(shape: BoxShape.circle, color: widget.active ? color : Color.lerp(p.muted, p.panel, 0.4)),
            ),
          ]);
        },
      ),
    );
  }
}

/// The heartbeat line from the DeskView icon, drawn as a live trace.
/// A harder-working computer makes taller, faster beats; an idle one rests low and slow.
class PulseTrace extends StatefulWidget {
  const PulseTrace({super.key, required this.load, this.color, this.height});
  final double load; // 0 to 100
  final Color? color;
  final double? height; // null: fill the space it is given

  @override
  State<PulseTrace> createState() => _PulseTraceState();
}

class _PulseTraceState extends State<PulseTrace> with SingleTickerProviderStateMixin {
  final ValueNotifier<double> _phase = ValueNotifier<double>(0.85); // in beats
  Ticker? _ticker;
  Duration _last = Duration.zero;
  double _speed = 1; // beats per second, follows the load

  @override
  void initState() {
    super.initState();
    if (!Prefs.reduceMotion) {
      _ticker = createTicker((elapsed) {
        final dt = (elapsed - _last).inMicroseconds / 1e6;
        if (dt < 0.028) return; // about 35 frames a second is plenty for a line
        _last = elapsed;
        _speed += ((0.55 + widget.load.clamp(0, 100) / 100 * 1.1) - _speed) * math.min(1, dt * 1.5);
        _phase.value += dt * _speed;
      })..start();
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final color = widget.color ?? p.accent;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: widget.load.clamp(0, 100).toDouble()),
      duration: motion(900), curve: Curves.easeOut,
      builder: (_, load, __) => SizedBox(
        height: widget.height, width: double.infinity,
        child: CustomPaint(painter: _TracePainter(_phase, 0.3 + 0.7 * load / 100, color, p.line)),
      ),
    );
  }
}

class _TracePainter extends CustomPainter {
  _TracePainter(this.phase, this.amp, this.color, this.grid) : super(repaint: phase);
  final ValueNotifier<double> phase;
  final double amp;
  final Color color, grid;

  static double _g(double u, double mu, double sigma, double a) => a * math.exp(-math.pow((u - mu) / sigma, 2) / 2);

  /// One heartbeat, u from 0 to 1: small P bump, sharp Q-R-S spike, rounded T bump.
  static double _beat(double u) =>
      _g(u, 0.16, 0.035, 0.14) + _g(u, 0.30, 0.008, -0.16) + _g(u, 0.328, 0.011, 1.0) + _g(u, 0.356, 0.010, -0.3) + _g(u, 0.60, 0.05, 0.24);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final mid = size.height * 0.58;
    final scale = size.height * 0.5 * amp;
    final beatPx = math.max(150.0, size.width / 4);
    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), Paint()..color = grid..strokeWidth = 1);

    final head = size.width - 8;
    final path = Path();
    Offset? tip;
    for (var x = 0.0; x <= head; x += 2) {
      final beats = phase.value - (head - x) / beatPx;
      final u = beats - beats.floorToDouble();
      final y = mid - _beat(u) * scale;
      if (x == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
      tip = Offset(x, y);
    }
    final fade = ui.Gradient.linear(Offset.zero, Offset(size.width, 0), [color.withValues(alpha: 0), color, color], [0, 0.45, 1]);
    final glow = ui.Gradient.linear(Offset.zero, Offset(size.width, 0), [color.withValues(alpha: 0), color.withValues(alpha: 0.35), color.withValues(alpha: 0.35)], [0, 0.45, 1]);
    canvas.drawPath(
      path,
      Paint()..shader = glow..style = PaintingStyle.stroke..strokeWidth = 6..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawPath(path, Paint()..shader = fade..style = PaintingStyle.stroke..strokeWidth = 2.4..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
    if (tip != null) {
      canvas.drawCircle(tip, 5.5, Paint()..color = color.withValues(alpha: 0.25));
      canvas.drawCircle(tip, 3, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_TracePainter o) => o.amp != amp || o.color != color || o.grid != grid;
}

/// A loader for waiting on data: five bars rise and fall like a live meter.
/// Put it in a Center; it takes only the space it needs. With Reduce motion on, the bars stand still.
class DeskLoader extends StatefulWidget {
  const DeskLoader({super.key, this.label, this.size = 40, this.color});
  final String? label;
  final double size; // height of the tallest bar
  final Color? color; // defaults to the accent colour

  @override
  State<DeskLoader> createState() => _DeskLoaderState();
}

class _DeskLoaderState extends State<DeskLoader> with SingleTickerProviderStateMixin {
  static const _levels = [0.5, 0.85, 1.0, 0.7, 0.4];
  final ValueNotifier<double> _t = ValueNotifier<double>(0); // seconds since it appeared
  Ticker? _ticker;

  @override
  void initState() {
    super.initState();
    if (!Prefs.reduceMotion) _ticker = createTicker((elapsed) => _t.value = elapsed.inMicroseconds / 1e6)..start();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _t.dispose();
    super.dispose();
  }

  /// 0.25 to 1 and back. Each bar has its own speed and start, so the row never moves in lockstep.
  double _level(int i, double t) {
    final x = (t - i * 0.12) / ((520 + i * 70) / 1000);
    if (x < 0) return 0.25;
    final f = x % 2;
    return 0.25 + 0.75 * Curves.easeInOut.transform(f <= 1 ? f : 2 - f);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final size = widget.size, bw = size / 6;
    final still = _ticker == null;
    Widget bar(int i, double level) => SizedBox(
          width: bw, height: size,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: bw, height: size * level,
              decoration: BoxDecoration(color: widget.color ?? p.accent, borderRadius: BorderRadius.circular(bw / 2)),
            ),
          ),
        );
    Widget bars(double t) => Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < _levels.length; i++) ...[
              if (i > 0) SizedBox(width: bw * 0.7),
              bar(i, still ? _levels[i] : _level(i, t)),
            ],
          ],
        );
    return Semantics(
      label: widget.label ?? 'Loading',
      child: ExcludeSemantics(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          still ? bars(0) : ValueListenableBuilder<double>(valueListenable: _t, builder: (_, t, __) => bars(t)),
          if (widget.label != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(widget.label!, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: p.muted)),
            ),
        ]),
      ),
    );
  }
}
