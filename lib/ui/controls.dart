import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_core.dart';
import '../core/theme.dart';
import 'bento.dart';

// ---------- small text helpers ----------

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _two(int v) => v.toString().padLeft(2, '0');

String clockText(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

/// "Today 14:02", "Yesterday 09:15", "Mon 14:02" (this week) or "12 Dec 14:02".
String whenText(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = today.difference(day).inDays;
  final clock = clockText(t);
  if (diff == 0) return 'Today $clock';
  if (diff == 1) return 'Yesterday $clock';
  if (diff > 1 && diff < 7) return '${_days[t.weekday - 1]} $clock';
  return '${t.day} ${_months[t.month - 1]} $clock';
}

String dateText(DateTime t) => '${t.day} ${_months[t.month - 1]}';
String monthYearText(DateTime t) => '${_months[t.month - 1]} ${t.year}';
String weekdayText(DateTime t) => _days[t.weekday - 1];

/// "45 s", "3 min", "2 h 10 min".
String durationText(int seconds) {
  if (seconds < 60) return '$seconds s';
  final m = seconds ~/ 60;
  if (m < 60) return '$m min';
  final h = m ~/ 60, rest = m % 60;
  return rest == 0 ? '$h h' : '$h h $rest min';
}

String percentText(num v) => '${v.round()}%';

// ---------- settings layout ----------

/// A titled block of settings. The rows share one card and are separated by hairlines.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, this.title, this.note, required this.children});
  final String? title, note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(bottom: Dv.gap + 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
            child: Text(title!, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10, right: 4),
            child: Text(note!, style: TextStyle(fontSize: 12.5, color: p.muted, height: 1.4)),
          )
        else
          const SizedBox(height: 6),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: p.panel, borderRadius: BorderRadius.circular(Dv.radius), border: Border.all(color: p.line)),
          child: Column(children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: p.line),
              children[i],
            ],
          ]),
        ),
      ]),
    );
  }
}

/// One setting: a title and a plain-language note on the left, the control on the right.
/// [below] is for a wide control (a slider, a list) that needs the full width under the text.
/// Every row is at least 72 px tall, so a settings page reads as one even column.
class SettingRow extends StatelessWidget {
  const SettingRow({super.key, required this.title, this.note, this.trailing, this.below, this.dim = false});
  final String title;
  final String? note;
  final Widget? trailing, below;
  final bool dim; // greyed out because another setting turns this one off

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AnimatedOpacity(
      duration: motion(160),
      opacity: dim ? 0.55 : 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (note != null) ...[
                    const SizedBox(height: 3),
                    Text(note!, style: TextStyle(fontSize: 12.5, color: p.muted, height: 1.4)),
                  ],
                ]),
              ),
              if (trailing != null) ...[const SizedBox(width: 20), trailing!],
            ]),
            if (below != null) ...[const SizedBox(height: 12), below!],
          ]),
        ),
      ),
    );
  }
}

/// Pills on a track where exactly one is selected (like 1 / 3 / 6 / 12 months). A highlight slides to the chosen one.
/// Every pill has the same width.
class DvSegments<T> extends StatelessWidget {
  const DvSegments({super.key, required this.options, required this.value, required this.onChanged, this.enabled = true, this.segmentWidth = 84});
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool enabled;
  final double segmentWidth;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final index = options.indexWhere((o) => o.$1 == value).clamp(0, options.length - 1).toInt();
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: p.background, borderRadius: BorderRadius.circular(Dv.radiusInner), border: Border.all(color: p.line)),
      child: SizedBox(
        width: segmentWidth * options.length, height: Dv.buttonSm,
        child: Stack(children: [
          AnimatedPositioned(
            duration: motion(260), curve: Curves.easeOutCubic,
            left: index * segmentWidth, top: 0, bottom: 0, width: segmentWidth,
            child: Container(decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(9), border: Border.all(color: p.tint(p.accent, 0.5)))),
          ),
          Row(children: [
            for (final o in options)
              SizedBox(
                width: segmentWidth,
                child: Semantics(
                  button: true, selected: o.$1 == value, label: o.$2, excludeSemantics: true,
                  child: InkWell(
                    onTap: enabled ? () => onChanged(o.$1) : null,
                    borderRadius: BorderRadius.circular(9),
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: motion(180),
                        style: TextStyle(fontSize: 12.5, color: o.$1 == value ? p.text : p.muted, fontWeight: o.$1 == value ? FontWeight.w700 : FontWeight.w500),
                        child: Text(o.$2, maxLines: 1),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// One figure with a small label. A card one grid row tall, for the strip of numbers at the top of a detail view.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.note, this.color});
  final String label, value;
  final String? note;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Tile(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontSize: 12.5, color: p.muted)),
        const SizedBox(height: 4),
        Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: displayStyle(36, color: color ?? p.text)),
        const SizedBox(height: 4),
        SizedBox(height: 15, child: note == null ? null : Text(note!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: p.muted))),
      ]),
    );
  }
}

