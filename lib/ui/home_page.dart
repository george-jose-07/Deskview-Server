import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import '../services/alert_engine.dart';
import '../services/live_monitor.dart';
import 'bento.dart';
import 'charts.dart';
import 'hw_panel.dart';
import 'metric_detail.dart';
import 'monitor_panels.dart';
import 'motion.dart';
import 'page_frame.dart';
import 'skeletons.dart';
import 'widgets.dart';

/// Live dashboard. A pulse card on top, then the five readings (CPU, GPU, memory, disk, network) as
/// equal cards, then programs, drives and one bar per processor thread.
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
          duration: motion(300),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 0.025), end: Offset.zero).animate(animation),
              child: child,
            ),
          ),
          child: open == null
              ? KeyedSubtree(key: const ValueKey('overview'), child: _overview(context))
              : MetricDetail(key: const ValueKey('detail'), app: widget.app, initial: open!, onClose: _close),
        ),
      ),
    );
  }

  Widget _overview(BuildContext context) {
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
          subtitle: 'Select a card to see its average, peak, alerts and history.',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // status chips: one row, always 28 px tall
            Loadable(
              loading: !mon.ready,
              skeleton: const Align(
                alignment: Alignment.centerLeft,
                child: Row(mainAxisSize: MainAxisSize.min, children: [Skeleton(130, 28, radius: 14), SizedBox(width: 8), Skeleton(80, 28, radius: 14), SizedBox(width: 8), Skeleton(120, 28, radius: 14)]),
              ),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                DvChip(app.access ? 'Remote access on' : 'Remote access off', kind: app.access ? 'good' : 'muted', dot: true),
                if (mon.uptimeSeconds > 0) DvChip('Up ${_uptime(mon.uptimeSeconds)}', kind: 'accent', icon: Icons.schedule_rounded),
                if (b != null)
                  DvChip('Battery ${b['percent']}%${b['plugged'] == true ? ', charging' : ''}',
                      kind: (b['plugged'] == true || (b['percent'] as int) > 25) ? 'good' : 'warn',
                      icon: b['plugged'] == true ? Icons.battery_charging_full_rounded : Icons.battery_std_rounded),
                hot.isEmpty
                    ? const DvChip('Within limits', kind: 'good', icon: Icons.check_rounded)
                    : DvChip('${hot.join(' and ')} above limit', kind: 'bad', dot: true),
              ]),
            ),
            const SizedBox(height: Dv.gap),
            Bento([
              BentoTile(_slot(_hero(context, name, hot), const SkeletonHero()), w: 12, rows: 1),
              BentoTile(_slot(_cpu(context), const SkeletonMetricTile())),
              BentoTile(_slot(HwListen(_gpu), const SkeletonMetricTile())),
              BentoTile(_slot(_memory(context), const SkeletonMetricTile())),
              BentoTile(_slot(_disk(context), const SkeletonMetricTile()), w: 6),
              BentoTile(_slot(_network(context), const SkeletonMetricTile()), w: 6),
              const BentoTile(TopProgramsPanel(memory: false)),
              const BentoTile(TopProgramsPanel(memory: true)),
              const BentoTile(DrivesPanel()),
              const BentoTile(HwPanel(HwKind.battery), w: 6, rows: 3),
              const BentoTile(ThreadsPanel(), w: 6, rows: 3),
            ]),
          ]),
        );
      },
    );
  }

  /// A card shows a shimmering placeholder until the first reading arrives.
  Widget _slot(Widget content, Widget skeleton) => Loadable(loading: !mon.ready, skeleton: skeleton, child: content);

  // ---------- the pulse card ----------

  Widget _hero(BuildContext context, String name, List<String> hot) {
    final p = context.pal;
    final alarm = hot.isNotEmpty;
    final headline = alarm ? '${hot.join(' and ')} above limit' : 'Running smoothly';
    return Tile(
      edge: alarm ? p.bad : null,
      child: Row(children: [
        Expanded(
          flex: 5,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name.isEmpty ? _greeting() : '${_greeting()}, $name', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: p.muted)),
            const SizedBox(height: 4),
            AnimatedSwitcher(
              duration: motion(260),
              child: FittedBox(
                key: ValueKey(headline), fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
                child: Text(headline, maxLines: 1, style: displayStyle(40, color: alarm ? p.bad : p.text)),
              ),
            ),
          ]),
        ),
        const SizedBox(width: 20),
        Expanded(flex: 7, child: PulseTrace(load: mon.cpu, color: alarm ? p.bad : p.accent)),
      ]),
    );
  }

  // ---------- the five graph cards ----------

  Widget _cpu(BuildContext context) {
    final p = context.pal;
    final busiest = mon.cores.isEmpty ? 0.0 : mon.cores.reduce(math.max);
    final limit = Prefs.cpuAlert ? Prefs.cpuLimit.toDouble() : null;
    return _MetricTile(
      id: 'cpu', onOpen: _open,
      icon: Icons.memory_rounded, title: 'Processor', color: p.accent,
      value: mon.cpu, format: (v) => '${v.round()}%',
      note: '${Platform.numberOfProcessors} threads', hot: mon.alerting.contains('cpu'),
      graph: LineGraph(series: [GraphSeries(mon.series('cpu'), p.accent)], maxY: 100, label: (v) => '100%', limit: limit),
      footer: Text('Busiest core ${busiest.round()}%', style: TextStyle(fontSize: 12, color: p.muted)),
    );
  }

  Widget _gpu(BuildContext context) {
    final p = context.pal;
    final monitor = HwMonitor.instance;
    final g = monitor.activeGpu;
    if (g != null) {
      final nvidia = '${g['name']}'.toUpperCase().contains('NVIDIA');
      final temp = nvidia ? _n(mon.gpuHw?['temp_c']) : null;
      return _MetricTile(
        id: 'gpu', onOpen: _open,
        icon: Icons.developer_board_rounded, title: 'Graphics', color: p.series1,
        value: (g['use'] as num).clamp(0, 100).toDouble(), format: (v) => '${v.round()}%', note: '${g['name']}',
        hot: nvidia && mon.alerting.contains('gpu'),
        graph: LineGraph(series: [GraphSeries(monitor.history[g['id']] ?? [], p.series1)], maxY: 100, label: (v) => '100%'),
        footer: Text('${temp == null ? '' : '${temp.round()} °C   '}Memory ${(((g['dedicated'] as num) + (g['shared'] as num)) / 1073741824).toStringAsFixed(1)} GB in use',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.muted)),
      );
    }
    if (!mon.hasGpu) {
      return _MetricTile(
        id: 'gpu', onOpen: _open,
        icon: Icons.developer_board_rounded, title: 'Graphics', color: p.series1,
        valueText: '--', note: 'No sensors',
        graph: const LineGraph(series: [], maxY: 100),
        footer: Text('Live GPU numbers need an NVIDIA graphics card.', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.muted)),
      );
    }
    final hw = mon.gpuHw ?? const <String, dynamic>{};
    final temp = _n(hw['temp_c']), power = _n(hw['power_w']), used = _n(hw['vram_used_gb']), total = _n(hw['vram_total_gb']);
    final bits = <String>[
      if (temp != null) '${temp.round()} °C',
      if (power != null) '${power.toStringAsFixed(0)} W',
      if (used != null && total != null) 'VRAM ${used.toStringAsFixed(1)} / ${total.toStringAsFixed(0)} GB',
    ];
    return _MetricTile(
      id: 'gpu', onOpen: _open,
      icon: Icons.developer_board_rounded, title: 'Graphics', color: p.series1,
      value: mon.gpu, format: (v) => '${v.round()}%', note: mon.gpuName,
      hot: mon.alerting.contains('gpu'),
      graph: LineGraph(series: [GraphSeries(mon.series('gpu'), p.series1)], maxY: 100, label: (v) => '100%', limit: Prefs.gpuAlert ? Prefs.gpuLimit.toDouble() : null),
      footer: Text(bits.isEmpty ? ' ' : bits.join('   '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.muted)),
    );
  }

  Widget _memory(BuildContext context) {
    final p = context.pal;
    final free = math.max(0.0, mon.ramTotalGb - mon.ramUsedGb);
    return _MetricTile(
      id: 'ram', onOpen: _open,
      icon: Icons.sd_storage_rounded, title: 'Memory', color: p.good,
      value: mon.ram, format: (v) => '${v.round()}%',
      note: '${mon.ramUsedGb.toStringAsFixed(1)} of ${mon.ramTotalGb.toStringAsFixed(0)} GB', hot: mon.alerting.contains('ram'),
      graph: LineGraph(series: [GraphSeries(mon.series('ram'), p.good)], maxY: 100, label: (v) => '100%', limit: Prefs.ramAlert ? Prefs.ramLimit.toDouble() : null),
      footer: Text('${free.toStringAsFixed(1)} GB available', style: TextStyle(fontSize: 12, color: p.muted)),
    );
  }

  Widget _disk(BuildContext context) {
    final p = context.pal;
    return _MetricTile(
      id: 'disk', onOpen: _open,
      icon: Icons.storage_rounded, title: 'Disk', color: p.series2,
      value: mon.disk, format: (v) => '${v.round()}%',
      note: '${mon.diskName} ${mon.diskUsedGb.toStringAsFixed(0)} of ${mon.diskTotalGb.toStringAsFixed(0)} GB used',
      graph: LineGraph(
        series: [GraphSeries(mon.series('disk_read'), p.series2), GraphSeries(mon.series('disk_write'), p.series1)],
        minTop: 1048576, label: formatSpeed,
      ),
      footer: Row(children: [
        LegendDot(p.series2, 'Read ${formatSpeed(mon.diskRead)}'),
        const SizedBox(width: 16),
        LegendDot(p.series1, 'Write ${formatSpeed(mon.diskWrite)}'),
      ]),
    );
  }

  Widget _network(BuildContext context) {
    final p = context.pal;
    return _MetricTile(
      id: 'net', onOpen: _open,
      icon: Icons.swap_vert_rounded, title: 'Network', color: p.series2,
      value: mon.netDown, format: formatSpeed, note: 'download',
      graph: LineGraph(
        series: [GraphSeries(mon.series('net_down'), p.series2), GraphSeries(mon.series('net_up'), p.series1)],
        minTop: 102400, label: formatSpeed,
      ),
      footer: Row(children: [
        LegendDot(p.series2, 'Down ${formatSpeed(mon.netDown)}'),
        const SizedBox(width: 16),
        LegendDot(p.series1, 'Up ${formatSpeed(mon.netUp)}'),
      ]),
    );
  }
}

