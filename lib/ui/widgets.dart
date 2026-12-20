import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../core/app_core.dart';
import '../core/theme.dart';

// Small building blocks used on every page: buttons, fields, chips, tabs, switches, placeholders.

enum DvSize { sm, md, lg }

/// kind: primary, secondary, danger, ghost, link. All buttons of one size are exactly the same height.
class DvButton extends StatelessWidget {
  const DvButton(this.text, this.onPressed, {super.key, this.kind = 'secondary', this.size = DvSize.md, this.icon, this.expand = false});
  final String text, kind;
  final VoidCallback? onPressed;
  final DvSize size;
  final IconData? icon;
  final bool expand; // fill the width it is given

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final h = switch (size) { DvSize.sm => Dv.buttonSm, DvSize.md => Dv.button, DvSize.lg => Dv.buttonLg };
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Dv.radiusInner));
    final fixed = Size(expand ? double.infinity : 0, h);
    const pad = EdgeInsets.symmetric(horizontal: 18);
    final label = Row(mainAxisSize: MainAxisSize.min, children: [
      if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 8)],
      Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
    ]);
    switch (kind) {
      case 'primary':
        return FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: p.accent, foregroundColor: p.onAccent, disabledBackgroundColor: p.line,
            shape: shape, minimumSize: fixed, fixedSize: Size.fromHeight(h), padding: pad,
            textStyle: const TextStyle(fontWeight: FontWeight.w700),
          ),
          child: label,
        );
      case 'danger':
        return OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            foregroundColor: p.bad, side: BorderSide(color: Color.lerp(p.line, p.bad, 0.7)!),
            shape: shape, minimumSize: fixed, fixedSize: Size.fromHeight(h), padding: pad,
          ),
          child: label,
        );
      case 'ghost':
      case 'link':
        return TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            foregroundColor: kind == 'link' ? p.accent : p.muted, shape: shape, minimumSize: fixed,
            fixedSize: Size.fromHeight(h), padding: const EdgeInsets.symmetric(horizontal: 12),
          ),
          child: label,
        );
      default:
        return OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            foregroundColor: p.text, side: BorderSide(color: p.line), shape: shape,
            minimumSize: fixed, fixedSize: Size.fromHeight(h), padding: pad,
          ),
          child: label,
        );
    }
  }
}

class DvField extends StatefulWidget {
  const DvField({super.key, required this.controller, this.reveal = false, this.onSubmit, this.autofocus = false, this.onChanged, this.hint, this.icon, this.focusNode});
  final TextEditingController controller;
  final bool reveal, autofocus;
  final VoidCallback? onSubmit;
  final ValueChanged<String>? onChanged;
  final String? hint;
  final IconData? icon;
  final FocusNode? focusNode;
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
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      obscureText: widget.reveal && _hidden,
      onSubmitted: (_) => widget.onSubmit?.call(),
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        hintText: widget.hint,
        hintStyle: TextStyle(color: p.muted.withValues(alpha: 0.7)),
        prefixIcon: widget.icon == null ? null : Icon(widget.icon, size: 18, color: p.muted),
        suffixIcon: widget.reveal
            ? IconButton(
                tooltip: _hidden ? 'Show password' : 'Hide password',
                onPressed: () => setState(() => _hidden = !_hidden),
                icon: Icon(_hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded, size: 18, color: p.muted),
              )
            : null,
      ),
    );
  }
}

/// A drop-down with the same height as a text field.
class DvDrop<T> extends StatelessWidget {
  const DvDrop({super.key, required this.hint, required this.value, required this.items, required this.onChanged, this.label});
  final String hint;
  final T? value;
  final List<T> items;
  final ValueChanged<T?> onChanged;
  final String Function(T)? label;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<T>(
        value: value, isExpanded: true, hint: Text(hint), menuMaxHeight: 320,
        borderRadius: BorderRadius.circular(Dv.radiusInner),
        items: [for (final i in items) DropdownMenuItem(value: i, child: Text(label != null ? label!(i) : '$i'))],
        onChanged: onChanged,
      );
}

class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key, this.top = 14});
  final String text;
  final double top;
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Padding(padding: EdgeInsets.only(top: top, bottom: 6), child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.pal.muted))),
      );
}

