import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import '../services/live_monitor.dart';
import 'charts.dart';
import 'page_frame.dart';
import 'skeletons.dart';
import 'widgets.dart';

/// Live dashboard: usage and speed graphs for CPU, GPU, memory, disk and network.
class HomePage extends StatefulWidget {
  const HomePage(this.app, {super.key});
  final AppState app;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final mon = LiveMonitor.instance;

  @override
  void initState() {
    super.initState();
    mon.acquire();
  }

  @override
  void dispose() {
    mon.release();
    super.dispose();
  }

  String _greeting() {
    final h = DateTime.now().hour;
    return h < 12 ? 'Good morning' : (h < 18 ? 'Good afternoon' : 'Good evening');
  }

  num? _n(Object? v) => v is num ? v : null;

  String _uptime(int s) {
    final d = s ~/ 86400, h = (s % 86400) ~/ 3600, m = (s % 3600) ~/ 60;
    return d > 0 ? '${d}d ${h}h' : '${h}h ${m}m';
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final u = app.user;
    final name = (u?.name.trim().isNotEmpty ?? false) ? u!.name : (u?.email.split('@').first ?? '');
    return ListenableBuilder(
      listenable: mon,
      builder: (context, _) {
        final b = mon.battery;
        return PageFrame(
          title: 'Home',
          subtitle: name.isEmpty ? _greeting() : '${_greeting()}, $name',
          trailing: Loadable(
            loading: !mon.ready,
            skeleton: const Wrap(spacing: 8, runSpacing: 6, children: [Skeleton(118, 26, radius: 13), Skeleton(74, 26, radius: 13)]),
            child: Wrap(spacing: 8, runSpacing: 6, children: [
              DvChip(app.access ? 'Remote access on' : 'Remote access off', kind: app.access ? 'good' : 'muted'),
              if (mon.uptimeSeconds > 0) DvChip('Up ${_uptime(mon.uptimeSeconds)}', kind: 'accent'),
              if (b != null)
                DvChip('Battery ${b['percent']}%${b['plugged'] == true ? ', charging' : ''}',
                    kind: (b['plugged'] == true || (b['percent'] as int) > 25) ? 'good' : 'warn'),
            ]),
          ),
          child: Column(children: [
            CardGrid(children: [
              _card(_cpu(context)), _card(_gpu(context)), _card(_memory(context)),
              _card(_disk(context)), _card(_network(context)),
              _topCpu(context),
            ]),
            const SizedBox(height: 14),
            TwoUp(_drives(context), _topRam(context)),
            const SizedBox(height: 14),
            _cores(context),
          ]),
        );
      },
    );
  }

  /// A graph card shows a shimmering placeholder until the first reading arrives.
  Widget _card(Widget content) => Loadable(loading: !mon.ready, skeleton: const SkeletonMetricCard(), child: content);

  // ---------- the five graph cards ----------

  Widget _cpu(BuildContext context) {
    final p = context.pal;
    final busiest = mon.cores.isEmpty ? 0.0 : mon.cores.reduce(math.max);
    return _MetricCard(
      icon: Icons.memory_rounded, title: 'Processor', value: '${mon.cpu.round()}%',
      note: '${Platform.numberOfProcessors} threads',
      graph: LineGraph(series: [GraphSeries(mon.cpuHistory, p.accent)], maxY: 100, label: (v) => '100%'),
      footer: Text('Busiest core ${busiest.round()}%', style: TextStyle(fontSize: 12, color: p.muted)),
    );
  }

  Widget _gpu(BuildContext context) {
    final p = context.pal;
    if (!mon.hasGpu) {
      return _MetricCard(
        icon: Icons.developer_board_rounded, title: 'Graphics', value: '--', note: 'No sensors',
        graph: const LineGraph(series: [], maxY: 100),
        footer: Text('Live GPU numbers need an NVIDIA graphics card and driver.', style: TextStyle(fontSize: 12, color: p.muted)),
      );
    }
    final hw = mon.gpuHw ?? const <String, dynamic>{};
    final temp = _n(hw['temp_c']), power = _n(hw['power_w']), used = _n(hw['vram_used_gb']), total = _n(hw['vram_total_gb']);
    final bits = <String>[
      if (temp != null) '${temp.round()} °C',
      if (power != null) '${power.toStringAsFixed(0)} W',
      if (used != null && total != null) 'VRAM ${used.toStringAsFixed(1)} / ${total.toStringAsFixed(0)} GB',
    ];
    return _MetricCard(
      icon: Icons.developer_board_rounded, title: 'Graphics', value: '${mon.gpu.round()}%', note: mon.gpuName,
      graph: LineGraph(series: [GraphSeries(mon.gpuHistory, p.series1)], maxY: 100, label: (v) => '100%'),
      footer: Text(bits.isEmpty ? ' ' : bits.join('   ·   '), style: TextStyle(fontSize: 12, color: p.muted)),
    );
  }

  Widget _memory(BuildContext context) {
    final p = context.pal;
    final free = math.max(0.0, mon.ramTotalGb - mon.ramUsedGb);
    return _MetricCard(
      icon: Icons.sd_storage_rounded, title: 'Memory', value: '${mon.ram.round()}%',
      note: '${mon.ramUsedGb.toStringAsFixed(1)} of ${mon.ramTotalGb.toStringAsFixed(0)} GB',
      graph: LineGraph(series: [GraphSeries(mon.ramHistory, p.good)], maxY: 100, label: (v) => '100%'),
      footer: Text('${free.toStringAsFixed(1)} GB available', style: TextStyle(fontSize: 12, color: p.muted)),
    );
  }

