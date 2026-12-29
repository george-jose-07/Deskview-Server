import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import '../services/alert_engine.dart';
import '../services/live_monitor.dart';
import '../services/usage_store.dart';
import 'charts.dart';
import 'bento.dart';
import 'controls.dart';
import 'hw_panel.dart';
import 'monitor_panels.dart';
import 'motion.dart';
import 'page_frame.dart';
import 'widgets.dart';

class _Spec {
  const _Spec(this.id, this.title, this.icon, this.alertKey);
  final String id, title;
  final IconData icon;
  final String? alertKey; // 'cpu', 'gpu' or 'ram' when the reading has a limit in Settings
}

const _specs = [
  _Spec('cpu', 'Processor', Icons.memory_rounded, 'cpu'),
  _Spec('gpu', 'Graphics', Icons.developer_board_rounded, 'gpu'),
  _Spec('ram', 'Memory', Icons.sd_storage_rounded, 'ram'),
  _Spec('disk', 'Disk', Icons.storage_rounded, null),
  _Spec('net', 'Network', Icons.swap_vert_rounded, null),
];

/// One reading shown full size: live graph, average / peak / alerts, history over the day, week or month,
/// and whatever else belongs to it (threads, hardware, drives...).
class MetricDetail extends StatefulWidget {
  const MetricDetail({super.key, required this.app, required this.initial, required this.onClose});
  final AppState app;
  final String initial;
  final VoidCallback onClose;

  @override
  State<MetricDetail> createState() => _MetricDetailState();
}

class _MetricDetailState extends State<MetricDetail> {
  final mon = LiveMonitor.instance;
  late String id = widget.initial;
  int range = 0; // 0 today, 1 last 7 days, 2 last 30 days
  int side = 0; // disk: 0 read, 1 write. network: 0 download, 1 upload.
  UsageSummary? sum;
  List<AlertIncident> incidents = const [];
  bool loading = true;
  int _token = 0, _recentCount = 0;
  Timer? _refresh;

