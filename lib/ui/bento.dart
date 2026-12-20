import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../core/app_core.dart';
import '../core/theme.dart';
import 'motion.dart';

// The page grid. Every card sits on the same rows, so cards next to each other always have the
// same height and the same top and bottom edge. This replaces the old "each card as tall as its
// content" layout.
//
// The grid has 12 columns on a wide window, 6 on a medium one and 2 on a narrow one.
// A card says how many of the 12 columns it takes ([BentoTile.w]) and how many grid rows tall it is.

class BentoTile {
  const BentoTile(this.child, {this.w = 4, this.m, this.n = 2, this.rows = 2});
  final Widget child;
  final int w; // columns of 12 (wide window)
  final int? m; // columns of 6 (medium window). Default: full width for w >= 8, otherwise half.
  final int n; // columns of 2 (narrow window). Default: full width.
  final int rows; // height in grid rows
}

class Bento extends StatelessWidget {
  const Bento(this.tiles, {super.key, this.unit = Dv.unit, this.gap = Dv.gap});
  final List<BentoTile> tiles;
  final double unit, gap;

  static int columnsFor(double width) => width >= 860 ? 12 : (width >= 560 ? 6 : 2);

  /// How many grid rows a card needs for [contentHeight] pixels of content (header and padding included).
  static int rowsFor(double contentHeight, {bool header = true}) {
    final chrome = Dv.pad * 2 + (header ? Dv.headerH + 8 : 0);
    return (((chrome + contentHeight + Dv.gap) / (Dv.unit + Dv.gap)).ceil()).clamp(1, 12).toInt();
  }

  @override
  Widget build(BuildContext context) {
    if (tiles.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth;
      final cols = columnsFor(width);
      final colW = (width - gap * (cols - 1)) / cols;
      final taken = <List<bool>>[];

      bool free(int r, int c, int span, int rows) {
        for (var y = r; y < r + rows; y++) {
          if (y >= taken.length) continue;
          for (var x = c; x < c + span; x++) {
            if (taken[y][x]) return false;
          }
        }
        return true;
      }

      void take(int r, int c, int span, int rows) {
        while (taken.length < r + rows) {
          taken.add(List<bool>.filled(cols, false));
        }
        for (var y = r; y < r + rows; y++) {
          for (var x = c; x < c + span; x++) {
            taken[y][x] = true;
          }
        }
      }

      final placed = <Widget>[];
      for (var i = 0; i < tiles.length; i++) {
        final t = tiles[i];
        final wanted = switch (cols) { 12 => t.w, 6 => t.m ?? (t.w >= 8 ? 6 : 3), _ => t.n };
        final span = wanted.clamp(1, cols).toInt();
        var row = 0, col = 0;
        search:
        for (var r = 0;; r++) {
          for (var c = 0; c + span <= cols; c++) {
            if (free(r, c, span, t.rows)) {
              row = r;
              col = c;
              break search;
            }
          }
        }
        take(row, col, span, t.rows);
        placed.add(Positioned(
          key: ValueKey('bento$i'),
          left: col * (colW + gap), top: row * (unit + gap),
          width: span * colW + (span - 1) * gap,
          height: t.rows * unit + (t.rows - 1) * gap,
          child: Appear(delay: (i * 45).clamp(0, 420).toInt(), child: t.child),
        ));
      }
      final height = taken.length * unit + (taken.length - 1) * gap;
      return SizedBox(width: width, height: height, child: Stack(clipBehavior: Clip.none, children: placed));
    });
  }
}

