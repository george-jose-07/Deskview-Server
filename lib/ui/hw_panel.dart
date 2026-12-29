// Extra hardware readings (both GPUs, battery, CPU clock, disk response), read through PowerShell.
import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_core.dart';
import '../core/theme.dart';
import '../services/device_details.dart';
import 'bento.dart';
import 'charts.dart';
import 'widgets.dart';

const _script = r'''
$ErrorActionPreference = 'SilentlyContinue'
$mem = @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUAdapterMemory)
$eng = @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine)
$seen = @{}
$gpus = @(Get-ChildItem HKLM:\SOFTWARE\Microsoft\DirectX | ForEach-Object {
  $r = Get-ItemProperty $_.PSPath
  if ($r.Description -and $null -ne $r.AdapterLuid -and $r.Description -notlike '*Basic Render*') {
    $l = [int64]$r.AdapterLuid
    $id = 'luid_0x{0:X8}_0x{1:X8}' -f ($l -shr 32), ($l -band 4294967295)
    $m = $mem | Where-Object { $_.Name -like "$id*" } | Select-Object -First 1
    if ($m -and -not $seen[$id]) {
      $seen[$id] = 1
      $use = ($eng | Where-Object { $_.Name -like "*$id*" } | Group-Object { $_.Name -replace '^pid_\d+_', '' } |
        ForEach-Object { ($_.Group | Measure-Object UtilizationPercentage -Sum).Sum } | Measure-Object -Maximum).Maximum
      @{ id = $id; name = $r.Description; use = [double]$use; vram = [double]$r.DedicatedVideoMemory;
         dedicated = [double]$m.DedicatedUsage; shared = [double]$m.SharedUsage }
    }
  }
})
$c = Get-CimInstance Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'"
$d = Get-CimInstance Win32_PerfRawData_PerfDisk_PhysicalDisk -Filter "Name='_Total'"
$s = Get-CimInstance -Namespace root\wmi BatteryStatus | Select-Object -First 1
$bat = $null
if ($s) {
  $bat = @{
    design = [double](Get-CimInstance -Namespace root\wmi BatteryStaticData | Select-Object -First 1).DesignedCapacity
    full = [double](Get-CimInstance -Namespace root\wmi BatteryFullChargedCapacity | Select-Object -First 1).FullChargedCapacity
    cycles = [int](Get-CimInstance -Namespace root\wmi BatteryCycleCount | Select-Object -First 1).CycleCount
    remaining = [double]$s.RemainingCapacity; charge = [double]$s.ChargeRate; discharge = [double]$s.DischargeRate
    mv = [double]$s.Voltage; plugged = [bool]$s.PowerOnline }
}
@{ gpus = $gpus; battery = $bat
   mhz = [double]$c.ProcessorFrequency * [double]$c.PercentProcessorPerformance / 100
   dt = [double]$d.AvgDisksecPerTransfer; dn = [double]$d.AvgDisksecPerTransfer_Base; freq = [double]$d.Frequency_PerfTime
} | ConvertTo-Json -Depth 4 -Compress
''';

/// Polls only while at least one panel is on screen.
class HwMonitor extends ChangeNotifier {
  HwMonitor._();
  static final instance = HwMonitor._();

  Map<String, dynamic>? data;
  Map<String, dynamic>? details;
  final history = <String, List<double>>{};
  double? diskMs;
  bool failed = false;
  Timer? _timer;
  String? _activeId;
  num? _design;

