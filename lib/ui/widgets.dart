import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../core/app_core.dart';
import '../core/theme.dart';

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = 18, this.edge});
  final Widget child;
  final double padding;
  final Color? edge; // a coloured outline, for a panel that needs attention
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(color: p.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: edge ?? p.line, width: edge == null ? 1 : 1.5)),
      child: child,
    );
  }
}

/// A [Panel] you can click: the outline picks up the accent colour under the mouse or the keyboard focus.
class TapPanel extends StatefulWidget {
  const TapPanel({super.key, required this.child, required this.onTap, this.padding = 16, this.edge, this.tooltip});
  final Widget child;
  final VoidCallback onTap;
  final double padding;
  final Color? edge;
  final String? tooltip;
  @override
  State<TapPanel> createState() => _TapPanelState();
}

class _TapPanelState extends State<TapPanel> {
  bool _hover = false, _focus = false;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final lit = _hover || _focus;
    final edge = widget.edge ?? (lit ? Color.lerp(p.line, p.accent, 0.7)! : p.line);
    final card = Semantics(
      button: true, label: widget.tooltip,
      child: Material(
        color: lit ? Color.lerp(p.panel, p.accent, 0.04)! : p.panel,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(14),
          hoverColor: Colors.transparent,
          onHover: (v) => setState(() => _hover = v),
          onFocusChange: (v) => setState(() => _focus = v),
          mouseCursor: SystemMouseCursors.click,
          child: AnimatedContainer(
            duration: motion(140),
            padding: EdgeInsets.all(widget.padding),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: edge, width: widget.edge == null ? 1 : 1.5)),
            child: widget.child,
          ),
        ),
      ),
    );
    return widget.tooltip == null ? card : Tooltip(message: widget.tooltip!, waitDuration: const Duration(milliseconds: 700), child: card);
  }
}

/// kind: primary, secondary, danger, ghost, link
class DvButton extends StatelessWidget {
  const DvButton(this.text, this.onPressed, {super.key, this.kind = 'secondary', this.height = 38});
  final String text, kind;
  final VoidCallback? onPressed;
  final double height;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
    final size = Size(0, height);
    switch (kind) {
      case 'primary':
        return FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(backgroundColor: p.accent, foregroundColor: p.onAccent, disabledBackgroundColor: p.line,
              shape: shape, minimumSize: size, padding: const EdgeInsets.symmetric(horizontal: 18)),
          child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold)),
        );
      case 'danger':
        return OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(foregroundColor: p.bad, side: BorderSide(color: Color.lerp(p.line, p.bad, 0.7)!),
              shape: shape, minimumSize: size, padding: const EdgeInsets.symmetric(horizontal: 18)),
          child: Text(text),
        );
      case 'ghost':
      case 'link':
        return TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(foregroundColor: kind == 'link' ? p.accent : p.muted, shape: shape, minimumSize: size,
              padding: const EdgeInsets.symmetric(horizontal: 12)),
          child: Text(text),
        );
      default:
        return OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(foregroundColor: p.text, side: BorderSide(color: p.line), shape: shape,
              minimumSize: size, padding: const EdgeInsets.symmetric(horizontal: 18)),
          child: Text(text),
        );
    }
  }
}

class DvField extends StatefulWidget {
  const DvField({super.key, required this.controller, this.reveal = false, this.onSubmit, this.autofocus = false, this.onChanged});
  final TextEditingController controller;
  final bool reveal, autofocus;
  final VoidCallback? onSubmit;
  final ValueChanged<String>? onChanged;
  @override
  State<DvField> createState() => _DvFieldState();
}

class _DvFieldState extends State<DvField> {
  bool _hidden = true;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return TextField(
      controller: widget.controller,
      autofocus: widget.autofocus,
      obscureText: widget.reveal && _hidden,
      onSubmitted: (_) => widget.onSubmit?.call(),
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        suffixIcon: widget.reveal
            ? TextButton(onPressed: () => setState(() => _hidden = !_hidden), child: Text(_hidden ? 'Show' : 'Hide', style: TextStyle(color: p.muted, fontSize: 12)))
            : null,
      ),
    );
  }
}

class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key, this.top = 14});
  final String text;
  final double top;
  @override
  Widget build(BuildContext context) =>
      Padding(padding: EdgeInsets.only(top: top, bottom: 4), child: Text(text, style: TextStyle(fontSize: 12, color: context.pal.muted)));
}

class DvChip extends StatelessWidget {
  const DvChip(this.text, {super.key, this.kind = 'muted', this.small = false, this.dot = false});
  final String text, kind;
  final bool small;
  final bool dot; // a small status light in front of the text
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final c = p.kind(kind);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 11, vertical: small ? 3 : 5),
      decoration: BoxDecoration(color: Color.lerp(p.panel, c, 0.16), borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (dot) ...[Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: c)), const SizedBox(width: 7)],
        Text(text, style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: small ? 11 : 12)),
      ]),
    );
  }
}

