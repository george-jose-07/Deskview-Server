import 'dart:async';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import '../services/device_details.dart';
import '../services/live_monitor.dart';
import '../services/net_tools.dart';
import 'bento.dart';
import 'charts.dart';
import 'motion.dart';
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
  List adapters = const [];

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
    getDeviceDetails().then((d) {
      if (mounted) setState(() => adapters = (d['net'] as List?) ?? const []);
    }, onError: (_) {});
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
      trailing: DvButton('Refresh', _loadWifi, size: DvSize.sm, icon: Icons.refresh_rounded),
      child: ListenableBuilder(
        listenable: mon,
        builder: (context, _) => Bento([
          BentoTile(_liveSpeed(context), w: 12),
          BentoTile(_internet(context), w: 6, m: 6),
          BentoTile(_connection(context), w: 6, m: 6, rows: 4),
          BentoTile(_speedTest(context), w: 6, m: 6),
          BentoTile(_check(context), w: 12),
        ]),
      ),
    );
  }

  // ---------- live speed ----------

  Widget _speedBlock(BuildContext context, String label, double bps, Color color, IconData icon) {
    final p = context.pal;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(color: p.muted, fontSize: 13)),
      ]),
      const SizedBox(height: 2),
      CountText(bps, format: formatSpeed, style: displayStyle(42, color: p.text)),
      Text('${(bps * 8 / 1e6).toStringAsFixed(1)} Mbps', style: TextStyle(fontSize: 12, color: p.muted)),
    ]);
  }

  Widget _liveSpeed(BuildContext context) {
    final p = context.pal;
    return Loadable(
      loading: !mon.ready,
      skeleton: const Tile(child: Skeleton(double.infinity, double.infinity, radius: 12)),
      child: Tile(
        child: LayoutBuilder(builder: (context, box) {
          final left = SizedBox(
            width: 230,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              _speedBlock(context, 'Download', mon.netDown, p.series2, Icons.arrow_downward_rounded),
              const SizedBox(height: 12),
              _speedBlock(context, 'Upload', mon.netUp, p.series1, Icons.arrow_upward_rounded),
            ]),
          );
          if (box.maxWidth < 520) return Center(child: left);
          return Row(children: [
            left,
            const SizedBox(width: 20),
            Expanded(
              child: Column(children: [
                Expanded(
                  child: LineGraph(
                    minTop: 102400, label: formatSpeed,
                    series: [GraphSeries(mon.netDownHistory, p.series2), GraphSeries(mon.netUpHistory, p.series1)],
                  ),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  LegendDot(p.series2, 'Download'),
                  const SizedBox(width: 16),
                  LegendDot(p.series1, 'Upload'),
                  const Spacer(),
                  Text('last 60 seconds  ·  this session ${formatBytes(mon.sessionDown)} down, ${formatBytes(mon.sessionUp)} up', style: TextStyle(fontSize: 12, color: p.muted)),
                ]),
              ]),
            ),
          ]);
        }),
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
      rows.add(InfoRow('Status', Align(alignment: Alignment.centerLeft, child: DvChip(connected ? 'Connected to Wi-Fi' : 'Not on Wi-Fi (wired or offline)', kind: connected ? 'good' : 'warn', small: true))));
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
    for (final a in adapters) {
      if (a['type'] != 'Ethernet') continue;
      rows.add(InfoRow.text('Ethernet', '${a['name']}'));
      rows.add(InfoRow.text('Ethernet status', '${a['status']} · ${a['link']}'));
      if ('${a['ip']}'.isNotEmpty) rows.add(InfoRow.text('Ethernet IP', '${a['ip']}'));
      rows.add(InfoRow.text('Ethernet MAC', '${a['mac']}'));
    }
    return Tile(icon: Icons.wifi_rounded, title: 'Connection', child: SingleChildScrollView(child: Column(children: rows)));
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
    return Tile(
      icon: Icons.public_rounded, title: 'Internet', iconColor: p.good,
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InfoRow('Status', Align(alignment: Alignment.centerLeft, child: DvChip(online == null ? 'Not tracked yet' : (online ? 'Online' : 'Offline'), kind: online == null ? 'muted' : (online ? 'good' : 'bad'), small: true, dot: online != null))),
          InfoRow.text('Uptime, last 24 h', avail == null ? '-' : '${avail.toStringAsFixed(2)}%'),
          InfoRow.text('Data used today', day == null ? '-' : 'Down ${formatBytes(day['down'] as num)}   Up ${formatBytes(day['up'] as num)}'),
          InfoRow.text('Outages recorded', online == null ? '-' : '$outages'),
          const SizedBox(height: 4),
          Text('Outages and daily data are recorded while remote access is on.', style: TextStyle(fontSize: 12, color: p.muted)),
        ]),
      ),
    );
  }

  // ---------- speed test ----------

  Widget _result(BuildContext context, String label, String value) {
    final p = context.pal;
    return Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: TextStyle(fontSize: 12, color: p.muted)),
      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: displayStyle(28, color: p.text))),
    ]);
  }

  Widget _speedTest(BuildContext context) {
    final p = context.pal;
    final s = speed;
    return Tile(
      icon: Icons.speed_rounded, title: 'Speed test', iconColor: p.series1,
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Measures your internet speed with Cloudflare. It uses a little data and takes about 20 seconds.', style: TextStyle(fontSize: 12, color: p.muted)),
          const SizedBox(height: 10),
          Row(children: [
            DvButton(testing ? 'Testing...' : 'Run speed test', testing ? null : _runSpeedTest, kind: 'primary', icon: Icons.play_arrow_rounded),
            const SizedBox(width: 12),
            Expanded(child: Text(testStatus, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.muted))),
          ]),
          if (speedError != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(speedError!, style: TextStyle(fontSize: 12, color: p.bad))),
          if (testing || s != null) ...[
            const SizedBox(height: 12),
            EqualGrid(columns: 4, height: 50, children: testing
                ? [for (var i = 0; i < 4; i++) const SkeletonStat()]
                : [
                    _result(context, 'Download', '${s!['down_mbps']} Mbps'),
                    _result(context, 'Upload', '${s['up_mbps']} Mbps'),
                    _result(context, 'Response', '${s['latency_ms']} ms'),
                    _result(context, 'Jitter', '${s['jitter_ms']} ms'),
                  ]),
          ],
        ]),
      ),
    );
  }

  // ---------- connection check ----------

  Widget _check(BuildContext context) {
    final p = context.pal;
    final q = quality;
    String ping(Map? m) => m == null ? 'not tested' : (m['received'] == 0 ? 'no answer' : '${m['avg_ms']} ms, ${m['loss_pct']}% lost');
    final verdict = q == null ? null : q['verdict'] as Map;
    final level = verdict?['level'] as String? ?? 'good';
    return Tile(
      icon: Icons.health_and_safety_rounded, title: 'Connection check', iconColor: p.good,
      trailing: DvButton(checking ? 'Checking...' : 'Check connection', checking ? null : _runCheck, size: DvSize.sm, kind: 'primary', icon: Icons.fact_check_rounded),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Pings your router and the internet and times DNS lookups (about 10 seconds).', style: TextStyle(fontSize: 12, color: p.muted)),
          if (qualityError != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(qualityError!, style: TextStyle(fontSize: 12, color: p.bad))),
          if (checking) ...[
            const SizedBox(height: 14),
            for (var i = 0; i < 2; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [const Skeleton(9, 9, radius: 5), const SizedBox(width: 10), Skeleton(230.0 - i * 60, 12)]),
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
      ),
    );
  }
}