  /// Some laptops only give the built capacity in the Windows battery report.
  Future<num> _readDesign() async {
    try {
      final r = await powerShellJson(r'''
$f = Join-Path $env:TEMP 'deskview-battery.xml'
powercfg /batteryreport /xml /output $f | Out-Null
[xml]$x = Get-Content $f
Remove-Item $f
@{ design = [double](@($x.BatteryReport.Batteries.Battery)[0].DesignCapacity) } | ConvertTo-Json -Compress
''');
      return (r?['design'] as num?) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// The adapter doing the work now. It changes only when another is clearly busier.
  Map? get activeGpu {
    final gpus = asList(data?['gpus']);
    if (gpus.isEmpty) return null;
    var best = gpus.first, now = gpus.first;
    for (final g in gpus) {
      if ((g['use'] as num) > (best['use'] as num)) best = g;
    }
    now = gpus.firstWhere((g) => g['id'] == _activeId, orElse: () => best);
    if ((best['use'] as num) > (now['use'] as num) + 5) now = best;
    _activeId = now['id'] as String;
    return now as Map;
  }
  int _users = 0;
  bool _busy = false;

  void attach() {
    if (_users++ > 0) return;
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _read());
    _read();
    getDeviceDetails().then((d) {
      details = d;
      notifyListeners();
    }, onError: (_) {});
  }

  void detach() {
    if (--_users > 0) return;
    _timer?.cancel();
  }

  Future<void> _read() async {
    if (_busy) return;
    _busy = true;
    try {
      final d = await powerShellJson(_script);
      if (d == null) throw StateError('no data');
      final old = data;
      if (old != null) {
        final n = (d['dn'] as num) - (old['dn'] as num);
        final t = (d['dt'] as num) - (old['dt'] as num);
        // the raw counters are 32-bit and can wrap, so skip negative steps
        if (n >= 0 && t >= 0) diskMs = n == 0 ? 0 : t / (d['freq'] as num) / n * 1000;
      }
      for (final g in asList(d['gpus'])) {
        final h = history.putIfAbsent(g['id'] as String, () => []);
        h.add((g['use'] as num).toDouble().clamp(0.0, 100.0));
        if (h.length > 60) h.removeAt(0);
      }
      final b = d['battery'] as Map?;
      if (b != null && (b['design'] as num) <= 0) {
        _design ??= await _readDesign();
        b['design'] = _design ?? 0;
      }
      data = d;
      failed = false;
    } catch (_) {
      failed = true;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}

enum HwKind { cpu, gpu, ram, disk, battery, network }

/// Keeps the hardware poll running while its child is on screen.
class HwListen extends StatefulWidget {
  const HwListen(this.builder, {super.key});
  final WidgetBuilder builder;
  @override
  State<HwListen> createState() => _HwListenState();
}

class _HwListenState extends State<HwListen> {
  @override
  void initState() {
    super.initState();
    HwMonitor.instance.attach();
  }

  @override
  void dispose() {
    HwMonitor.instance.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: HwMonitor.instance, builder: (context, _) => widget.builder(context));
}

String _gb(num bytes) => '${(bytes / 1073741824).toStringAsFixed(1)} GB';
String _ghz(num mhz) => '${(mhz / 1000).toStringAsFixed(2)} GHz';

class HwPanel extends StatelessWidget {
  const HwPanel(this.kind, {super.key, this.fit = false});
  final HwKind kind;

  /// True: the card is as tall as its content. False: it fills its grid cell.
  final bool fit;

  /// A large reading with its name underneath.
  Widget _stat(BuildContext context, String label, String value) => Container(
        padding: const EdgeInsets.only(left: 10),
        decoration: BoxDecoration(border: Border(left: BorderSide(color: context.pal.accent, width: 3))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          Text(label, style: TextStyle(fontSize: 12, color: context.pal.muted)),
        ]),
      );

  /// Equal columns that always use the full width of the card.
  Widget _grid(List<Widget> c, double min) => LayoutBuilder(builder: (context, box) {
        if (c.isEmpty) return const SizedBox.shrink();
        final cols = ((box.maxWidth + 12) / (min + 12)).floor().clamp(1, c.length).toInt();
        final width = (box.maxWidth - 12 * (cols - 1)) / cols;
        return Wrap(spacing: 12, runSpacing: 14, children: [for (final w in c) SizedBox(width: width, child: w)]);
      });

  Widget _stats(BuildContext context, Map<String, String> m) =>
      _grid([for (final e in m.entries) _stat(context, e.key, e.value)], 150);

  Widget _meter(BuildContext context, String label, String value, double share, Color color) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(label, style: TextStyle(fontSize: 12, color: context.pal.muted))),
            Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 4),
          UsageBar(share.isFinite ? share.clamp(0.0, 1.0) * 100 : 0, color: color),
        ]),
      );

  /// A tinted block for one device: a GPU, memory stick, drive or adapter.
  Widget _device(BuildContext context, IconData icon, String name, Color color, List<Widget> children) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: context.pal.tint(color, 0.08), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(child: Text(name, maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
          ]),
          ...children,
        ]),
      );

  Widget _devices(List<Widget> c) => _grid(c, 300);

  /// The whole cell is the design capacity: filled = charge now, hatched end = capacity lost to wear.
  Widget _cell(BuildContext context, double left, double full, double design) {
    final p = context.pal;
    final whole = design > full ? design : full;
    final charge = (left / whole * 1000).clamp(0, 1000).round();
    final worn = ((whole - full) / whole * 1000).clamp(0, 1000 - charge).round();
    final color = left / full < 0.2 ? p.bad : p.good;
    return Row(children: [
      Expanded(
        child: Container(
          height: 64,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(border: Border.all(color: p.muted, width: 2), borderRadius: BorderRadius.circular(14)),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (charge > 0) Expanded(flex: charge, child: ColoredBox(color: color)),
              if (1000 - charge - worn > 0) Expanded(flex: 1000 - charge - worn, child: ColoredBox(color: p.tint(color, 0.16))),
              if (worn > 0)
                Expanded(
                  flex: worn,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft, end: Alignment(-0.7, -0.4), tileMode: TileMode.repeated,
                        colors: [Color(0x66888888), Color(0x66888888), Colors.transparent, Colors.transparent],
                        stops: [0, 0.5, 0.5, 1],
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
      Container(width: 7, height: 24, color: p.muted),
    ]);
  }

  List<Widget> _content(BuildContext context) {
    final p = context.pal;
    final hw = HwMonitor.instance;
    final d = hw.data, info = hw.details;
    switch (kind) {
      case HwKind.cpu:
        final cpu = info?['cpu'] as Map?;
        final now = d?['mhz'] as num?, rated = cpu?['max_mhz'] as num?;
        return [
          _stats(context, {
            if (now != null) 'Current clock': _ghz(now),
            if (cpu != null) 'Cores / threads': '${cpu['cores']} / ${cpu['threads']}',
            if (cpu?['l2_kb'] is num) 'L2 cache': '${((cpu!['l2_kb'] as num) / 1024).toStringAsFixed(1)} MB',
            if (cpu?['l3_kb'] is num) 'L3 cache': '${((cpu!['l3_kb'] as num) / 1024).toStringAsFixed(1)} MB',
          }),
          if (now != null && rated != null) _meter(context, 'Clock against rated ${_ghz(rated)}', _ghz(now), now / rated, p.accent),
        ];
      case HwKind.gpu:
        var i = 0;
        return [
          _devices([
            for (final g in asList(d?['gpus']))
              _device(context, Icons.developer_board_rounded, '${g['name']}', i.isEven ? p.series1 : p.series2, [
                const SizedBox(height: 8),
                SizedBox(
                  height: 90,
                  child: LineGraph(series: [GraphSeries(hw.history[g['id']] ?? [], i++ % 2 == 0 ? p.series1 : p.series2)], maxY: 100, label: (_) => '100%'),
                ),
                _meter(context, 'Usage', '${(g['use'] as num).clamp(0, 100).round()}%', (g['use'] as num) / 100, p.accent),
                _meter(context, 'Dedicated memory', '${_gb(g['dedicated'] as num)} of ${_gb(g['vram'] as num)}', (g['dedicated'] as num) / (g['vram'] as num), p.accent),
                const SizedBox(height: 8),
                Text('Shared memory in use: ${_gb(g['shared'] as num)}', style: TextStyle(fontSize: 12, color: p.muted)),
              ]),
          ]),
        ];
      case HwKind.ram:
        final ram = info?['ram'] as Map?;
        if (ram == null) return [];
        return [
          _stats(context, {
            'Speed': ram['mhz'] == null ? 'Unknown' : '${ram['mhz']} MHz',
            'Type': '${ram['type'] ?? 'Unknown'}',
            'Sticks / slots': '${asList(ram['sticks']).length} / ${ram['slots'] ?? '?'}',
          }),
          const SizedBox(height: 14),
          _devices([
            for (final s in asList(ram['sticks']))
              _device(context, Icons.sd_storage_rounded, '${s['slot'] ?? 'Stick'}: ${s['gb']} GB ${s['maker'] ?? ''}', p.good, const []),
          ]),
        ];
      case HwKind.disk:
        return [
          _stats(context, {'Response time': hw.diskMs == null ? 'Measuring…' : '${hw.diskMs!.toStringAsFixed(1)} ms'}),
          const SizedBox(height: 14),
          _devices([
            for (final x in asList(info?['disks']))
              _device(context, Icons.storage_rounded, '${x['name']}', p.series2, [
                const SizedBox(height: 6),
                Text('${x['rpm'] ?? x['kind'] ?? 'Speed not reported'}'),
              ]),
          ]),
        ];
      case HwKind.network:
        return [
          _devices([
            for (final a in asList(info?['net']))
              _device(context, a['type'] == 'Wi-Fi' ? Icons.wifi_rounded : Icons.settings_ethernet_rounded, '${a['type']}: ${a['name']}', p.accent, [
                const SizedBox(height: 6),
                for (final (label, key) in const [('Status', 'status'), ('Link speed', 'link'), ('IP address', 'ip'), ('MAC address', 'mac'), ('Driver', 'driver')])
                  if ('${a[key] ?? ''}'.isNotEmpty) Text('$label: ${a[key]}', style: const TextStyle(fontSize: 12)),
              ]),
          ]),
        ];
      case HwKind.battery:
        final b = d?['battery'] as Map?;
        if (b == null) return [if (d != null) const Text('No battery details reported')];
        final design = (b['design'] as num).toDouble(), full = (b['full'] as num).toDouble(), left = (b['remaining'] as num).toDouble();
        final plugged = b['plugged'] == true;
        final mw = (plugged ? b['charge'] : b['discharge']) as num;
        final mv = b['mv'] as num;
        final todo = plugged ? full - left : left;
        final min = mw > 0 && todo > 0 ? (todo / mw * 60).round() : null;
        String wh(num v) => v > 0 ? '${(v / 1000).toStringAsFixed(1)} Wh' : 'Not reported';
        return [
          if (full > 0) ...[
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('${(left / full * 100).clamp(0, 100).round()}%', style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w700)),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Text(
                      min == null ? (plugged ? 'Plugged in' : 'On battery') : '${min ~/ 60} h ${min % 60} min ${plugged ? 'until full' : 'left'}',
                      style: TextStyle(color: p.muted)),
                ),
              ),
            ]),
            const SizedBox(height: 6),
            _cell(context, left, full, design),
            if (design > full) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Hatched end: capacity lost to wear', style: TextStyle(fontSize: 11, color: p.muted))),
            const SizedBox(height: 14),
          ],
          _stats(context, {
            'Remaining': wh(left),
            'Full charge now': wh(full),
            'When built': wh(design),
            if (design > 0 && full > 0) 'Health': '${(full / design * 100).round()}%',
            plugged ? 'Charging at' : 'Drawing': '${(mw / 1000).toStringAsFixed(1)} W',
            if (mv > 0) 'Current': '${(mw / mv).toStringAsFixed(2)} A',
            if (mv > 0) 'Voltage': '${(mv / 1000).toStringAsFixed(2)} V',
            if ((b['cycles'] as num) > 0) 'Charge cycles': '${b['cycles']}',
          }),
        ];
    }
  }

  @override
  Widget build(BuildContext context) => HwListen((context) {
        final hw = HwMonitor.instance;
        final children = <Widget>[
          Text(const ['Processor details', 'Graphics cards', 'Memory details', 'Disk details', 'Battery', 'Network adapters'][kind.index],
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          if (hw.failed) const Text('Could not read live details. Retrying in a few seconds.'),
          if (hw.data == null && !hw.failed) const Text('Reading…'),
          ..._content(context),
        ];
        if (fit) {
          return Tile(wrap: true, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children));
        }
        // Fill the cell: spare height is shared between the parts instead of left at the bottom.
        return Tile(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              primary: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
              ),
            ),
          ),
        );
      });
}