String initials(String name) {
  final parts = name.trim().split(RegExp(r'[\s@._-]+')).where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts[0][0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 38});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      width: size, height: size, alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle, color: Color.lerp(p.panel, p.accent, 0.28),
        border: Border.all(color: Color.lerp(p.panel, p.accent, 0.55)!),
      ),
      child: Text(initials(name), style: displayStyle(size * 0.6, color: p.accent)),
    );
  }
}

/// Underlined tabs with one page per tab (pages stay alive while hidden).
class DvTabs extends StatefulWidget {
  const DvTabs({super.key, required this.labels, required this.pages, this.onChange, this.initial = 0});
  final List<String> labels;
  final List<Widget> pages;
  final ValueChanged<int>? onChange;
  final int initial;
  @override
  State<DvTabs> createState() => _DvTabsState();
}

class _DvTabsState extends State<DvTabs> {
  late int index = widget.initial;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final n = widget.labels.length;
    return Column(children: [
      Row(children: [
        for (var i = 0; i < n; i++)
          Expanded(
            child: InkWell(
              onTap: () {
                setState(() => index = i);
                widget.onChange?.call(i);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Center(
                  child: Text(widget.labels[i],
                      style: TextStyle(color: i == index ? p.text : p.muted, fontWeight: i == index ? FontWeight.bold : FontWeight.normal)),
                ),
              ),
            ),
          ),
      ]),
      Container(
        height: 2, color: p.line,
        child: AnimatedAlign(
          duration: motion(240), curve: Curves.easeOutCubic,
          alignment: Alignment(n == 1 ? 0 : -1 + 2 * index / (n - 1), 0),
          child: FractionallySizedBox(widthFactor: 1 / n, child: Container(height: 2, color: p.accent)),
        ),
      ),
      const SizedBox(height: 14),
      Expanded(child: IndexedStack(index: index, children: widget.pages)),
    ]);
  }
}

/// The heartbeat line from the app icon: flat and grey when off, it draws itself in green when on.
class Pulse extends StatefulWidget {
  const Pulse({super.key, required this.active});
  final bool active;
  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 700), value: 1);
  @override
  void didUpdateWidget(Pulse old) {
    super.didUpdateWidget(old);
    if (widget.active != old.active) {
      if (widget.active && !Prefs.reduceMotion) {
        c.forward(from: 0);
      } else {
        c.value = 1;
      }
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AnimatedBuilder(
      animation: c,
      builder: (_, __) => CustomPaint(size: const Size(200, 72), painter: _PulsePainter(widget.active, Curves.easeOutCubic.transform(c.value), p)),
    );
  }
}

class _PulsePainter extends CustomPainter {
  _PulsePainter(this.active, this.t, this.p);
  final bool active;
  final double t;
  final Pal p;
  static const pts = [Offset(318, 470), Offset(414, 470), Offset(458, 372), Offset(522, 566), Offset(580, 416), Offset(618, 470), Offset(706, 470)];

  @override
  void paint(Canvas canvas, Size s) {
    final minX = pts.map((e) => e.dx).reduce(math.min), maxX = pts.map((e) => e.dx).reduce(math.max);
    final minY = pts.map((e) => e.dy).reduce(math.min), maxY = pts.map((e) => e.dy).reduce(math.max);
    final scale = math.min((s.width - 12) / (maxX - minX), (s.height - 12) / (maxY - minY));
    final ox = (s.width - (maxX - minX) * scale) / 2 - minX * scale, oy = (s.height - (maxY - minY) * scale) / 2 - minY * scale;
    final scaled = [for (final e in pts) Offset(e.dx * scale + ox, e.dy * scale + oy)];
    final progress = t * (scaled.length - 1);
    final whole = progress.floor();
    final path = Path()..moveTo(scaled[0].dx, scaled[0].dy);
    for (var i = 1; i <= whole && i < scaled.length; i++) {
      path.lineTo(scaled[i].dx, scaled[i].dy);
    }
    if (whole < scaled.length - 1) {
      final a = scaled[whole], b = scaled[whole + 1], f = progress - whole;
      path.lineTo(a.dx + (b.dx - a.dx) * f, a.dy + (b.dy - a.dy) * f);
    }
    Paint line(Color c, double w) => Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = w..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    if (active) canvas.drawPath(path, line(Color.lerp(p.panel, p.good, 0.2)!, 10));
    canvas.drawPath(path, line(active ? p.good : Color.lerp(p.muted, p.panel, 0.45)!, 4));
  }

  @override
  bool shouldRepaint(_PulsePainter o) => o.t != t || o.active != active || o.p != p;
}