/// A rounded label. [kind]: good, warn, bad, accent or muted. Always the same height.
class DvChip extends StatelessWidget {
  const DvChip(this.text, {super.key, this.kind = 'muted', this.small = false, this.dot = false, this.icon});
  final String text, kind;
  final bool small;
  final bool dot; // a small status light in front of the text
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final c = p.kind(kind);
    return Container(
      height: small ? 22 : 28,
      padding: EdgeInsets.symmetric(horizontal: small ? 9 : 12),
      decoration: BoxDecoration(color: p.tint(c, 0.16), borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (dot) ...[Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: c)), const SizedBox(width: 7)],
        if (icon != null) ...[Icon(icon, size: small ? 12 : 14, color: c), const SizedBox(width: 6)],
        Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: small ? 11 : 12)),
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
        shape: BoxShape.circle, color: p.tint(p.accent, 0.28),
        border: Border.all(color: p.tint(p.accent, 0.55)),
      ),
      child: Text(initials(name), style: displayStyle(size * 0.6, color: p.accent)),
    );
  }
}

/// Tabs on a rounded track with a pill that slides to the chosen tab. Every tab has the same width.
/// Pages stay alive while hidden, so text typed on one tab is still there when you come back.
class DvTabs extends StatefulWidget {
  const DvTabs({super.key, required this.labels, required this.pages, this.onChange, this.initial = 0, this.icons});
  final List<String> labels;
  final List<IconData>? icons;
  final List<Widget> pages;
  final ValueChanged<int>? onChange;
  final int initial;
  @override
  State<DvTabs> createState() => _DvTabsState();
}

class _DvTabsState extends State<DvTabs> with SingleTickerProviderStateMixin {
  late int index = widget.initial;
  late final AnimationController _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 260), value: 1);

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  void _pick(int i) {
    if (i == index) return;
    setState(() => index = i);
    if (!Prefs.reduceMotion) _fade.forward(from: 0);
    widget.onChange?.call(i);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final n = widget.labels.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 150.0 * n),
        child: Container(
          height: 44, padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: p.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.line)),
          child: Stack(children: [
            AnimatedAlign(
              duration: motion(300), curve: Curves.easeOutCubic,
              alignment: Alignment(n == 1 ? 0 : -1 + 2 * index / (n - 1), 0),
              child: FractionallySizedBox(
                widthFactor: 1 / n,
                child: Container(decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.tint(p.accent, 0.5)))),
              ),
            ),
            Row(children: [
              for (var i = 0; i < n; i++)
                Expanded(
                  child: Semantics(
                    button: true, selected: i == index, label: widget.labels[i], excludeSemantics: true,
                    child: InkWell(
                      onTap: () => _pick(i),
                      borderRadius: BorderRadius.circular(10),
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: motion(200),
                          style: TextStyle(fontSize: 13, color: i == index ? p.text : p.muted, fontWeight: i == index ? FontWeight.w700 : FontWeight.w500),
                          child: Text(widget.labels[i], maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
      ),
      const SizedBox(height: Dv.gap),
      Expanded(
        child: AnimatedBuilder(
          animation: _fade,
          builder: (_, child) {
            final t = Curves.easeOutCubic.transform(_fade.value);
            return Opacity(opacity: t, child: Transform.translate(offset: Offset(0, (1 - t) * 10), child: child));
          },
          child: IndexedStack(index: index, children: widget.pages),
        ),
      ),
    ]);
  }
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
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 3),
          Text(note, style: TextStyle(fontSize: 12.5, color: p.muted, height: 1.35)),
        ]),
      ),
      const SizedBox(width: 16),
      Switch(value: value, onChanged: onChanged),
    ]);
  }
}

// ---------- placeholders while something loads ----------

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

/// A shimmering placeholder. [w] and [h] may be [double.infinity] inside a bounded parent.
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
        duration: motion(280),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter, fit: StackFit.passthrough,
          children: [...previous, if (current != null) current],
        ),
        child: KeyedSubtree(key: ValueKey<bool>(loading), child: loading ? skeleton : child),
      );
}