/// One reading: header, the number (it counts to each new value), the graph filling the middle, one line at the bottom.
/// All five cards are built the same way, so they line up row for row.
class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.id, required this.onOpen, required this.icon, required this.title, required this.color,
    required this.note, required this.graph, required this.footer, this.value, this.format, this.valueText, this.hot = false,
  });
  final String id;
  final ValueChanged<String> onOpen;
  final IconData icon;
  final String title, note;
  final Color color;
  final double? value;
  final String Function(double)? format;
  final String? valueText; // shown instead of a number
  final Widget graph, footer;
  final bool hot; // over its limit right now

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final big = displayStyle(40, color: hot ? p.bad : p.text);
    return TapTile(
      icon: icon, iconColor: hot ? p.bad : color, title: title,
      trailing: Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: p.muted)),
      edge: hot ? p.bad : null,
      tooltip: 'Open $title details',
      onTap: () => onOpen(id),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: 40,
          child: Row(children: [
            if (value != null) CountText(value!, format: format!, style: big) else Text(valueText ?? '--', style: big),
            if (hot) ...[const SizedBox(width: 12), const DvChip('Above limit', kind: 'bad', small: true)],
          ]),
        ),
        const SizedBox(height: 6),
        Expanded(child: graph),
        const SizedBox(height: 8),
        SizedBox(height: 16, child: Align(alignment: Alignment.centerLeft, child: footer)),
      ]),
    );
  }
}
