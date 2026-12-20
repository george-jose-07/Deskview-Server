import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'fx.dart';

/// Title bar + body used by every page next to the side panel.
class PageFrame extends StatelessWidget {
  const PageFrame({super.key, required this.title, this.subtitle, this.trailing, required this.child, this.scroll = true, this.onBack});
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final bool scroll; // false when the body brings its own scrolling (tabs)
  final VoidCallback? onBack; // shows a back button in front of the title

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (onBack != null)
            Padding(
              padding: const EdgeInsets.only(right: 12, bottom: 2),
              child: IconButton.outlined(
                tooltip: 'Back to Home', onPressed: onBack,
                icon: const Icon(Icons.arrow_back_rounded, size: 20),
                style: IconButton.styleFrom(side: BorderSide(color: p.line), foregroundColor: p.text),
              ),
            ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: displayStyle(40, color: p.text)).enter(dy: 0.15),
              if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(subtitle!, style: TextStyle(color: p.muted))),
            ]),
          ),
          if (trailing != null) trailing!,
        ]),
        const SizedBox(height: 16),
        Expanded(child: scroll ? SingleChildScrollView(padding: const EdgeInsets.only(right: 6), child: child) : child),
      ]),
    );
  }
}

/// Two panels side by side when there is room, stacked when there is not.
class TwoUp extends StatelessWidget {
  const TwoUp(this.left, this.right, {super.key, this.breakAt = 760});
  final Widget left, right;
  final double breakAt;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        if (c.maxWidth >= breakAt) {
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: left), const SizedBox(width: 14), Expanded(child: right)]);
        }
        return Column(children: [left, const SizedBox(height: 14), right]);
      });
}

/// A grid of equal-width cards: [wide] columns on a wide window, [mid] on a medium one, 1 on a narrow one.
class CardGrid extends StatelessWidget {
  const CardGrid({super.key, required this.children, this.wide = 3, this.mid = 2, this.wideAt = 980, this.midAt = 600});
  final List<Widget> children;
  final int wide, mid;
  final double wideAt, midAt;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= wideAt ? wide : (c.maxWidth >= midAt ? mid : 1);
        const gap = 14.0;
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(spacing: gap, runSpacing: gap, children: [for (final child in children) SizedBox(width: w, child: child)]);
      });
}

/// "Label ........ value" line used on the About, Network and Permission pages.
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.labelWidth = 130});
  final String label;
  final Widget value;
  final double labelWidth;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: labelWidth, child: Text(label, style: TextStyle(fontSize: 13, color: context.pal.muted))),
          Expanded(child: value),
        ]),
      );

  static InfoRow text(String label, String value, {double labelWidth = 130}) =>
      InfoRow(label, SelectableText(value, style: const TextStyle(fontSize: 13)), labelWidth: labelWidth);
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.icon, this.text, {super.key});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Icon(icon, size: 18, color: p.accent),
        const SizedBox(width: 8),
        Text(text, style: const TextStyle(fontWeight: FontWeight.bold)),
      ]),
    );
  }
}

String formatBytes(num bytes) {
  if (bytes < 1024) return '${bytes.toStringAsFixed(0)} B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
  final mb = kb / 1024;
  if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
  return '${(mb / 1024).toStringAsFixed(2)} GB';
}
