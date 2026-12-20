import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Title bar and body used by every page. The title bar is always the same height, so titles
/// start at the same place on every page, and the body never stretches wider than [Dv.maxWidth].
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
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Dv.maxWidth + 56),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 20, 28, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 64,
              child: Row(children: [
                if (onBack != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 14),
                    child: IconButton.outlined(
                      tooltip: 'Back to Home (Esc)', onPressed: onBack,
                      icon: const Icon(Icons.arrow_back_rounded, size: 20),
                      style: IconButton.styleFrom(
                        fixedSize: const Size(Dv.button, Dv.button), side: BorderSide(color: p.line), foregroundColor: p.text,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Dv.radiusInner)),
                      ),
                    ),
                  ),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: displayStyle(40, color: p.text)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 13)),
                    ],
                  ]),
                ),
                if (trailing != null) ...[const SizedBox(width: 16), trailing!],
              ]),
            ),
            const SizedBox(height: Dv.gap + 4),
            Expanded(
              child: scroll
                  ? SingleChildScrollView(padding: const EdgeInsets.only(bottom: 28), child: child)
                  : Padding(padding: const EdgeInsets.only(bottom: 20), child: child),
            ),
          ]),
        ),
      ),
    );
  }
}

/// "Label ........ value" line. Every row is at least the same height.
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.labelWidth = 130});
  final String label;
  final Widget value;
  final double labelWidth;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 32),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: labelWidth, child: Text(label, style: TextStyle(fontSize: 13, color: context.pal.muted))),
            Expanded(child: value),
          ]),
        ),
      );

  static InfoRow text(String label, String value, {double labelWidth = 130}) =>
      InfoRow(label, SelectableText(value, style: const TextStyle(fontSize: 13)), labelWidth: labelWidth);
}

String formatBytes(num bytes) {
  if (bytes < 1024) return '${bytes.toStringAsFixed(0)} B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
  final mb = kb / 1024;
  if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
  return '${(mb / 1024).toStringAsFixed(2)} GB';
}
