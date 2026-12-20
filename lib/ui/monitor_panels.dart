import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../core/app_core.dart';
import '../core/theme.dart';
import '../services/live_monitor.dart';
import 'bento.dart';
import 'charts.dart';
import 'skeletons.dart';
import 'widgets.dart';

// Cards that are used on the Home overview and again inside the detail views.
// Each one fills the grid cell it is given, whatever its size.
//
// FIX: Home creates these as `const` widgets, and Flutter never rebuilds a const widget when its parent
// rebuilds. They read LiveMonitor inside build(), so they stayed on the loading skeleton until the page was
// rebuilt from scratch (switching tabs and coming back). Each panel now listens to LiveMonitor itself.

/// The programs using the most CPU ([memory] false) or the most memory ([memory] true).
/// Always five equal slots, so the card looks the same whether five programs are running or two.
class TopProgramsPanel extends StatelessWidget {
  const TopProgramsPanel({super.key, required this.memory});
  final bool memory;

  @override
  Widget build(BuildContext context) {
    final mon = LiveMonitor.instance;
    return ListenableBuilder(
      listenable: mon,
      builder: (context, _) {
        final p = context.pal;
        final rows = memory ? mon.topRam : mon.topCpu;
        final biggest = rows.isEmpty ? 1.0 : (rows.first['value'] as num).toDouble();
        String size(num mb) => mb >= 1024 ? '${(mb / 1024).toStringAsFixed(1)} GB' : '$mb MB';
        return Tile(
          icon: memory ? Icons.sd_storage_rounded : Icons.speed_rounded,
          iconColor: memory ? p.good : p.accent,
          title: memory ? 'Most memory' : 'Busiest programs',
          child: Loadable(
            loading: rows.isEmpty,
            skeleton: const SkeletonBarRows(),
            child: Column(children: [
              for (var i = 0; i < 5; i++)
                Expanded(
                  child: i >= rows.length
                      ? const SizedBox.shrink()
                      : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Row(children: [
                      Expanded(child: Text('${rows[i]['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                      const SizedBox(width: 8),
                      Text(
                        memory ? size(rows[i]['value'] as num) : '${rows[i]['value']}%',
                        style: TextStyle(fontSize: 12, color: p.muted, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ]),
                    const SizedBox(height: 5),
                    UsageBar(
                      memory ? (rows[i]['value'] as num) / biggest * 100 : ((rows[i]['value'] as num) * 4).toDouble(),
                      height: 5, color: memory ? p.good : p.accent,
                    ),
                  ]),
                ),
            ]),
          ),
        );
      },
    );
  }
}

class DrivesPanel extends StatelessWidget {
  const DrivesPanel({super.key});
  @override
  Widget build(BuildContext context) {
    final mon = LiveMonitor.instance;
    return ListenableBuilder(
      listenable: mon,
      builder: (context, _) {
        final p = context.pal;
        final rows = mon.drives;
        return Tile(
          icon: Icons.folder_open_rounded, iconColor: p.series1, title: 'Drives',
          trailing: Text(rows.isEmpty ? '' : '${rows.length} ${rows.length == 1 ? 'drive' : 'drives'}', style: TextStyle(fontSize: 12, color: p.muted)),
          child: Loadable(
            loading: rows.isEmpty,
            skeleton: const SkeletonBarRows(count: 3),
            child: ListView(padding: EdgeInsets.zero, children: [
              for (final d in rows)
                SizedBox(
                  height: 52,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Row(children: [
                      Text('${d['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Text('${d['free_gb']} GB free of ${(d['total_gb'] as num).toStringAsFixed(0)} GB', style: TextStyle(fontSize: 12, color: p.muted)),
                    ]),
                    const SizedBox(height: 6),
                    UsageBar((d['percent'] as num).toDouble()),
                  ]),
                ),
            ]),
          ),
        );
      },
    );
  }
}

/// One bar per processor thread, side by side like an equaliser. Hover a bar for its number.
class ThreadsPanel extends StatelessWidget {
  const ThreadsPanel({super.key});
  @override
  Widget build(BuildContext context) {
    final mon = LiveMonitor.instance;
    return ListenableBuilder(
      listenable: mon,
      builder: (context, _) {
        final p = context.pal;
        final cores = mon.cores;
        final busiest = cores.isEmpty ? 0.0 : cores.reduce(math.max);
        final gap = cores.length > 24 ? 2.0 : 4.0;
        return Tile(
          icon: Icons.equalizer_rounded, title: 'Processor threads',
          trailing: Text(cores.isEmpty ? '' : '${cores.length} threads, busiest ${busiest.round()}%', style: TextStyle(fontSize: 12, color: p.muted)),
          child: Loadable(
            loading: cores.isEmpty,
            skeleton: const Skeleton(double.infinity, double.infinity, radius: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < cores.length; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: gap / 2),
                    child: Tooltip(
                      message: 'Thread ${i + 1}: ${cores[i].round()}%',
                      child: Column(children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              color: p.tint(p.line, 0.9),
                              alignment: Alignment.bottomCenter,
                              child: TweenAnimationBuilder<double>(
                                tween: Tween<double>(end: (cores[i] / 100).clamp(0.03, 1.0).toDouble()),
                                duration: motion(500), curve: Curves.easeOutCubic,
                                builder: (_, f, __) => FractionallySizedBox(
                                  heightFactor: f,
                                  child: Container(color: cores[i] < 60 ? p.accent : (cores[i] < 85 ? p.warn : p.bad)),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 14,
                          child: cores.length <= 20 || i.isEven
                              ? FittedBox(fit: BoxFit.scaleDown, child: Text('${i + 1}', style: TextStyle(fontSize: 10.5, color: p.muted)))
                              : null,
                        ),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        );
      },
    );
  }
}
