import 'package:flutter/material.dart';

import 'widgets.dart';

// Placeholder layouts that mirror the real cards, so nothing jumps when the data arrives.
// The shimmer itself is the [Skeleton] widget in widgets.dart.

/// Stands in for one graph card on the Home page (icon + title, big number, graph, footer line).
class SkeletonMetricCard extends StatelessWidget {
  const SkeletonMetricCard({super.key, this.graphHeight = 96});
  final double graphHeight;

  @override
  Widget build(BuildContext context) => Panel(
        padding: 16,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 20,
            child: Row(children: const [
              Skeleton(18, 18, radius: 5),
              SizedBox(width: 8),
              Skeleton(84, 14),
              Spacer(),
              Skeleton(96, 11),
            ]),
          ),
          const SizedBox(height: 8),
          const SizedBox(height: 44, child: Align(alignment: Alignment.centerLeft, child: Skeleton(104, 40, radius: 8))),
          const SizedBox(height: 8),
          Skeleton(double.infinity, graphHeight, radius: 8),
          const SizedBox(height: 10),
          const SizedBox(height: 15, child: Align(alignment: Alignment.centerLeft, child: Skeleton(150, 11))),
        ]),
      );
}

/// Name on the left, small value on the right, thin bar underneath. Used for the "busiest programs" lists.
class SkeletonBarRows extends StatelessWidget {
  const SkeletonBarRows({super.key, this.count = 5});
  final int count;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (var i = 0; i < count; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Column(children: [
              SizedBox(
                height: 20,
                child: Row(children: [
                  Skeleton((150.0 - i * 14).clamp(60.0, 150.0).toDouble(), 12),
                  const Spacer(),
                  const Skeleton(34, 10),
                ]),
              ),
              const SizedBox(height: 4),
              const Skeleton(double.infinity, 5, radius: 3),
            ]),
          ),
      ]);
}

/// "Label ........ value" lines, like [InfoRow].
class SkeletonInfoRows extends StatelessWidget {
  const SkeletonInfoRows({super.key, this.count = 6, this.labelWidth = 130});
  final int count;
  final double labelWidth;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (var i = 0; i < count; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: SizedBox(
              height: 18,
              child: Row(children: [
                SizedBox(width: labelWidth, child: Align(alignment: Alignment.centerLeft, child: Skeleton(labelWidth * 0.55, 11))),
                Skeleton(110.0 + (i % 3) * 36, 12),
              ]),
            ),
          ),
      ]);
}

/// A label above a value, like the speed test results.
class SkeletonStat extends StatelessWidget {
  const SkeletonStat({super.key, this.width = 90});
  final double width;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Skeleton(56, 11),
        const SizedBox(height: 8),
        Skeleton(width, 26, radius: 8),
      ]);
}