  @override
  void initState() {
    super.initState();
    mon.acquire();
    _recentCount = mon.alerts.recent.length;
    mon.addListener(_monitorChanged);
    _load();
    _refresh = Timer.periodic(const Duration(seconds: 45), (_) {
      if (range == 0) _load(quiet: true);
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    mon.removeListener(_monitorChanged);
    mon.release();
    super.dispose();
  }

  void _monitorChanged() {
    if (mon.alerts.recent.length != _recentCount) {
      _recentCount = mon.alerts.recent.length;
      _load(quiet: true);
    }
  }

  // ---------- data ----------

  ({DateTime from, DateTime to, int bucket}) _window() {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final end = DateTime(n.year, n.month, n.day + 1);
    return switch (range) {
      0 => (from: today, to: end, bucket: 60),
      1 => (from: DateTime(n.year, n.month, n.day - 6), to: end, bucket: 1440),
      _ => (from: DateTime(n.year, n.month, n.day - 29), to: end, bucket: 1440),
    };
  }

  Future<void> _load({bool quiet = false}) async {
    final w = _window();
    final token = ++_token;
    if (!quiet) setState(() => loading = true);
    final limits = <String, double>{
      for (final k in alertMetrics)
        if (Prefs.alertOn(k)) k: Prefs.limitOf(k).toDouble(),
    };
    UsageSummary? result;
    try {
      result = await mon.store.summarize(w.from, w.to, w.bucket, limits);
    } catch (_) {}
    final events = mon.alertStore.read(since: w.from);
    if (!mounted || token != _token) return;
    setState(() {
      sum = result;
      incidents = incidentsFrom(events);
      loading = false;
    });
  }

  void _setRange(int r) {
    if (r == range) return;
    setState(() => range = r);
    _load();
  }

  _Spec get spec => _specs.firstWhere((s) => s.id == id);

  /// The reading in the history file that the chart and tiles are about right now.
  String get _key => switch (id) {
        'disk' => side == 0 ? 'disk_read' : 'disk_write',
        'net' => side == 0 ? 'net_down' : 'net_up',
        _ => id,
      };

  bool get _isPercent => id == 'cpu' || id == 'gpu' || id == 'ram';
  String _fmt(double v) => _isPercent ? percentText(v) : formatSpeed(v);

  Color _color(Pal p) => switch (id) {
        'cpu' => p.accent,
        'gpu' => p.series1,
        'ram' => p.good,
        _ => side == 0 ? p.series2 : p.series1,
      };

  String _liveText(String metric) => switch (metric) {
        'cpu' => percentText(mon.cpu),
        'gpu' => mon.hasGpu ? percentText(mon.gpu) : '--',
        'ram' => percentText(mon.ram),
        'disk' => percentText(mon.disk),
        _ => formatSpeed(mon.netDown),
      };

  String _subtitle() => switch (id) {
        'cpu' => '${Platform.numberOfProcessors} threads',
        'gpu' => mon.hasGpu ? mon.gpuName : 'No NVIDIA graphics card found',
        'ram' => '${mon.ramUsedGb.toStringAsFixed(1)} of ${mon.ramTotalGb.toStringAsFixed(0)} GB in use',
        'disk' => '${mon.diskName} ${mon.diskUsedGb.toStringAsFixed(0)} of ${mon.diskTotalGb.toStringAsFixed(0)} GB used',
        _ => 'Since DeskView started: ${formatBytes(mon.sessionDown)} down, ${formatBytes(mon.sessionUp)} up',
      };

  // ---------- build ----------

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: mon,
      builder: (context, _) => PageFrame(
        title: spec.title,
        subtitle: _subtitle(),
        onBack: widget.onClose,
        trailing: DvSegments<int>(
          options: const [(0, 'Today'), (1, '7 days'), (2, '30 days')],
          value: range, onChanged: _setRange,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _switcher(context),
          const SizedBox(height: Dv.gap),
          // keyed by reading: switching readings rebuilds the grid and the cards build up again
          Bento(key: ValueKey(id), [
            BentoTile(_hero(context), w: 4, m: 6),
            BentoTile(_liveGraphTile(context), w: 8, m: 6),
            for (final t in _tiles(context)) BentoTile(t, w: 3, m: 3, n: 1, rows: 1),
            BentoTile(_history(context), w: 12, rows: 3),
          ]),
          const SizedBox(height: Dv.gap),
          HwPanel(switch (id) { 'cpu' => HwKind.cpu, 'gpu' => HwKind.gpu, 'ram' => HwKind.ram, 'disk' => HwKind.disk, _ => HwKind.network }, fit: true),
          const SizedBox(height: Dv.gap),
          Bento(key: ValueKey('$id-more'), [
            ..._extras(context),
            if (spec.alertKey != null) BentoTile(_alerts(context), w: 12),
          ]),
        ]),
      ),
    );
  }

  /// The five readings as equal buttons. The open one is highlighted.
  Widget _switcher(BuildContext context) {
    final p = context.pal;
    return LayoutBuilder(builder: (context, box) {
      final cols = box.maxWidth >= 760 ? 5 : (box.maxWidth >= 450 ? 3 : 2);
      return EqualGrid(
        columns: cols, height: 56,
        children: [
          for (final s in _specs)
            Builder(builder: (context) {
              final selected = s.id == id;
              final hot = s.alertKey != null && mon.alerting.contains(s.alertKey);
              return Semantics(
                button: true, selected: selected, label: s.title, excludeSemantics: true,
                child: InkWell(
                  onTap: () => setState(() {
                    id = s.id;
                    side = 0;
                  }),
                  borderRadius: BorderRadius.circular(Dv.radiusInner + 2),
                  child: AnimatedContainer(
                    duration: motion(200), curve: Curves.easeOut,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: selected ? p.accentSoft : p.panel,
                      borderRadius: BorderRadius.circular(Dv.radiusInner + 2),
                      border: Border.all(color: selected ? p.accent : p.line, width: selected ? 1.5 : 1),
                    ),
                    child: Row(children: [
                      Icon(s.icon, size: 18, color: hot ? p.bad : (selected ? p.accent : p.muted)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: selected ? p.text : p.muted)),
                          Text(_liveText(s.id), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: hot ? p.bad : p.muted, fontWeight: hot ? FontWeight.w700 : FontWeight.w400)),
                        ]),
                      ),
                      if (hot) Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: p.bad)),
                    ]),
                  ),
                ),
              );
            }),
        ],
      );
    });
  }

  // ---------- the big number and the last hour ----------

  (double?, String Function(double)) get _liveNumber => switch (id) {
        'cpu' => (mon.cpu, (double v) => '${v.round()}%'),
        'gpu' => (mon.hasGpu ? mon.gpu : null, (double v) => '${v.round()}%'),
        'ram' => (mon.ram, (double v) => '${v.round()}%'),
        'disk' => (mon.disk, (double v) => '${v.round()}%'),
        _ => (mon.netDown, formatSpeed),
      };

  Widget _hero(BuildContext context) {
    final p = context.pal;
    final limit = spec.alertKey != null && Prefs.alertOn(spec.alertKey!) ? Prefs.limitOf(spec.alertKey!) : null;
    final hot = spec.alertKey != null && mon.alerting.contains(spec.alertKey);
    final (value, format) = _liveNumber;
    final style = displayStyle(id == 'net' ? 56 : 76, color: hot ? p.bad : p.text);
    return Tile(
      edge: hot ? p.bad : null,
      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(spec.title, style: TextStyle(color: p.muted, fontSize: 13)),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
          child: value == null ? Text('--', style: style) : CountText(value, format: format, style: style),
        ),
        const SizedBox(height: 8),
        hot
            ? DvChip('Above your $limit% limit', kind: 'bad', dot: true)
            : Text(id == 'net' ? 'download right now' : 'right now', style: TextStyle(color: p.muted, fontSize: 12.5)),
      ]),
    );
  }

  Widget _liveGraphTile(BuildContext context) {
    final p = context.pal;
    final limit = spec.alertKey != null && Prefs.alertOn(spec.alertKey!) ? Prefs.limitOf(spec.alertKey!) : null;
    const n = LiveMonitor.recentMax; // the last hour of saved readings
    List<double> v(String k) => mon.series(k, last: n);
    final lim = limit?.toDouble();
    final Widget graph = switch (id) {
      'cpu' => LineGraph(series: [GraphSeries(v('cpu'), p.accent)], maxY: 100, label: (x) => '100%', limit: lim, history: n),
      'gpu' => LineGraph(series: [GraphSeries(v('gpu'), p.series1)], maxY: 100, label: (x) => '100%', limit: lim, history: n),
      'ram' => LineGraph(series: [GraphSeries(v('ram'), p.good)], maxY: 100, label: (x) => '100%', limit: lim, history: n),
      'disk' => LineGraph(series: [GraphSeries(v('disk_read'), p.series2), GraphSeries(v('disk_write'), p.series1)], minTop: 1048576, label: formatSpeed, history: n),
      _ => LineGraph(series: [GraphSeries(v('net_down'), p.series2), GraphSeries(v('net_up'), p.series1)], minTop: 102400, label: formatSpeed, history: n),
    };
    return Tile(
      icon: Icons.show_chart_rounded, title: 'Last hour', iconColor: _color(p),
      trailing: id == 'disk' || id == 'net'
          ? Row(mainAxisSize: MainAxisSize.min, children: [
              LegendDot(p.series2, id == 'disk' ? 'Read' : 'Download'),
              const SizedBox(width: 14),
              LegendDot(p.series1, id == 'disk' ? 'Write' : 'Upload'),
            ])
          : Text('from the saved readings', style: TextStyle(fontSize: 12, color: p.muted)),
      child: graph,
    );
  }

  List<Widget> _tiles(BuildContext context) {
    final p = context.pal;
    final w = _window();
    String peakNote(MetricStats? s) {
      final t = s?.peakAt;
      if (t == null) return '';
      return range == 0 ? 'at ${clockText(t)}' : whenText(t);
    }

    if (_isPercent) {
      final s = sum?.stats[id];
      final key = spec.alertKey!;
      final on = Prefs.alertOn(key);
      final count = incidents.where((i) => i.metric == key && !i.time.isBefore(w.from)).length;
      final noData = loading && sum == null ? '...' : '--';
      return [
        StatTile(label: 'Average', value: s == null ? noData : percentText(s.avg), note: s == null ? null : '${s.samples} readings'),
        StatTile(label: 'Peak', value: s == null ? noData : percentText(s.peak), note: s == null ? null : peakNote(s), color: s != null && on && s.peak > Prefs.limitOf(key) ? p.warn : null),
        StatTile(label: 'Alerts', value: '$count', note: on ? 'limit ${Prefs.limitOf(key)}%' : 'limit is off', color: count > 0 ? p.warn : null),
        StatTile(label: 'Above limit', value: s == null || !on ? '--' : durationText(s.secondsAbove), note: on ? 'in this period' : 'limit is off'),
      ];
    }
    final a = sum?.stats[id == 'disk' ? 'disk_read' : 'net_down'];
    final b = sum?.stats[id == 'disk' ? 'disk_write' : 'net_up'];
    final one = id == 'disk' ? 'Read' : 'Down';
    final two = id == 'disk' ? 'Write' : 'Up';
    String f(MetricStats? s, double Function(MetricStats) pick) => s == null ? '--' : formatSpeed(pick(s));
    return [
      StatTile(label: '$one average', value: f(a, (s) => s.avg)),
      StatTile(label: '$one peak', value: f(a, (s) => s.peak), note: peakNote(a)),
      StatTile(label: '$two average', value: f(b, (s) => s.avg)),
      StatTile(label: '$two peak', value: f(b, (s) => s.peak), note: peakNote(b)),
    ];
  }

  // ---------- history ----------

  Widget _history(BuildContext context) {
    final p = context.pal;
    final s = sum;
    final buckets = s?.buckets[_key];
    final alertKey = spec.alertKey;
    final limit = alertKey != null && Prefs.alertOn(alertKey) ? Prefs.limitOf(alertKey).toDouble() : null;
    final perHour = range == 0;
    final b0 = buckets;
    final hasData = s != null && !s.isEmpty && b0 != null;

    Widget body;
    if (loading && s == null) {
      body = const Skeleton(double.infinity, double.infinity, radius: 10);
    } else if (s == null || s.isEmpty || b0 == null) {
      body = Prefs.recordHistory
          ? const EmptyNote('Nothing recorded for this period yet', 'DeskView saves a reading every 10 seconds, even with the window closed. Averages and peaks show up after the first minute.', icon: Icons.hourglass_empty_rounded)
          : EmptyNote(
              'History recording is off', 'Turn it on to see averages and peaks over time.', icon: Icons.pause_circle_outline_rounded,
              action: DvButton('Open data settings', () => widget.app.openSettings(tab: 3), kind: 'primary', size: DvSize.sm),
            );
    } else {
      body = BucketChart(
        buckets: b0,
        color: _color(p),
        format: _fmt,
        maxY: _isPercent ? 100 : null,
        limit: limit,
        title: (b) => perHour ? whenText(b.start) : '${weekdayText(b.start)} ${dateText(b.start)}',
        xLabel: (i) {
          if (perHour) return i % 6 == 0 ? '${i.toString().padLeft(2, '0')}:00' : '';
          if (range == 1) return weekdayText(b0[i].start);
          return i % 5 == 0 ? dateText(b0[i].start) : '';
        },
      );
    }

    return Tile(
      icon: Icons.bar_chart_rounded, title: 'History', iconColor: _color(p),
      trailing: id == 'disk' || id == 'net'
          ? DvSegments<int>(
              options: [(0, id == 'disk' ? 'Read' : 'Download'), (1, id == 'disk' ? 'Write' : 'Upload')],
              value: side, onChanged: (v) => setState(() => side = v),
            )
          : null,
      child: Column(children: [
        Expanded(child: body),
        if (hasData) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            child: Align(
              alignment: Alignment.topLeft,
              child: Text(
                '${perHour ? 'Each bar is one hour' : 'Each bar is one day'}. The solid bar is the average and the cap is the highest reading.'
                '${id == 'net' ? ' About ${formatBytes(s!.downBytes)} downloaded and ${formatBytes(s.upBytes)} uploaded in this period.' : ''}',
                maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.muted, height: 1.4),
              ),
            ),
          ),
        ],
      ]),
    );
  }

  // ---------- extras that belong to one reading ----------

  List<BentoTile> _extras(BuildContext context) {
    switch (id) {
      case 'cpu':
        return [const BentoTile(ThreadsPanel(), w: 6, m: 6), const BentoTile(TopProgramsPanel(memory: false), w: 6, m: 6)];
      case 'gpu':
        return [if (mon.hasGpu) BentoTile(_gpuPanel(context), w: 12, rows: 2)];
      case 'ram':
        return [BentoTile(_memoryPanel(context), w: 6, m: 6), const BentoTile(TopProgramsPanel(memory: true), w: 6, m: 6)];
      case 'disk':
        return [const BentoTile(DrivesPanel(), w: 12)];
      default:
        return [BentoTile(_networkPanel(context), w: 12)];
    }
  }

  num? _n(Object? v) => v is num ? v : null;

  /// One small readout: label, value, and a note. Used in grids of equal cells.
  Widget _readout(Pal p, String label, String value, {String? note}) => Column(
        mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: p.muted)),
          const SizedBox(height: 2),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          if (note != null && note.isNotEmpty) Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: p.muted)),
        ],
      );

  Widget _gpuPanel(BuildContext context) {
    final p = context.pal;
    if (!mon.hasGpu) {
      return const Tile(child: EmptyNote('No GPU numbers', 'Live GPU readings need an NVIDIA graphics card and its driver.', icon: Icons.developer_board_off_rounded));
    }
    final hw = mon.gpuHw ?? const <String, dynamic>{};
    final temp = _n(hw['temp_c']), tempMax = _n(hw['temp_limit_c']), power = _n(hw['power_w']), powerMax = _n(hw['power_limit_w']);
    final used = _n(hw['vram_used_gb']), total = _n(hw['vram_total_gb']), fan = _n(hw['fan_pct']);
    final core = _n(hw['core_mhz']), coreMax = _n(hw['core_max_mhz']), mem = _n(hw['mem_mhz']), memMax = _n(hw['mem_max_mhz']);
    final throttle = '${hw['throttle'] ?? ''}';
    final s = sum?.stats;
    final tempAvg = s?['gpu_temp'], powerAvg = s?['gpu_power'];
    final cells = <Widget>[
      if (temp != null)
        _readout(p, 'Temperature', '${temp.round()} °C',
            note: [if (tempMax != null) 'limit ${tempMax.round()}', if (tempAvg != null) 'avg ${tempAvg.avg.round()}, peak ${tempAvg.peak.round()}'].join(', ')),
      if (power != null)
        _readout(p, 'Power', '${power.toStringAsFixed(0)} W',
            note: [if (powerMax != null) 'limit ${powerMax.round()}', if (powerAvg != null) 'avg ${powerAvg.avg.round()}, peak ${powerAvg.peak.round()}'].join(', ')),
      if (used != null && total != null) _readout(p, 'Video memory', '${used.toStringAsFixed(1)} of ${total.toStringAsFixed(0)} GB'),
      if (core != null) _readout(p, 'Core clock', '${core.round()} MHz', note: coreMax != null ? 'up to ${coreMax.round()} MHz' : null),
      if (mem != null) _readout(p, 'Memory clock', '${mem.round()} MHz', note: memMax != null ? 'up to ${memMax.round()} MHz' : null),
      if (fan != null) _readout(p, 'Fan', '${fan.round()}%'),
    ];
    return Tile(
      icon: Icons.thermostat_rounded, title: 'Graphics card', iconColor: p.series1,
      trailing: throttle.isEmpty ? null : DvChip('Slowed down by $throttle', kind: 'warn', dot: true, small: true),
      child: SingleChildScrollView(child: EqualGrid(minCellWidth: 200, height: 62, children: cells)),
    );
  }

  Widget _memoryPanel(BuildContext context) {
    final p = context.pal;
    final free = (mon.ramTotalGb - mon.ramUsedGb).clamp(0, double.infinity);
    final used = sum?.stats['ram_used'];
    return Tile(
      icon: Icons.sd_storage_rounded, title: 'Memory', iconColor: p.good,
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          UsageBar(mon.ram, height: 8),
          const SizedBox(height: 8),
          InfoRow.text('In use', '${mon.ramUsedGb.toStringAsFixed(1)} GB'),
          InfoRow.text('Available', '${free.toStringAsFixed(1)} GB'),
          InfoRow.text('Installed', '${mon.ramTotalGb.toStringAsFixed(0)} GB'),
          if (used != null) Text('In this period it averaged ${used.avg.toStringAsFixed(1)} GB and peaked at ${used.peak.toStringAsFixed(1)} GB.', style: TextStyle(fontSize: 12, color: p.muted)),
        ]),
      ),
    );
  }

  Widget _networkPanel(BuildContext context) {
    final p = context.pal;
    return Tile(
      icon: Icons.swap_vert_rounded, title: 'Right now', iconColor: p.series2,
      trailing: DvButton('Open network tools', () => widget.app.navigate(NavPage.network), kind: 'link', size: DvSize.sm),
      child: SingleChildScrollView(
        child: EqualGrid(minCellWidth: 200, height: 62, children: [
          _readout(p, 'Download', formatSpeed(mon.netDown)),
          _readout(p, 'Upload', formatSpeed(mon.netUp)),
          _readout(p, 'Since DeskView started', '${formatBytes(mon.sessionDown)} down', note: '${formatBytes(mon.sessionUp)} up'),
        ]),
      ),
    );
  }

  // ---------- alerts for this reading ----------

  Widget _alerts(BuildContext context) {
    final p = context.pal;
    final key = spec.alertKey!;
    final on = Prefs.alertOn(key);
    final w = _window();
    final list = incidents.where((i) => i.metric == key && !i.time.isBefore(w.from)).take(6).toList();
    return Tile(
      icon: Icons.notifications_active_rounded, title: 'Alerts', iconColor: p.warn,
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: Text(on ? 'Alert above ${Prefs.limitOf(key)}%' : 'Alerts are off', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.muted))),
        const SizedBox(width: 6),
        DvButton('Change limit', () => widget.app.openSettings(tab: 2), kind: 'link', size: DvSize.sm),
      ]),
      child: list.isEmpty
          ? EmptyNote(
              on ? 'No alerts in this period' : 'Alerts are off',
              on ? '${alertNames[key]} has stayed under its limit.' : 'Turn the limit on in Settings to be told when ${alertNames[key]} gets too high.',
              icon: on ? Icons.check_circle_outline_rounded : Icons.notifications_off_outlined,
            )
          : ListView(padding: EdgeInsets.zero, children: [for (final i in list) AlertLine(i)]),
    );
  }
}

/// One alert from the history: when, how high, how long, and which program was to blame.
class AlertLine extends StatelessWidget {
  const AlertLine(this.i, {super.key, this.showMetric = false});
  final AlertIncident i;
  final bool showMetric;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final name = alertNames[i.metric] ?? i.metric;
    final how = i.ongoing ? 'Still above the limit' : 'Lasted ${durationText(i.durationS!)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 5, right: 12),
          child: Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: i.ongoing ? p.bad : p.warn)),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${showMetric ? '$name reached ' : 'Reached '}${percentText(i.peak)} (limit ${i.limit.round()}%)', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text('${whenText(i.time)}. $how${i.top.isEmpty ? '' : '. Busiest program: ${i.top}'}', style: TextStyle(fontSize: 12.5, color: p.muted)),
          ]),
        ),
        Text(i.notified ? 'Notified' : 'Saved only', style: TextStyle(fontSize: 12, color: p.muted)),
      ]),
    );
  }
}