/// Icon in a small tinted box, a title, and room on the right. Always the same height.
class TileHeader extends StatelessWidget {
  const TileHeader({super.key, this.icon, required this.title, this.trailing, this.color});
  final IconData? icon;
  final String title;
  final Widget? trailing;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final c = color ?? p.accent;
    return SizedBox(
      height: Dv.headerH,
      child: Row(children: [
        if (icon != null) ...[
          Container(
            width: Dv.headerH, height: Dv.headerH,
            decoration: BoxDecoration(color: p.tint(c, 0.16), borderRadius: BorderRadius.circular(9)),
            child: Icon(icon, size: 16, color: c),
          ),
          const SizedBox(width: 10),
        ],
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
        if (trailing != null) ...[const SizedBox(width: 12), Expanded(child: Align(alignment: Alignment.centerRight, child: trailing))] else const Spacer(),
      ]),
    );
  }
}

/// What every card sits on. Solid by default. With frosted glass on ([Prefs.glass]) the colour turns
/// see-through and everything behind the card is blurred, which is why [GlassBackdrop] sits behind the pages.
/// [clip] rounds the corners of the content when the card is solid (glass always clips).
class Surface extends StatelessWidget {
  const Surface({
    super.key, required this.color, required this.child, this.edge, this.edgeWidth = 1, this.radius = Dv.radius,
    this.shadow = const [], this.duration = Duration.zero, this.curve = Curves.linear, this.clip = false,
  });
  final Color color;
  final Color? edge; // null: the normal outline
  final double edgeWidth, radius;
  final List<BoxShadow> shadow;
  final Duration duration;
  final Curve curve;
  final bool clip;
  final Widget child;

  static const double blur = 28;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final glass = Prefs.glass;
    final inner = BorderRadius.circular(radius - edgeWidth > 0 ? radius - edgeWidth : 0.0);
    Widget body = child;
    if (glass) {
      body = ClipRRect(
        borderRadius: inner,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: AnimatedContainer(
            duration: duration, curve: curve, color: p.glassOf(color),
            // a faint light sheen from the top-left corner, like light catching the glass
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft, end: Alignment.bottomRight,
                  colors: [Color(p.dark ? 0x17FFFFFF : 0x73FFFFFF), const Color(0x00FFFFFF)],
                  stops: const [0, 0.6],
                ),
              ),
              child: child,
            ),
          ),
        ),
      );
    } else if (clip) {
      body = ClipRRect(borderRadius: inner, child: child);
    }
    return AnimatedContainer(
      duration: duration, curve: curve,
      decoration: BoxDecoration(
        color: glass ? null : color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: edge ?? (glass ? p.glassEdge : p.line), width: edgeWidth),
        boxShadow: shadow,
      ),
      child: body,
    );
  }
}

/// Soft pools of the accent colour behind every page, so frosted cards have something to blur.
/// Only shown when [Prefs.glass] is on.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final a = p.dark ? 0.34 : 0.30;
    Widget glow(Alignment at, double radius, Color c) => Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(gradient: RadialGradient(center: at, radius: radius, colors: [c, c.withValues(alpha: 0)])),
          ),
        );
    return IgnorePointer(
      child: RepaintBoundary(
        child: Stack(fit: StackFit.expand, children: [
          glow(const Alignment(-0.9, -0.85), 0.95, p.accent.withValues(alpha: a)),
          glow(const Alignment(1.0, -0.25), 0.8, Color.lerp(p.accent, p.series1, 0.55)!.withValues(alpha: a * 0.7)),
          glow(const Alignment(0.25, 1.05), 0.95, p.accent.withValues(alpha: a * 0.8)),
        ]),
      ),
    );
  }
}

/// The card every page is made of. One radius, one border, one padding.
/// With [wrap] false (the default) it fills the grid cell it is put in and the body takes the rest of its height.
/// With [wrap] true it is only as tall as its content, for use inside a scrolling column.
class Tile extends StatelessWidget {
  const Tile({
    super.key, required this.child, this.icon, this.title, this.trailing, this.iconColor,
    this.pad = Dv.pad, this.edge, this.wrap = false, this.color,
  });
  final Widget child;
  final IconData? icon;
  final String? title;
  final Widget? trailing;
  final Color? iconColor, edge, color;
  final double pad;
  final bool wrap;

