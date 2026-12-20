import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import '../services/alert_engine.dart';
import '../services/live_monitor.dart';
import 'charts.dart';
import 'metric_detail.dart';
import 'monitor_panels.dart';
import 'page_frame.dart';
import 'skeletons.dart';
import 'widgets.dart';

/// Live dashboard: usage and speed graphs for CPU, GPU, memory, disk and network.
/// Select a card and it opens full size with averages, peaks, history and alerts.
class HomePage extends StatefulWidget {
  const HomePage(this.app, {super.key});
  final AppState app;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final mon = LiveMonitor.instance;
  String? open; // the card that is open full size, or null for the overview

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

  void _open(String id) => setState(() => open = id);
  void _close() => setState(() => open = null);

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
    return CallbackShortcuts(
      bindings: {if (open != null) const SingleActivator(LogicalKeyboardKey.escape): _close},
      child: Focus(
        autofocus: true,
        child: AnimatedSwitcher(
          duration: motion(240),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: ScaleTransition(scale: Tween<double>(begin: 0.97, end: 1).animate(animation), alignment: Alignment.topLeft, child: child),
          ),
          child: open == null
              ? KeyedSubtree(key: const ValueKey('overview'), child: _overview(context))
              : MetricDetail(key: const ValueKey('detail'), app: widget.app, initial: open!, onClose: _close),
        ),
      ),
    );
  }

  Widget _overview(BuildContext context) {
    final p = context.pal;
    final app = widget.app;
    final u = app.user;
    final name = (u?.name.trim().isNotEmpty ?? false) ? u!.name : (u?.email.split('@').first ?? '');
    return ListenableBuilder(
      listenable: mon,
      builder: (context, _) {
        final b = mon.battery;
        final hot = [for (final k in alertMetrics) if (mon.alerting.contains(k)) alertNames[k]!];
        return PageFrame(
          title: 'Home',
          subtitle: name.isEmpty ? _greeting() : '${_greeting()}, $name',
          trailing: Loadable(
            loading: !mon.ready,
            skeleton: const Wrap(spacing: 8, runSpacing: 6, children: [Skeleton(118, 26, radius: 13), Skeleton(74, 26, radius: 13)]),
            child: Wrap(spacing: 8, runSpacing: 6, children: [
              DvChip(app.access ? 'Remote access on' : 'Remote access off', kind: app.access ? 'good' : 'muted', dot: true),
              if (mon.uptimeSeconds > 0) DvChip('Up ${_uptime(mon.uptimeSeconds)}', kind: 'accent'),
              if (b != null)
                DvChip('Battery ${b['percent']}%${b['plugged'] == true ? ', charging' : ''}',
                    kind: (b['plugged'] == true || (b['percent'] as int) > 25) ? 'good' : 'warn'),
              hot.isEmpty
                  ? const DvChip('Within limits', kind: 'good')
                  : DvChip('${hot.join(' and ')} above limit', kind: 'bad', dot: true),
            ]),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('Select a card to see its average, peak, alerts and history.', style: TextStyle(fontSize: 12.5, color: p.muted)),
            ),
            CardGrid(children: [
              _card(_cpu(context)), _card(_gpu(context)), _card(_memory(context)),
              _card(_disk(context)), _card(_network(context)),
              const TopProgramsPanel(memory: false),
            ]),
            const SizedBox(height: 14),
            const TwoUp(DrivesPanel(), TopProgramsPanel(memory: true)),
            const SizedBox(height: 14),
            const ThreadsPanel(),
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
    final limit = Prefs.cpuAlert ? Prefs.cpuLimit.toDouble() : null;
    return _MetricCard(
      id: 'cpu', onOpen: _open,
      icon: Icons.memory_rounded, title: 'Processor', value: '${mon.cpu.round()}%',
      note: '${Platform.numberOfProcessors} threads, last 10 min', hot: mon.alerting.contains('cpu'),
      graph: LineGraph(series: [GraphSeries(mon.series('cpu'), p.accent)], maxY: 100, label: (v) => '100%', limit: limit),
      footer: Text('Busiest core ${busiest.round()}%', style: TextStyle(fontSize: 12, color: p.muted)),
    );
  }

  Widget _gpu(BuildContext context) {
    final p = context.pal;
    if (!mon.hasGpu) {
      return _MetricCard(
        id: 'gpu', onOpen: _open,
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
      id: 'gpu', onOpen: _open,
      icon: Icons.developer_board_rounded, title: 'Graphics', value: '${mon.gpu.round()}%', note: mon.gpuName,
      hot: mon.alerting.contains('gpu'),
      graph: LineGraph(series: [GraphSeries(mon.series('gpu'), p.series1)], maxY: 100, label: (v) => '100%', limit: Prefs.gpuAlert ? Prefs.gpuLimit.toDouble() : null),
      footer: Text(bits.isEmpty ? ' ' : bits.join('   '), style: TextStyle(fontSize: 12, color: p.muted)),
    );
  }

  Widget _memory(BuildContext context) {
    final p = context.pal;
    final free = math.max(0.0, mon.ramTotalGb - mon.ramUsedGb);
    return _MetricCard(
      id: 'ram', onOpen: _open,
      icon: Icons.sd_storage_rounded, title: 'Memory', value: '${mon.ram.round()}%',
      note: '${mon.ramUsedGb.toStringAsFixed(1)} of ${mon.ramTotalGb.toStringAsFixed(0)} GB', hot: mon.alerting.contains('ram'),
      graph: LineGraph(series: [GraphSeries(mon.series('ram'), p.good)], maxY: 100, label: (v) => '100%', limit: Prefs.ramAlert ? Prefs.ramLimit.toDouble() : null),
      footer: Text('${free.toStringAsFixed(1)} GB available', style: TextStyle(fontSize: 12, color: p.muted)),
    );
  }

  Widget _disk(BuildContext context) {
    final p = context.pal;
    return _MetricCard(
      id: 'disk', onOpen: _open,
      icon: Icons.storage_rounded, title: 'Disk', value: '${mon.disk.round()}%',
      note: '${mon.diskName} ${mon.diskUsedGb.toStringAsFixed(0)} of ${mon.diskTotalGb.toStringAsFixed(0)} GB used',
      graph: LineGraph(
        series: [GraphSeries(mon.series('disk_read'), p.series2), GraphSeries(mon.series('disk_write'), p.series1)],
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
      id: 'net', onOpen: _open,
      icon: Icons.swap_vert_rounded, title: 'Network', value: formatSpeed(mon.netDown), note: 'download',
      graph: LineGraph(
        series: [GraphSeries(mon.series('net_down'), p.series2), GraphSeries(mon.series('net_up'), p.series1)],
        minTop: 102400, label: formatSpeed,
      ),
      footer: Wrap(spacing: 16, children: [
        LegendDot(p.series2, 'Down ${formatSpeed(mon.netDown)}'),
        LegendDot(p.series1, 'Up ${formatSpeed(mon.netUp)}'),
      ]),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.id, required this.onOpen, required this.icon, required this.title, required this.value,
    required this.note, required this.graph, required this.footer, this.hot = false,
  });
  final String id;
  final ValueChanged<String> onOpen;
  final IconData icon;
  final String title, value, note;
  final Widget graph, footer;
  final bool hot; // over its limit right now

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return TapPanel(
      padding: 16,
      edge: hot ? p.bad : null,
      tooltip: 'Open $title details',
      onTap: () => onOpen(id),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 18, color: hot ? p.bad : p.accent),
          const SizedBox(width: 8),
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(width: 12),
          Expanded(child: Text(note, textAlign: TextAlign.right, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.muted))),
          const SizedBox(width: 8),
          Icon(Icons.open_in_full_rounded, size: 14, color: p.muted),
        ]),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Text(value, style: displayStyle(44, color: hot ? p.bad : p.text)),
          if (hot) ...[const SizedBox(width: 12), const DvChip('Above limit', kind: 'bad', small: true)],
        ]),
        const SizedBox(height: 8),
        graph,
        const SizedBox(height: 10),
        footer,
      ]),
    );
  }
}