/// Text for "nothing here yet" moments. Says what the empty space is and what to do. Centred in the space it is given.
class EmptyNote extends StatelessWidget {
  const EmptyNote(this.title, this.text, {super.key, this.icon = Icons.inbox_rounded, this.action});
  final String title, text;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 52, height: 52,
              decoration: BoxDecoration(color: p.tint(p.muted, 0.12), borderRadius: BorderRadius.circular(16)),
              child: Icon(icon, size: 26, color: p.muted),
            ),
            const SizedBox(width: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(text, style: TextStyle(fontSize: 12.5, color: p.muted, height: 1.4)),
                if (action != null) ...[const SizedBox(height: 10), action!],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------- the limit control ----------

/// Shows live usage (the filled bar) and the limit (the handle) on the same 0 to 100% scale,
/// so you can see how close you normally get before you choose where to set it.
/// Drag the handle, click the bar, or use the arrow keys (Shift for steps of 5).
class LimitBar extends StatefulWidget {
  const LimitBar({super.key, required this.limit, required this.usage, required this.enabled, required this.onChanged, required this.onChangeEnd});
  final int limit;
  final double? usage; // null: no reading (no GPU)
  final bool enabled;
  final ValueChanged<int> onChanged; // while dragging
  final ValueChanged<int> onChangeEnd; // when let go: save it

  @override
  State<LimitBar> createState() => _LimitBarState();
}

class _LimitBarState extends State<LimitBar> {
  bool _focus = false, _drag = false;

  int _clamp(num v) => v.round().clamp(Prefs.minLimit, Prefs.maxLimit).toInt();

  void _setFrom(double dx, double width) => widget.onChanged(_clamp(dx / width * 100));

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (!widget.enabled || e is KeyUpEvent) return KeyEventResult.ignored;
    final step = HardwareKeyboard.instance.isShiftPressed ? 5 : 1;
    int? next;
    if (e.logicalKey == LogicalKeyboardKey.arrowLeft || e.logicalKey == LogicalKeyboardKey.arrowDown) next = _clamp(widget.limit - step);
    if (e.logicalKey == LogicalKeyboardKey.arrowRight || e.logicalKey == LogicalKeyboardKey.arrowUp) next = _clamp(widget.limit + step);
    if (next == null) return KeyEventResult.ignored;
    widget.onChanged(next);
    widget.onChangeEnd(next);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final on = widget.enabled;
    final usage = widget.usage;
    final over = usage != null && usage > widget.limit;
    final fill = !on ? p.muted : (over ? p.bad : p.accent);

    return Semantics(
      slider: true, enabled: on, value: '${widget.limit}%', label: 'Limit',
      onIncrease: on ? () { final v = _clamp(widget.limit + 1); widget.onChanged(v); widget.onChangeEnd(v); } : null,
      onDecrease: on ? () { final v = _clamp(widget.limit - 1); widget.onChanged(v); widget.onChangeEnd(v); } : null,
      child: Focus(
        onFocusChange: (f) => setState(() => _focus = f),
        onKeyEvent: _key,
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          final x = widget.limit / 100 * w;
          return MouseRegion(
            cursor: on ? SystemMouseCursors.resizeLeftRight : SystemMouseCursors.basic,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: on ? (d) => _setFrom(d.localPosition.dx, w) : null,
              onTapUp: on ? (_) => widget.onChangeEnd(widget.limit) : null,
              onHorizontalDragStart: on ? (_) => setState(() => _drag = true) : null,
              onHorizontalDragUpdate: on ? (d) => _setFrom(d.localPosition.dx, w) : null,
              onHorizontalDragEnd: on ? (_) { setState(() => _drag = false); widget.onChangeEnd(widget.limit); } : null,
              child: SizedBox(
                height: 44, width: double.infinity,
                child: Stack(clipBehavior: Clip.none, children: [
                  // the track, and what is used right now
                  Positioned(
                    left: 0, right: 0, top: 12,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: Container(
                        height: 10, color: p.line,
                        child: usage == null
                            ? null
                            : TweenAnimationBuilder<double>(
                                tween: Tween<double>(end: usage.clamp(0, 100) / 100),
                                duration: motion(500), curve: Curves.easeOutCubic,
                                builder: (_, f, __) => FractionallySizedBox(
                                  alignment: Alignment.centerLeft, widthFactor: f,
                                  child: Container(color: fill.withValues(alpha: on ? 0.9 : 0.5)),
                                ),
                              ),
                      ),
                    ),
                  ),
                  // the part of the scale that counts as an alert
                  Positioned(
                    left: x, right: 0, top: 12,
                    child: IgnorePointer(child: Container(height: 10, decoration: BoxDecoration(
                      color: (on ? p.bad : p.muted).withValues(alpha: 0.13),
                      borderRadius: const BorderRadius.horizontal(right: Radius.circular(5)),
                    ))),
                  ),
                  // the handle
                  Positioned(
                    left: x - 7, top: 4,
                    child: AnimatedContainer(
                      duration: motion(120),
                      width: 14, height: 26,
                      decoration: BoxDecoration(
                        color: on ? p.text : p.muted,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: p.panel, width: 2),
                        boxShadow: _focus || _drag ? [BoxShadow(color: p.accent.withValues(alpha: 0.5), blurRadius: 0, spreadRadius: 3)] : const [],
                      ),
                    ),
                  ),
                  for (final t in const [0, 25, 50, 75, 100])
                    Positioned(
                      left: (t / 100 * w) - 14, width: 28, top: 31,
                      child: IgnorePointer(child: Text('$t', textAlign: TextAlign.center, style: TextStyle(fontSize: 10, color: p.muted))),
                    ),
                ]),
              ),
            ),
          );
        }),
      ),
    );
  }
}