class Ring extends StatelessWidget {
  const Ring(this.value, {super.key, this.size = 82});
  final double value;
  final double size;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value.clamp(0, 100).toDouble()),
      duration: motion(650), curve: Curves.easeOutCubic,
      builder: (_, v, __) => CustomPaint(
        size: Size(size, size), painter: _RingPainter(v, p),
        child: SizedBox(width: size, height: size, child: Center(child: Text('${v.round()}%', style: displayStyle(size * 0.3, color: p.text)))),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.v, this.p);
  final double v;
  final Pal p;
  @override
  void paint(Canvas canvas, Size s) {
    const t = 9.0;
    final rect = Rect.fromLTWH(t / 2 + 2, t / 2 + 2, s.width - t - 4, s.height - t - 4);
    canvas.drawArc(rect, 0, math.pi * 2, false, Paint()..color = p.line..style = PaintingStyle.stroke..strokeWidth = t);
    if (v > 0.3) {
      final c = v < 60 ? p.good : (v < 85 ? p.warn : p.bad);
      canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * math.min(0.9999, v / 100), false,
          Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = t);
    }
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.v != v || o.p != p;
}

/// A scrolling two-series line chart (download / upload).
class Spark extends StatelessWidget {
  const Spark({super.key, required this.a, required this.b, this.height = 56});
  final List<double> a, b;
  final double height;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(double.infinity, height), painter: _SparkPainter(a, b, context.pal));
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.a, this.b, this.p);
  final List<double> a, b;
  final Pal p;
  static const history = 60;
  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawLine(Offset(0, s.height - 1), Offset(s.width, s.height - 1), Paint()..color = p.line);
    final top = math.max(1.0, math.max(a.fold(0.0, math.max), b.fold(0.0, math.max)));
    void series(List<double> d, Color c) {
      if (d.length < 2) return;
      final pts = [
        for (var i = 0; i < d.length; i++) Offset(s.width * (history - d.length + i) / (history - 1), 4 + (s.height - 8) * (1 - d[i] / top))
      ];
      final fill = Path()..moveTo(pts.first.dx, s.height - 1);
      for (final o in pts) {
        fill.lineTo(o.dx, o.dy);
      }
      fill.lineTo(pts.last.dx, s.height - 1);
      canvas.drawPath(fill, Paint()..color = Color.lerp(p.panel, c, 0.14)!);
      final line = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final o in pts.skip(1)) {
        line.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(line, Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = 2..strokeJoin = StrokeJoin.round);
    }

    series(a, p.series2);
    series(b, p.series1);
  }

  @override
  bool shouldRepaint(_SparkPainter o) => true;
}

/// One clock for every placeholder on screen, so they all sweep in step.
/// It only ticks while at least one [Skeleton] is showing.
class _ShimmerClock extends ChangeNotifier {
  _ShimmerClock._();
  static final instance = _ShimmerClock._();
  static const _periodMs = 1500;

  Ticker? _ticker;
  int _listeners = 0;
  double value = 0; // 0 to 1, restarts every sweep

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _listeners++;
    _ticker ??= Ticker((elapsed) {
      value = (elapsed.inMilliseconds % _periodMs) / _periodMs;
      notifyListeners();
    })..start();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (_listeners > 0) _listeners--;
    if (_listeners == 0) {
      _ticker?.dispose();
      _ticker = null;
    }
  }
}

/// Slides a gradient sideways by a fraction of the box width.
class _Sweep extends GradientTransform {
  const _Sweep(this.slide);
  final double slide;
  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) => Matrix4.translationValues(bounds.width * slide, 0, 0);
}

/// A shimmering placeholder while something loads. [w] may be [double.infinity] inside a bounded parent.
/// With "Reduce motion" on it is a plain, still block.
class Skeleton extends StatelessWidget {
  const Skeleton(this.w, this.h, {super.key, this.radius = 6});
  final double w, h, radius;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final base = Color.lerp(p.panel, p.line, 0.9)!;
    final glint = p.dark ? Color.lerp(p.line, p.muted, 0.22)! : Color.lerp(p.line, Colors.white, 0.6)!;
    final shape = BorderRadius.circular(radius);
    if (Prefs.reduceMotion) {
      return Container(width: w, height: h, decoration: BoxDecoration(color: base, borderRadius: shape));
    }
    return ListenableBuilder(
      listenable: _ShimmerClock.instance,
      builder: (_, __) => Container(
        width: w, height: h,
        decoration: BoxDecoration(
          borderRadius: shape,
          gradient: LinearGradient(
            colors: [base, glint, base],
            stops: const [0.35, 0.5, 0.65],
            transform: _Sweep(-1.2 + 2.4 * _ShimmerClock.instance.value),
          ),
        ),
      ),
    );
  }
}

/// Shows [skeleton] while [loading], then fades into [child]. Both fill the same space.
class Loadable extends StatelessWidget {
  const Loadable({super.key, required this.loading, required this.skeleton, required this.child});
  final bool loading;
  final Widget skeleton, child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: motion(260),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter, fit: StackFit.passthrough,
          children: [...previous, if (current != null) current],
        ),
        child: KeyedSubtree(key: ValueKey<bool>(loading), child: loading ? skeleton : child),
      );
}

class SwitchRow extends StatelessWidget {
  const SwitchRow({super.key, required this.title, required this.note, required this.value, required this.onChanged});
  final String title, note;
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 2),
          Text(note, style: TextStyle(fontSize: 12, color: p.muted)),
        ]),
      ),
      const SizedBox(width: 16),
      Switch(value: value, onChanged: onChanged),
    ]);
  }
}