  Widget _disk(BuildContext context) {
    final p = context.pal;
    return _MetricCard(
      icon: Icons.storage_rounded, title: 'Disk', value: '${mon.disk.round()}%',
      note: '${mon.diskName} ${mon.diskUsedGb.toStringAsFixed(0)} of ${mon.diskTotalGb.toStringAsFixed(0)} GB used',
      graph: LineGraph(
        series: [GraphSeries(mon.diskReadHistory, p.series2), GraphSeries(mon.diskWriteHistory, p.series1)],
        minTop: 1048576, label: formatSpeed,
      ),
      footer: Wrap(spacing: 16, children: [
        LegendDot(p.series2, 'Read ${formatSpeed(mon.diskRead)}'),
        LegendDot(p.series1, 'Write ${formatSpeed(mon.diskWrite)}'),
      ]),
    );
  }

  Widget _network(BuildContext context) {
    final p = context.pal;
    return _MetricCard(
      icon: Icons.swap_vert_rounded, title: 'Network', value: formatSpeed(mon.netDown), note: 'download',
      graph: LineGraph(
        series: [GraphSeries(mon.netDownHistory, p.series2), GraphSeries(mon.netUpHistory, p.series1)],
        minTop: 102400, label: formatSpeed,
      ),
      footer: Wrap(spacing: 16, children: [
        LegendDot(p.series2, 'Down ${formatSpeed(mon.netDown)}'),
        LegendDot(p.series1, 'Up ${formatSpeed(mon.netUp)}'),
      ]),
    );
  }

  // ---------- lists ----------

  Widget _topCpu(BuildContext context) {
    final p = context.pal;
    final rows = mon.topCpu;
    return Panel(
      padding: 16,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionTitle(Icons.speed_rounded, 'Busiest programs'),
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
                    Text('${r['value']}%', style: TextStyle(fontSize: 12, color: p.muted)),
                  ]),
                  const SizedBox(height: 4),
                  UsageBar(((r['value'] as num) * 4).toDouble(), height: 5, color: p.accent),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _topRam(BuildContext context) {
    final p = context.pal;
    final rows = mon.topRam;
    final biggest = rows.isEmpty ? 1.0 : (rows.first['value'] as num).toDouble();
    String size(num mb) => mb >= 1024 ? '${(mb / 1024).toStringAsFixed(1)} GB' : '$mb MB';
    return Panel(
      padding: 16,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionTitle(Icons.sd_storage_rounded, 'Most memory'),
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
                    Text(size(r['value'] as num), style: TextStyle(fontSize: 12, color: p.muted)),
                  ]),
                  const SizedBox(height: 4),
                  UsageBar((r['value'] as num) / biggest * 100, height: 5, color: p.good),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _drives(BuildContext context) {
    final p = context.pal;
    final rows = mon.drives;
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

  Widget _cores(BuildContext context) {
    final p = context.pal;
    return Panel(
      padding: 16,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionTitle(Icons.grid_view_rounded, 'Processor threads'),
        Loadable(
          loading: mon.cores.isEmpty,
          skeleton: LayoutBuilder(builder: (context, c) {
            final cols = c.maxWidth >= 900 ? 4 : (c.maxWidth >= 640 ? 3 : 2);
            const gap = 18.0;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(spacing: gap, runSpacing: 10, children: [
              for (var i = 0; i < cols * 3; i++)
                SizedBox(
                  width: w, height: 18,
                  child: const Row(children: [
                    SizedBox(width: 26, child: Align(alignment: Alignment.centerLeft, child: Skeleton(12, 11))),
                    Expanded(child: Skeleton(double.infinity, 6, radius: 3)),
                    SizedBox(width: 42, child: Align(alignment: Alignment.centerRight, child: Skeleton(26, 11))),
                  ]),
                ),
            ]);
          }),
          child: LayoutBuilder(builder: (context, c) {
            final cols = c.maxWidth >= 900 ? 4 : (c.maxWidth >= 640 ? 3 : 2);
            const gap = 18.0;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(spacing: gap, runSpacing: 10, children: [
              for (var i = 0; i < mon.cores.length; i++)
                SizedBox(
                  width: w,
                  child: Row(children: [
                    SizedBox(width: 26, child: Text('${i + 1}', style: TextStyle(fontSize: 12, color: p.muted))),
                    Expanded(child: UsageBar(mon.cores[i], height: 6)),
                    SizedBox(width: 42, child: Text('${mon.cores[i].round()}%', textAlign: TextAlign.right, style: const TextStyle(fontSize: 12))),
                  ]),
                ),
            ]);
          }),
        ),
      ]),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.icon, required this.title, required this.value, required this.note, required this.graph, required this.footer});
  final IconData icon;
  final String title, value, note;
  final Widget graph, footer;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Panel(
      padding: 16,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 18, color: p.accent),
          const SizedBox(width: 8),
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(width: 12),
          Expanded(child: Text(note, textAlign: TextAlign.right, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.muted))),
        ]),
        const SizedBox(height: 8),
        Text(value, style: displayStyle(44, color: p.text)),
        const SizedBox(height: 8),
        graph,
        const SizedBox(height: 10),
        footer,
      ]),
    );
  }
}
