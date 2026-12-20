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
import 'controls.dart';
import 'monitor_panels.dart';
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
          const SizedBox(height: 14),
          _hero(context),
          const SizedBox(height: 14),
          _history(context),
          const SizedBox(height: 14),
          ..._extras(context),
          if (spec.alertKey != null) ...[const SizedBox(height: 14), _alerts(context)],
        ]),
      ),
    );
  }

  Widget _switcher(BuildContext context) {
    final p = context.pal;
    return Wrap(spacing: 8, runSpacing: 8, children: [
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
              borderRadius: BorderRadius.circular(12),
              child: AnimatedContainer(
                duration: motion(160),
                padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
                decoration: BoxDecoration(
                  color: selected ? p.accentSoft : p.panel,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: selected ? p.accent : p.line, width: selected ? 1.5 : 1),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(s.icon, size: 17, color: selected ? p.accent : p.muted),
                  const SizedBox(width: 8),
                  Text(s.title, style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500, color: selected ? p.text : p.muted)),
                  const SizedBox(width: 10),
                  Text(_liveText(s.id), style: TextStyle(fontSize: 12.5, color: hot ? p.bad : p.muted, fontWeight: hot ? FontWeight.w700 : FontWeight.w400)),
                  if (hot) ...[const SizedBox(width: 6), Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: p.bad))],
                ]),
              ),
            ),
          );
        }),
    ]);
  }

  // ---------- the top panel: big number, stats, live graph ----------

  Widget _hero(BuildContext context) {
    final p = context.pal;
    final limit = spec.alertKey != null && Prefs.alertOn(spec.alertKey!) ? Prefs.limitOf(spec.alertKey!) : null;
    final hot = spec.alertKey != null && mon.alerting.contains(spec.alertKey);
    final big = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(_liveText(id), style: displayStyle(id == 'net' ? 52 : 68, color: hot ? p.bad : p.text)),
      const SizedBox(height: 6),
      hot
          ? DvChip('Above your $limit% limit', kind: 'bad', dot: true)
          : Text(id == 'net' ? 'download right now' : 'right now', style: TextStyle(color: p.muted, fontSize: 12.5)),
    ]);
    final tiles = Wrap(spacing: 10, runSpacing: 10, children: _tiles(context));

    return Panel(
      padding: 18,
      edge: hot ? p.bad : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LayoutBuilder(builder: (context, c) {
          if (c.maxWidth >= 760) {
            return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              SizedBox(width: 230, child: big),
              Expanded(child: tiles),
            ]);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [big, const SizedBox(height: 14), tiles]);
        }),
        const SizedBox(height: 16),
        Text('Last hour, from the saved readings', style: TextStyle(fontSize: 12, color: p.muted)),
        const SizedBox(height: 4),
        _liveGraph(context, limit),
      ]),
    );
  }

  Widget _liveGraph(BuildContext context, int? limit) {
    final p = context.pal;
    const n = LiveMonitor.recentMax; // the last hour of saved readings
    List<double> v(String k) => mon.series(k, last: n);
    final lim = limit?.toDouble();
    return switch (id) {
      'cpu' => LineGraph(series: [GraphSeries(v('cpu'), p.accent)], maxY: 100, label: (x) => '100%', height: 120, limit: lim, history: n),
      'gpu' => LineGraph(series: [GraphSeries(v('gpu'), p.series1)], maxY: 100, label: (x) => '100%', height: 120, limit: lim, history: n),
      'ram' => LineGraph(series: [GraphSeries(v('ram'), p.good)], maxY: 100, label: (x) => '100%', height: 120, limit: lim, history: n),
      'disk' => LineGraph(series: [GraphSeries(v('disk_read'), p.series2), GraphSeries(v('disk_write'), p.series1)], minTop: 1048576, label: formatSpeed, height: 120, history: n),
      _ => LineGraph(series: [GraphSeries(v('net_down'), p.series2), GraphSeries(v('net_up'), p.series1)], minTop: 102400, label: formatSpeed, height: 120, history: n),
    };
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
      StatTile(label: '$one average', value: f(a, (s) => s.avg), width: 170),
      StatTile(label: '$one peak', value: f(a, (s) => s.peak), note: peakNote(a), width: 170),
      StatTile(label: '$two average', value: f(b, (s) => s.avg), width: 170),
      StatTile(label: '$two peak', value: f(b, (s) => s.peak), note: peakNote(b), width: 170),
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

    Widget body;
    if (loading && s == null) {
      body = const Skeleton(double.infinity, 170, radius: 10);
    } else if (s == null || s.isEmpty || buckets == null) {
      body = Prefs.recordHistory
          ? const EmptyNote('Nothing recorded for this period yet', 'DeskView saves a reading every 10 seconds, even with the window closed. Averages and peaks show up after the first minute.', icon: Icons.hourglass_empty_rounded)
          : EmptyNote(
              'History recording is off', 'Turn it on to see averages and peaks over time.', icon: Icons.pause_circle_outline_rounded,
              action: DvButton('Open data settings', () => widget.app.openSettings(tab: 3), kind: 'primary', height: 34),
            );
    } else {
      body = BucketChart(
        buckets: buckets,
        color: _color(p),
        format: _fmt,
        maxY: _isPercent ? 100 : null,
        limit: limit,
        title: (b) => perHour ? whenText(b.start) : '${weekdayText(b.start)} ${dateText(b.start)}',
        xLabel: (i) {
          if (perHour) return i % 6 == 0 ? '${i.toString().padLeft(2, '0')}:00' : '';
          if (range == 1) return weekdayText(buckets[i].start);
          return i % 5 == 0 ? dateText(buckets[i].start) : '';
        },
      );
    }

    return Panel(
      padding: 18,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: SectionTitle(Icons.bar_chart_rounded, 'History')),
          if (id == 'disk' || id == 'net')
            DvSegments<int>(
              options: [(0, id == 'disk' ? 'Read' : 'Download'), (1, id == 'disk' ? 'Write' : 'Upload')],
              value: side, onChanged: (v) => setState(() => side = v),
            ),
        ]),
        const SizedBox(height: 6),
        body,
        if (s != null && !s.isEmpty) ...[
          const SizedBox(height: 10),
          Text(
            '${perHour ? 'Each bar is one hour' : 'Each bar is one day'}. The solid bar is the average and the cap is the highest reading.'
            '${id == 'net' ? ' About ${formatBytes(s.downBytes)} downloaded and ${formatBytes(s.upBytes)} uploaded in this period.' : ''}',
            style: TextStyle(fontSize: 12, color: p.muted, height: 1.4),
          ),
        ],
      ]),
    );
  }

  // ---------- extras that belong to one reading ----------

  List<Widget> _extras(BuildContext context) {
    switch (id) {
      case 'cpu':
        return [const TwoUp(ThreadsPanel(), TopProgramsPanel(memory: false))];
      case 'gpu':
        return [_gpuPanel(context)];
      case 'ram':
        return [TwoUp(_memoryPanel(context), const TopProgramsPanel(memory: true))];
      case 'disk':
        return [const DrivesPanel()];
      default:
        return [_networkPanel(context)];
    }
  }

  num? _n(Object? v) => v is num ? v : null;

  Widget _gpuPanel(BuildContext context) {
    final p = context.pal;
    if (!mon.hasGpu) {
      return const Panel(child: EmptyNote('No GPU numbers', 'Live GPU readings need an NVIDIA graphics card and its driver.', icon: Icons.developer_board_off_rounded));
    }
    final hw = mon.gpuHw ?? const <String, dynamic>{};
    final temp = _n(hw['temp_c']), tempMax = _n(hw['temp_limit_c']), power = _n(hw['power_w']), powerMax = _n(hw['power_limit_w']);
    final used = _n(hw['vram_used_gb']), total = _n(hw['vram_total_gb']), fan = _n(hw['fan_pct']);
    final core = _n(hw['core_mhz']), coreMax = _n(hw['core_max_mhz']), mem = _n(hw['mem_mhz']), memMax = _n(hw['mem_max_mhz']);
    final throttle = '${hw['throttle'] ?? ''}';
    final s = sum?.stats;
    final tempAvg = s?['gpu_temp'], powerAvg = s?['gpu_power'];

    Widget row(String label, String value, {String? note}) => InfoRow(
          label,
          Row(children: [
            Text(value, style: const TextStyle(fontSize: 13)),
            if (note != null) ...[const SizedBox(width: 10), Text(note, style: TextStyle(fontSize: 12, color: p.muted))],
          ]),
          labelWidth: 150,
        );

    return Panel(
      padding: 18,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionTitle(Icons.thermostat_rounded, 'Graphics card'),
        if (throttle.isNotEmpty)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: DvChip('Slowed down by $throttle', kind: 'warn', dot: true)),
        if (temp != null)
          row('Temperature', '${temp.round()} °C',
              note: [if (tempMax != null) 'limit ${tempMax.round()} °C', if (tempAvg != null) 'average ${tempAvg.avg.round()}, peak ${tempAvg.peak.round()}'].join(', ')),
        if (power != null)
          row('Power', '${power.toStringAsFixed(0)} W',
              note: [if (powerMax != null) 'limit ${powerMax.round()} W', if (powerAvg != null) 'average ${powerAvg.avg.round()}, peak ${powerAvg.peak.round()}'].join(', ')),
        if (used != null && total != null) row('Video memory', '${used.toStringAsFixed(1)} of ${total.toStringAsFixed(0)} GB'),
        if (core != null) row('Core clock', '${core.round()} MHz', note: coreMax != null ? 'up to ${coreMax.round()} MHz' : null),
        if (mem != null) row('Memory clock', '${mem.round()} MHz', note: memMax != null ? 'up to ${memMax.round()} MHz' : null),
        if (fan != null) row('Fan', '${fan.round()}%'),
      ]),
    );
  }

  Widget _memoryPanel(BuildContext context) {
    final p = context.pal;
    final free = (mon.ramTotalGb - mon.ramUsedGb).clamp(0, double.infinity);
    final used = sum?.stats['ram_used'];
    return Panel(
      padding: 16,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionTitle(Icons.sd_storage_rounded, 'Memory'),
        UsageBar(mon.ram, height: 8),
        const SizedBox(height: 12),
        InfoRow.text('In use', '${mon.ramUsedGb.toStringAsFixed(1)} GB'),
        InfoRow.text('Available', '${free.toStringAsFixed(1)} GB'),
        InfoRow.text('Installed', '${mon.ramTotalGb.toStringAsFixed(0)} GB'),
        if (used != null) Text('In this period it averaged ${used.avg.toStringAsFixed(1)} GB and peaked at ${used.peak.toStringAsFixed(1)} GB.', style: TextStyle(fontSize: 12, color: p.muted)),
      ]),
    );
  }

  Widget _networkPanel(BuildContext context) {
    return Panel(
      padding: 16,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionTitle(Icons.swap_vert_rounded, 'Right now'),
        InfoRow.text('Download', formatSpeed(mon.netDown)),
        InfoRow.text('Upload', formatSpeed(mon.netUp)),
        InfoRow.text('Since DeskView started', '${formatBytes(mon.sessionDown)} down, ${formatBytes(mon.sessionUp)} up'),
        const SizedBox(height: 6),
        Align(alignment: Alignment.centerLeft, child: DvButton('Open network tools', () => widget.app.navigate(NavPage.network), kind: 'link', height: 32)),
      ]),
    );
  }

  // ---------- alerts for this reading ----------

  Widget _alerts(BuildContext context) {
    final p = context.pal;
    final key = spec.alertKey!;
    final on = Prefs.alertOn(key);
    final w = _window();
    final list = incidents.where((i) => i.metric == key && !i.time.isBefore(w.from)).take(6).toList();
    return Panel(
      padding: 18,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: SectionTitle(Icons.notifications_active_rounded, 'Alerts')),
          Text(on ? 'Alert above ${Prefs.limitOf(key)}%' : 'Alerts are off', style: TextStyle(fontSize: 12.5, color: p.muted)),
          const SizedBox(width: 8),
          DvButton('Change limit', () => widget.app.openSettings(tab: 2), kind: 'link', height: 32),
        ]),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(on ? 'No alerts in this period. ${alertNames[key]} has stayed under its limit.' : 'Turn the limit on in Settings to be told when ${alertNames[key]} gets too high.',
                style: TextStyle(color: p.muted, fontSize: 13)),
          )
        else
          for (final i in list) AlertLine(i),
      ]),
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
