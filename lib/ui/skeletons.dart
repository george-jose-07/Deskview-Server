import 'package:flutter/material.dart';

import 'bento.dart';
import 'widgets.dart';

// Placeholder layouts that mirror the real cards, so nothing jumps when the data arrives.
// The shimmer itself is the [Skeleton] widget in widgets.dart.

/// Stands in for one graph card on Home: header, big number, graph, footer line.
class SkeletonMetricTile extends StatelessWidget {
  const SkeletonMetricTile({super.key});

  @override
  Widget build(BuildContext context) => const Tile(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 28,
            child: Row(children: [Skeleton(28, 28, radius: 9), SizedBox(width: 10), Skeleton(84, 14), Spacer(), Skeleton(96, 11)]),
          ),
          SizedBox(height: 10),
          Skeleton(110, 40, radius: 8),
          SizedBox(height: 6),
          Expanded(child: Skeleton(double.infinity, double.infinity, radius: 10)),
          SizedBox(height: 8),
          SizedBox(height: 16, child: Align(alignment: Alignment.centerLeft, child: Skeleton(150, 11))),
        ]),
      );
}

/// Stands in for the pulse card at the top of Home.
class SkeletonHero extends StatelessWidget {
  const SkeletonHero({super.key});

  @override
  Widget build(BuildContext context) => const Tile(
        child: Row(children: [
          Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Skeleton(130, 13),
            SizedBox(height: 10),
            Skeleton(230, 36, radius: 8),
          ]),
          SizedBox(width: 24),
          Expanded(child: Skeleton(double.infinity, double.infinity, radius: 12)),
        ]),
      );
}

/// A card body with a list: [count] equal slots, each a name on the left, a small value on the right and a thin bar.
class SkeletonBarRows extends StatelessWidget {
  const SkeletonBarRows({super.key, this.count = 5});
  final int count;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (var i = 0; i < count; i++)
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              SizedBox(
                height: 18,
                child: Row(children: [Skeleton((150.0 - i * 14).clamp(60.0, 150.0).toDouble(), 12), const Spacer(), const Skeleton(34, 10)]),
              ),
              const SizedBox(height: 5),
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
          SizedBox(
            height: 32,
            child: Row(children: [
              SizedBox(width: labelWidth, child: Align(alignment: Alignment.centerLeft, child: Skeleton(labelWidth * 0.55, 11))),
              Skeleton(110.0 + (i % 3) * 36, 12),
            ]),
          ),
      ]);
}

/// A label above a value, like the speed test results.
class SkeletonStat extends StatelessWidget {
  const SkeletonStat({super.key});

  @override
  Widget build(BuildContext context) => const Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Skeleton(56, 11),
        SizedBox(height: 8),
        Skeleton(84, 26, radius: 8),
      ]);
}
