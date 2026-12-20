import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/live_monitor.dart';
import 'charts.dart';
import 'page_frame.dart' show SectionTitle;
import 'skeletons.dart';
import 'widgets.dart';

// Panels that are used on the Home overview and again inside the detail views.

/// The programs using the most CPU ([memory] false) or the most memory ([memory] true).
class TopProgramsPanel extends StatelessWidget {
  const TopProgramsPanel({super.key, required this.memory});
  final bool memory;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final mon = LiveMonitor.instance;
    final rows = memory ? mon.topRam : mon.topCpu;
    final biggest = rows.isEmpty ? 1.0 : (rows.first['value'] as num).toDouble();
    String size(num mb) => mb >= 1024 ? '${(mb / 1024).toStringAsFixed(1)} GB' : '$mb MB';
    return Panel(
      padding: 16,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionTitle(memory ? Icons.sd_storage_rounded : Icons.speed_rounded, memory ? 'Most memory' : 'Busiest programs'),
        Loadable(
          loading: rows.isEmpty,
          skeleton: const SkeletonBarRows(),
          child: Column(children: [
            for (final r in rows.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: Column(children: [
                  Row(children: [
                    Expanded(child: Text('${r['name']}', overflow: TextOverflow.ellipsis)),
                    Text(memory ? size(r['value'] as num) : '${r['value']}%', style: TextStyle(fontSize: 12, color: p.muted)),
                  ]),
                  const SizedBox(height: 4),
                  UsageBar(
                    memory ? (r['value'] as num) / biggest * 100 : ((r['value'] as num) * 4).toDouble(),
                    height: 5, color: memory ? p.good : p.accent,
                  ),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }
}

class DrivesPanel extends StatelessWidget {
  const DrivesPanel({super.key});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final rows = LiveMonitor.instance.drives;
    return Panel(
      padding: 16,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionTitle(Icons.folder_open_rounded, 'Drives'),
        Loadable(
          loading: rows.isEmpty,
          skeleton: const SkeletonBarRows(count: 2),
          child: Column(children: [
            for (final d in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 11),
                child: Column(children: [
                  Row(children: [
                    Text('${d['name']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    const Spacer(),
                    Text('${d['free_gb']} GB free of ${(d['total_gb'] as num).toStringAsFixed(0)} GB', style: TextStyle(fontSize: 12, color: p.muted)),
                  ]),
                  const SizedBox(height: 5),
                  UsageBar((d['percent'] as num).toDouble()),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }
}

class ThreadsPanel extends StatelessWidget {
  const ThreadsPanel({super.key});
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final cores = LiveMonitor.instance.cores;
    return Panel(
      padding: 16,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionTitle(Icons.grid_view_rounded, 'Processor threads'),
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth >= 900 ? 4 : (c.maxWidth >= 420 ? 2 : 1);
          const gap = 18.0;
          final w = (c.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(spacing: gap, runSpacing: 10, children: [
            for (var i = 0; i < cores.length; i++)
              SizedBox(
                width: w,
                child: Row(children: [
                  SizedBox(width: 26, child: Text('${i + 1}', style: TextStyle(fontSize: 12, color: p.muted))),
                  Expanded(child: UsageBar(cores[i], height: 6)),
                  SizedBox(width: 42, child: Text('${cores[i].round()}%', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12))),
                ]),
              ),
          ]);
        }),
      ]),
    );
  }
}
