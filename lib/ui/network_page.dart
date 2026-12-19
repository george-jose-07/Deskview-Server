import 'dart:async';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import '../services/live_monitor.dart';
import '../services/net_tools.dart';
import 'charts.dart';
import 'page_frame.dart';
import 'skeletons.dart';
import 'widgets.dart';

/// Live network speed, the current connection, internet health, a speed test and a connection check.
class NetworkPage extends StatefulWidget {
  const NetworkPage(this.app, {super.key});
  final AppState app;
  @override
  State<NetworkPage> createState() => _NetworkPageState();
}

class _NetworkPageState extends State<NetworkPage> {
  final mon = LiveMonitor.instance;
  Timer? _timer;

  Map<String, dynamic>? wifi;
  String? wifiError;

  bool testing = false;
  String testStatus = '';
  Map<String, dynamic>? speed;
  String? speedError;

  bool checking = false;
  Map<String, dynamic>? quality;
  String? qualityError;

  @override
  void initState() {
    super.initState();
    mon.acquire();
    _loadWifi();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _loadWifi());
  }

  @override
  void dispose() {
    _timer?.cancel();
    mon.release();
    super.dispose();
  }

  Future<void> _loadWifi() async {
    try {
      final w = await readWifiConnection();
      if (!mounted) return;
      setState(() {
        wifi = w;
        wifiError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => wifiError = e.toString());
    }
  }

  Future<void> _runSpeedTest() async {
    if (testing) return;
    setState(() {
      testing = true;
      speed = null;
      speedError = null;
      testStatus = 'Checking response time...';
    });
    try {
      final lat = await speedLatency();
      if (!mounted) return;
      setState(() => testStatus = 'Testing download speed...');
      final down = await speedDownload();
      if (!mounted) return;
      setState(() => testStatus = 'Testing upload speed...');
      final up = await speedUpload();
      if (!mounted) return;
      setState(() {
        speed = {...lat, ...down, ...up};
        testStatus = '';
      });
    } catch (e) {
      if (mounted) setState(() => speedError = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          testing = false;
          testStatus = '';
        });
      }
    }
  }

  Future<void> _runCheck() async {
    if (checking) return;
    setState(() {
      checking = true;
      quality = null;
      qualityError = null;
    });
    try {
      final q = await checkConnectionQuality();
      if (mounted) setState(() => quality = q);
    } catch (e) {
      if (mounted) setState(() => qualityError = e.toString());
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageFrame(
      title: 'Network',
      subtitle: 'Live speed, your connection and its health.',
      trailing: DvButton('Refresh', _loadWifi, height: 34),
      child: ListenableBuilder(
        listenable: mon,
        builder: (context, _) => Column(children: [
          _liveSpeed(context),
          const SizedBox(height: 14),
          TwoUp(_connection(context), _internet(context)),
          const SizedBox(height: 14),
          TwoUp(_speedTest(context), _check(context)),
        ]),
      ),
    );
  }

  // ---------- live speed ----------

  Widget _speedBlock(BuildContext context, String label, double bps, Color color, IconData icon) {
    final p = context.pal;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(color: p.muted)),
      ]),
      const SizedBox(height: 4),
      Text(formatSpeed(bps), style: displayStyle(44, color: p.text)),
      Text('${(bps * 8 / 1e6).toStringAsFixed(1)} Mbps', style: TextStyle(fontSize: 12, color: p.muted)),
    ]);
  }

  Widget _liveSpeedSkeleton() => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 40, runSpacing: 12, children: [
          for (var i = 0; i < 2; i++)
            const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Skeleton(84, 14),
              SizedBox(height: 8),
              Skeleton(124, 40, radius: 8),
              SizedBox(height: 6),
              Skeleton(64, 11),
            ]),
          const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Skeleton(130, 14),
            SizedBox(height: 12),
            Skeleton(150, 12),
            SizedBox(height: 8),
            Skeleton(130, 12),
          ]),
        ]),
        const SizedBox(height: 12),
        const Skeleton(double.infinity, 130, radius: 8),
        const SizedBox(height: 8),
        const Skeleton(210, 11),
      ]);

  Widget _liveSpeed(BuildContext context) {
    final p = context.pal;
    return Panel(
      padding: 18,
      child: Loadable(
        loading: !mon.ready,
        skeleton: _liveSpeedSkeleton(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 40, runSpacing: 12, children: [
            _speedBlock(context, 'Download', mon.netDown, p.series2, Icons.arrow_downward_rounded),
            _speedBlock(context, 'Upload', mon.netUp, p.series1, Icons.arrow_upward_rounded),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Since DeskView started', style: TextStyle(color: p.muted)),
              const SizedBox(height: 10),
              Text('Downloaded ${formatBytes(mon.sessionDown)}'),
              const SizedBox(height: 2),
              Text('Uploaded ${formatBytes(mon.sessionUp)}'),
            ]),
          ]),
          const SizedBox(height: 12),
          LineGraph(
            height: 130, minTop: 102400, label: formatSpeed,
            series: [GraphSeries(mon.netDownHistory, p.series2), GraphSeries(mon.netUpHistory, p.series1)],
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 16, children: [LegendDot(p.series2, 'Download'), LegendDot(p.series1, 'Upload'), Text('last 60 seconds', style: TextStyle(fontSize: 12, color: p.muted))]),
        ]),
      ),
    );
  }

  // ---------- connection ----------

  String? _s(Object? v) {
    final t = (v ?? '').toString().trim();
    return t.isEmpty ? null : t;
  }

  Widget _connection(BuildContext context) {
    final p = context.pal;
    final w = wifi;
    final rows = <Widget>[];
    if (w == null) {
      rows.add(wifiError == null
          ? const SkeletonInfoRows(count: 8)
          : Text(wifiError!, style: TextStyle(fontSize: 13, color: p.bad)));
    } else {
      final connected = w['connected'] == true;
      rows.add(InfoRow('Status', Align(alignment: Alignment.centerLeft, child: DvChip(connected ? 'Connected to Wi-Fi' : 'Not on Wi-Fi (wired or offline)', kind: connected ? 'good' : 'warn'))));
      void add(String label, Object? v) {
        final t = _s(v);
        if (t != null) rows.add(InfoRow.text(label, t));
      }

      add('Network', w['ssid']);
      final signal = w['signal_percent'];
      if (signal is num) {
        final c = signal >= 60 ? p.good : (signal >= 35 ? p.warn : p.bad);
        rows.add(InfoRow('Signal', Row(children: [
          Expanded(child: UsageBar(signal.toDouble(), color: c)),
          const SizedBox(width: 10),
          Text('${signal.round()}%', style: const TextStyle(fontSize: 13)),
        ])));
      }
      add('Band', w['band']);
      if (w['channel'] != null) add('Channel', w['channel']);
      add('Standard', w['radio']);
      if (w['rx_mbps'] != null || w['tx_mbps'] != null) add('Link speed', '${w['rx_mbps'] ?? '-'} / ${w['tx_mbps'] ?? '-'} Mbps (receive / send)');
      final sec = [_s(w['auth']), _s(w['cipher'])].whereType<String>().join(' · ');
      add('Security', sec);
      add('Adapter', w['adapter']);
      add('IP address', w['local_ip']);
      add('Router', w['router_ip']);
      final dns = (w['dns'] as List?)?.join(', ');
      add('DNS servers', dns);
    }
    return Panel(
      padding: 18,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const SectionTitle(Icons.wifi_rounded, 'Connection'), ...rows]),
    );
  }

  // ---------- internet health ----------

  Widget _internet(BuildContext context) {
    final p = context.pal;
    final snap = networkMonitor.snapshot();
    final online = snap['online'] as bool?;
    final avail = snap['availability_24h'] as num?;
    final outages = (snap['outages'] as List).length;
    final n = DateTime.now();
    final today = '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
    Map? day;
    for (final d in (snap['days'] as List)) {
      if ((d as Map)['date'] == today) day = d;
    }
    return Panel(
      padding: 18,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionTitle(Icons.public_rounded, 'Internet'),
        InfoRow('Status', Align(alignment: Alignment.centerLeft, child: DvChip(online == null ? 'Not tracked yet' : (online ? 'Online' : 'Offline'), kind: online == null ? 'muted' : (online ? 'good' : 'bad')))),
        InfoRow.text('Uptime, last 24 h', avail == null ? '-' : '${avail.toStringAsFixed(2)}%'),
        InfoRow.text('Data used today', day == null ? '-' : 'Down ${formatBytes(day['down'] as num)}   Up ${formatBytes(day['up'] as num)}'),
        InfoRow.text('Outages recorded', online == null ? '-' : '$outages'),
        const SizedBox(height: 6),
        Text('Outages and daily data are recorded while remote access is on.', style: TextStyle(fontSize: 12, color: p.muted)),
      ]),
    );
  }

  // ---------- speed test ----------

  Widget _result(BuildContext context, String label, String value) {
    final p = context.pal;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: TextStyle(fontSize: 12, color: p.muted)),
      Text(value, style: displayStyle(30, color: p.text)),
    ]);
  }

  Widget _speedTest(BuildContext context) {
    final p = context.pal;
    final s = speed;
    return Panel(
      padding: 18,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionTitle(Icons.speed_rounded, 'Speed test'),
        Text('Measures your internet speed with Cloudflare. It uses a little data and takes about 20 seconds.', style: TextStyle(fontSize: 12, color: p.muted)),
        const SizedBox(height: 12),
        Row(children: [
          DvButton(testing ? 'Testing...' : 'Run speed test', testing ? null : _runSpeedTest, kind: 'primary', height: 36),
          const SizedBox(width: 12),
          Expanded(child: Text(testStatus, style: TextStyle(fontSize: 12, color: p.muted))),
        ]),
        if (speedError != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(speedError!, style: TextStyle(fontSize: 12, color: p.bad))),
        if (testing) ...[
          const SizedBox(height: 14),
          const Wrap(spacing: 30, runSpacing: 10, children: [
            SkeletonStat(width: 96), SkeletonStat(width: 80), SkeletonStat(width: 70), SkeletonStat(width: 60),
          ]),
        ],
        if (s != null) ...[
          const SizedBox(height: 14),
          Wrap(spacing: 30, runSpacing: 10, children: [
            _result(context, 'Download', '${s['down_mbps']} Mbps'),
            _result(context, 'Upload', '${s['up_mbps']} Mbps'),
            _result(context, 'Response', '${s['latency_ms']} ms'),
            _result(context, 'Jitter', '${s['jitter_ms']} ms'),
          ]),
        ],
      ]),
    );
  }

  // ---------- connection check ----------

  Widget _check(BuildContext context) {
    final p = context.pal;
    final q = quality;
    String ping(Map? m) => m == null ? 'not tested' : (m['received'] == 0 ? 'no answer' : '${m['avg_ms']} ms, ${m['loss_pct']}% lost');
    final verdict = q == null ? null : q['verdict'] as Map;
    final level = verdict?['level'] as String? ?? 'good';
    return Panel(
      padding: 18,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionTitle(Icons.health_and_safety_rounded, 'Connection check'),
        Text('Pings your router and the internet and times DNS lookups (about 10 seconds).', style: TextStyle(fontSize: 12, color: p.muted)),
        const SizedBox(height: 12),
        DvButton(checking ? 'Checking...' : 'Check connection', checking ? null : _runCheck, height: 36),
        if (qualityError != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(qualityError!, style: TextStyle(fontSize: 12, color: p.bad))),
        if (checking) ...[
          const SizedBox(height: 14),
          for (var i = 0; i < 2; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                const Skeleton(9, 9, radius: 5),
                const SizedBox(width: 10),
                Skeleton(230.0 - i * 60, 12),
              ]),
            ),
          const SizedBox(height: 6),
          const SkeletonInfoRows(count: 3, labelWidth: 90),
        ],
        if (q != null && verdict != null) ...[
          const SizedBox(height: 14),
          for (final m in (verdict['messages'] as List))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(width: 9, height: 9, margin: const EdgeInsets.only(top: 5, right: 10), decoration: BoxDecoration(shape: BoxShape.circle, color: p.kind(level))),
                Expanded(child: Text('$m', style: const TextStyle(fontSize: 13))),
              ]),
            ),
          const SizedBox(height: 6),
          InfoRow.text('Router', ping(q['router'] as Map?), labelWidth: 90),
          InfoRow.text('Internet', ping(q['internet'] as Map?), labelWidth: 90),
          for (final d in (q['dns'] as List))
            InfoRow.text('DNS ${(d as Map)['server']}', d['ms'] == null ? 'no answer' : '${d['ms']} ms', labelWidth: 90),
        ],
      ]),
    );
  }
}