  bool get _hasHeader => title != null;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final body = wrap ? child : Expanded(child: child);
    return Surface(
      duration: motion(200),
      color: color ?? p.panel,
      edge: edge, edgeWidth: edge == null ? 1 : 1.5,
      child: Padding(
        padding: EdgeInsets.all(pad),
        child: Column(
          mainAxisSize: wrap ? MainAxisSize.min : MainAxisSize.max,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_hasHeader) ...[TileHeader(icon: icon, title: title!, trailing: trailing, color: iconColor), const SizedBox(height: 10)],
            body,
          ],
        ),
      ),
    );
  }
}

/// A [Tile] you can click. Under the mouse or the keyboard focus it lifts slightly and the outline takes the accent colour.
class TapTile extends StatefulWidget {
  const TapTile({
    super.key, required this.child, required this.onTap, this.icon, this.title, this.trailing, this.iconColor,
    this.edge, this.tooltip, this.pad = Dv.pad,
  });
  final Widget child;
  final VoidCallback onTap;
  final IconData? icon;
  final String? title;
  final Widget? trailing;
  final Color? iconColor, edge;
  final String? tooltip;
  final double pad;

  @override
  State<TapTile> createState() => _TapTileState();
}

class _TapTileState extends State<TapTile> {
  bool _hover = false, _focus = false;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final lit = _hover || _focus;
    final rest = Prefs.glass ? p.glassEdge : p.line;
    final edge = widget.edge ?? (lit ? Color.lerp(rest, p.accent, 0.75)! : rest);
    Widget card = Surface(
      duration: motion(180), curve: Curves.easeOut,
      color: lit ? Color.lerp(p.panel, p.accent, 0.035)! : p.panel,
      edge: edge, edgeWidth: widget.edge == null ? 1 : 1.5,
      shadow: lit ? [BoxShadow(color: p.accent.withValues(alpha: p.dark ? 0.16 : 0.14), blurRadius: 16, offset: const Offset(0, 4))] : const [],
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(Dv.radius),
          hoverColor: Colors.transparent,
          onHover: (v) => setState(() => _hover = v),
          onFocusChange: (v) => setState(() => _focus = v),
          mouseCursor: SystemMouseCursors.click,
          child: Padding(
            padding: EdgeInsets.all(widget.pad),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (widget.title != null) ...[
                TileHeader(
                  icon: widget.icon, title: widget.title!, color: widget.iconColor,
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (widget.trailing != null) Flexible(child: widget.trailing!),
                    const SizedBox(width: 8),
                    AnimatedSlide(
                      duration: motion(180), offset: lit ? const Offset(0.12, -0.12) : Offset.zero,
                      child: Icon(Icons.north_east_rounded, size: 15, color: lit ? p.accent : p.muted),
                    ),
                  ]),
                ),
                const SizedBox(height: 10),
              ],
              Expanded(child: widget.child),
            ]),
          ),
        ),
      ),
    );
    card = Semantics(button: true, label: widget.tooltip, child: card);
    return widget.tooltip == null ? card : Tooltip(message: widget.tooltip!, child: card);
  }
}

/// Equal cells in a wrapping grid. Every cell has the same width and the same fixed [height].
class EqualGrid extends StatelessWidget {
  const EqualGrid({super.key, required this.children, required this.height, this.columns, this.minCellWidth = 160, this.gap = 10});
  final List<Widget> children;
  final double height, minCellWidth, gap;
  final int? columns; // fixed column count; otherwise as many as fit

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    final cols = (columns ?? ((box.maxWidth + gap) / (minCellWidth + gap)).floor()).clamp(1, 12).toInt();
    final w = (box.maxWidth - gap * (cols - 1)) / cols;
    return Wrap(spacing: gap, runSpacing: gap, children: [for (final c in children) SizedBox(width: w, height: height, child: c)]);
  });
}
