// Live numbers for the Home and Network pages: usage and speed of CPU, GPU, memory, disk and network,
// with the last minute of history for the graphs. It only samples while a page that needs it is open.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/app_core.dart';
import 'system_stats.dart';

const historyLength = 60; // seconds shown in the graphs
const _gb = 1073741824;

class LiveMonitor extends ChangeNotifier {
  LiveMonitor._();
  static final LiveMonitor instance = LiveMonitor._();

  final CpuSampler _cpu = CpuSampler();
  Timer? _timer;
  int _users = 0, _round = 0;
  bool _busy = false;
  double _stoppedAt = 0, _prevAt = 0;
  ({int down, int up, int read, int write})? _prev;

  bool ready = false;

  // usage, 0 to 100
  double cpu = 0, gpu = 0, ram = 0, disk = 0;
  bool hasGpu = false;
  String gpuName = '';
  Map<String, dynamic>? gpuHw;
  List<double> cores = const [];

  // sizes
  double ramUsedGb = 0, ramTotalGb = 0, diskUsedGb = 0, diskTotalGb = 0;
  String diskName = 'C:';

  // speeds, bytes per second
  double netDown = 0, netUp = 0, diskRead = 0, diskWrite = 0;
  // bytes moved since DeskView started
  int sessionDown = 0, sessionUp = 0;

  // slower-changing facts
  List<Map<String, dynamic>> drives = const [], topCpu = const [], topRam = const [];
  Map<String, dynamic>? battery;
  int uptimeSeconds = 0;

  final cpuHistory = <double>[], gpuHistory = <double>[], ramHistory = <double>[];
  final netDownHistory = <double>[], netUpHistory = <double>[];
  final diskReadHistory = <double>[], diskWriteHistory = <double>[];

  /// A page that shows live numbers calls this when it opens, and [release] when it closes.
  void acquire() {
    _users++;
    if (_timer != null) return;
    if (_stoppedAt > 0 && nowSec() - _stoppedAt > 10) _clearHistory(); // don't draw a long flat gap
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _sample());
    _sample();
  }

  void release() {
    if (_users > 0) _users--;
    if (_users == 0) {
      _timer?.cancel();
      _timer = null;
      _stoppedAt = nowSec();
    }
  }

  void _clearHistory() {
    for (final h in [cpuHistory, gpuHistory, ramHistory, netDownHistory, netUpHistory, diskReadHistory, diskWriteHistory]) {
      h.clear();
    }
    _prev = null;
  }

  void _push(List<double> list, double v) {
    list.add(v);
    if (list.length > historyLength) list.removeAt(0);
  }

  /// One line every 5 seconds into MonitorData/history-YYYY-MM.csv (only while a live page is open).
  void _saveRow() {
    try {
      final n = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final file = File(dataPath('history-${n.year}-${two(n.month)}.csv'));
      final line = '${n.year}-${two(n.month)}-${two(n.day)} ${two(n.hour)}:${two(n.minute)}:${two(n.second)},'
          '${cpu.toStringAsFixed(1)},${gpu.toStringAsFixed(1)},${ram.toStringAsFixed(1)},${disk.toStringAsFixed(1)},'
          '${netDown.round()},${netUp.round()},${diskRead.round()},${diskWrite.round()}\n';
      if (!file.existsSync()) {
        file.writeAsStringSync('time,cpu_pct,gpu_pct,ram_pct,disk_used_pct,net_down_bps,net_up_bps,disk_read_bps,disk_write_bps\n');
      }
      file.writeAsStringSync(line, mode: FileMode.append);
    } catch (_) {}
  }

  Future<void> _sample() async {
    if (_busy) return;
    _busy = true;
    try {
      final s = SystemStats.instance;
      final c = await _cpu.cores();
      final mem = s.memory();
      final du = s.diskUsage(s.systemDrive);
      final net = NetCounters.read();
      final io = s.diskBytes();
      final now = nowSec();

      // speeds = change in the counters since the previous sample
      final snapshot = (down: net.down, up: net.up, read: io.read, write: io.write);
      final prev = _prev;
      if (prev != null && now > _prevAt) {
        final dt = now - _prevAt;
        double rate(int cur, int before) {
          final v = (cur - before) / dt;
          return v < 0 ? 0.0 : v; // a counter that restarted counts as 0
        }

        netDown = rate(snapshot.down, prev.down);
        netUp = rate(snapshot.up, prev.up);
        diskRead = rate(snapshot.read, prev.read);
        diskWrite = rate(snapshot.write, prev.write);
        _push(netDownHistory, netDown);
        _push(netUpHistory, netUp);
        _push(diskReadHistory, diskRead);
        _push(diskWriteHistory, diskWrite);
      }
      _prev = snapshot;
      _prevAt = now;
      sessionDown = net.down;
      sessionUp = net.up;

      cores = c;
      cpu = c.isEmpty ? 0.0 : c.reduce((a, b) => a + b) / c.length;
      _push(cpuHistory, cpu);

      if (mem != null && mem.total > 0) {
        ramUsedGb = (mem.total - mem.avail) / _gb;
        ramTotalGb = mem.total / _gb;
        ram = (mem.total - mem.avail) / mem.total * 100;
      }
      _push(ramHistory, ram);

      if (du != null && du.total > 0) {
        diskUsedGb = (du.total - du.free) / _gb;
        diskTotalGb = du.total / _gb;
        disk = (du.total - du.free) / du.total * 100;
      }
      diskName = s.systemDrive.substring(0, 2);

      final nv = s.nvml;
      hasGpu = nv != null;
      if (nv != null) {
        gpu = (nv.gpuUtilization() ?? 0).toDouble();
        if (gpuName.isEmpty) gpuName = nv.name() ?? 'NVIDIA GPU';
        if (_round % 2 == 0) gpuHw = s.gpuHardware();
        _push(gpuHistory, gpu);
      }

      if (_round % 5 == 0) {
        drives = s.drives();
        battery = s.battery();
        uptimeSeconds = s.uptimeSeconds();
      }
      s.refreshProcesses();
      topCpu = s.topCpu;
      topRam = s.topRam;

      if (_round % 5 == 0) _saveRow();
      ready = true;
      _round++;
      notifyListeners();
    } catch (e) {
      // one bad reading is not worth a message every second
    } finally {
      _busy = false;
    }
  }
}
