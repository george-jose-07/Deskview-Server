// Live numbers for the Home and Network pages, and the background watcher behind them.
//
// It starts when DeskView starts and keeps running with the window closed, because three things depend on it:
//   * history: one row every 10 seconds into MonitorData/usage-YYYY-MM.csv
//   * alerts: CPU, GPU or memory above the limits from Settings (alert.csv, and a notification if wanted)
//   * clean-up: old history is deleted automatically if that is switched on
// With the window open it samples every second and keeps the last minute for the graphs.
// With the window closed it samples every 5 seconds and does the bare minimum.
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/app_core.dart';
import 'alert_engine.dart';
import 'system_stats.dart';
import 'toast.dart';
import 'usage_store.dart';

const historyLength = 60; // seconds shown in the graphs
const _gb = 1073741824;

class LiveMonitor extends ChangeNotifier {
  LiveMonitor._() {
    alerts = AlertEngine(
      store: alertStore,
      config: _alertConfig,
      culprit: _culprit,
      notify: showToast,
      onChange: notifyListeners,
    );
  }
  static final LiveMonitor instance = LiveMonitor._();

  final UsageStore store = UsageStore(dataDir);
  final AlertStore alertStore = AlertStore(dataDir);
  late final AlertEngine alerts;

  final CpuSampler _cpu = CpuSampler();
  Timer? _timer, _cleanupTimer;
  bool _started = false, _busy = false, _wasForeground = false;
  int _users = 0, _round = 0;
  double _bgSince = 0, _prevAt = 0, _lastLogAt = 0;
  ({int down, int up, int read, int write})? _prev;

  /// False while the window is closed to the tray or minimised.
  bool windowVisible = true;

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

  /// The last hour of saved readings (one every 10 seconds), oldest first. It is loaded from the CSV file
  /// when DeskView starts and grows in the background, so graphs never start empty.
  final List<UsageSample> recent = [];
  static const recentMax = 360;

  double? _pick(UsageSample s, String key) => switch (key) {
        'cpu' => s.cpu,
        'gpu' => s.gpu,
        'ram' => s.ram,
        'net_down' => s.netDown,
        'net_up' => s.netUp,
        'disk_read' => s.diskRead,
        _ => s.diskWrite,
      };

  /// The newest [last] values of one reading for a graph: the saved ones, then the live value at the end.
  /// [key] is cpu, gpu, ram, net_down, net_up, disk_read or disk_write.
  List<double> series(String key, {int last = 60}) {
    final out = <double>[];
    for (final s in recent) {
      final v = _pick(s, key);
      if (v != null) out.add(v);
    }
    if (ready && recent.isNotEmpty) {
      final live = switch (key) {
        'cpu' => cpu,
        'gpu' => hasGpu ? gpu : null,
        'ram' => ram,
        'net_down' => netDown,
        'net_up' => netUp,
        'disk_read' => diskRead,
        _ => diskWrite,
      };
      if (live != null) out.add(live);
    }
    return out.length > last ? out.sublist(out.length - last) : out;
  }

  /// Readings that are over their limit right now: any of 'cpu', 'gpu', 'ram'.
  Set<String> get alerting => alerts.active;

  // ---------- starting and pacing ----------

  /// Called once when DeskView starts. [visible] is false when it starts hidden in the tray.
  void start({required bool visible}) {
    if (_started) return;
    _started = true;
    windowVisible = visible;
    _bgSince = nowSec();
    alerts.loadRecent();
    try {
      final cutoff = DateTime.now().subtract(const Duration(hours: 1));
      recent.addAll(store.readRecent(recentMax).where((r) => r.time.isAfter(cutoff)));
    } catch (_) {}
    _schedule(immediate: true);
    Timer(const Duration(seconds: 45), _autoCleanup);
    _cleanupTimer = Timer.periodic(const Duration(hours: 12), (_) => _autoCleanup());
  }

  bool get foreground => _users > 0 && windowVisible;

  /// A page that shows live numbers calls this when it opens, and [release] when it closes.
  void acquire() {
    _users++;
    _modeChanged();
  }

  void release() {
    if (_users > 0) _users--;
    _modeChanged();
  }

  void setWindowVisible(bool v) {
    if (windowVisible == v) return;
    windowVisible = v;
    _modeChanged();
  }

  void _modeChanged() {
    final fg = foreground;
    if (fg == _wasForeground) return;
    _wasForeground = fg;
    if (fg) {
      if (nowSec() - _bgSince > 10) _clearHistory(); // don't draw a long flat gap
    } else {
      _bgSince = nowSec();
    }
    if (_started) _schedule(immediate: fg);
  }

  void _schedule({bool immediate = false}) {
    _timer?.cancel();
    _timer = Timer(immediate ? Duration.zero : Duration(seconds: foreground ? 1 : 5), _tick);
  }

  Future<void> _tick() async {
    await _sample();
    if (_started) _schedule();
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

  // ---------- alerts ----------

  AlertConfig _alertConfig() => AlertConfig(
        limits: {'cpu': Prefs.cpuLimit, 'gpu': Prefs.gpuLimit, 'ram': Prefs.ramLimit},
        enabled: {'cpu': Prefs.cpuAlert, 'gpu': Prefs.gpuAlert, 'ram': Prefs.ramAlert},
        notify: Prefs.alertNotify,
      );

  /// The program using the most CPU or memory, named in the alert. Never throws.
  Future<String> _culprit(String metric) async {
    try {
      final s = SystemStats.instance;
      if (metric == 'gpu') return '';
      if (metric == 'ram') {
        if (s.processesAge > 6) await s.refreshProcessesNow();
        return s.topRam.isEmpty ? '' : '${s.topRam.first['name']}';
      }
      if (s.processesAge > 6 || s.topCpu.isEmpty) {
        // two readings a few seconds apart, so the list covers a real stretch of time
        await s.refreshProcessesNow();
        await Future.delayed(const Duration(seconds: 3));
        await s.refreshProcessesNow();
      }
      return s.topCpu.isEmpty ? '' : '${s.topCpu.first['name']}';
    } catch (_) {
      return '';
    }
  }

  Future<bool> sendTestNotification() => showToast('DeskView', 'Notifications are working. You will see alerts like this one.');

  // ---------- clean-up ----------

  /// Deletes history and alerts older than [months] months. Returns the bytes freed.
  int cleanup(int months) {
    final cutoff = monthsBefore(DateTime.now(), months);
    final freed = store.cleanup(cutoff) + alertStore.trim(cutoff);
    alerts.loadRecent();
    dlog('Clean-up: removed data older than $months month${months == 1 ? '' : 's'} (${formatBytesShort(freed)} freed)');
    return freed;
  }

  /// Deletes every history file and alert.csv. Returns the bytes freed.
  int deleteAllData() {
    final freed = store.deleteAll() + alertStore.clear();
    alerts.loadRecent();
    dlog('All saved history and alerts were deleted (${formatBytesShort(freed)} freed)');
    return freed;
  }

  void _autoCleanup() {
    if (Prefs.cleanupAuto) cleanup(Prefs.cleanupMonths);
  }

  // ---------- one reading ----------

  Future<void> _sample() async {
    if (_busy) return;
    _busy = true;
    try {
      final fg = foreground;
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
      var haveSpeeds = false;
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
        haveSpeeds = true;
        if (fg) {
          _push(netDownHistory, netDown);
          _push(netUpHistory, netUp);
          _push(diskReadHistory, diskRead);
          _push(diskWriteHistory, diskWrite);
        }
      }
      _prev = snapshot;
      _prevAt = now;
      sessionDown = net.down;
      sessionUp = net.up;

      cores = c;
      cpu = c.isEmpty ? 0.0 : c.reduce((a, b) => a + b) / c.length;
      if (fg) _push(cpuHistory, cpu);

      if (mem != null && mem.total > 0) {
        ramUsedGb = (mem.total - mem.avail) / _gb;
        ramTotalGb = mem.total / _gb;
        ram = (mem.total - mem.avail) / mem.total * 100;
      }
      if (fg) _push(ramHistory, ram);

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
        if (!fg || _round % 2 == 0) gpuHw = s.gpuHardware();
        if (fg) _push(gpuHistory, gpu);
      }

      if (_round % 5 == 0) {
        drives = s.drives();
        battery = s.battery();
        uptimeSeconds = s.uptimeSeconds();
      }
      if (fg) {
        s.refreshProcesses();
        topCpu = s.topCpu;
        topRam = s.topRam;
      }

      final stamp = DateTime.now();
      alerts.feed(stamp, cpu: cpu, gpu: hasGpu ? gpu : null, ram: ram);

      // one row every 10 seconds, whether or not the window is open
      if (haveSpeeds && now - _lastLogAt >= logIntervalSeconds - 0.5) {
        _lastLogAt = now;
        double? hw(String key) {
          final v = gpuHw?[key];
          return v is num ? v.toDouble() : null;
        }

        final row = UsageSample(
          time: stamp, cpu: cpu, ram: ram, ramUsedGb: ramUsedGb, disk: disk,
          netDown: netDown, netUp: netUp, diskRead: diskRead, diskWrite: diskWrite,
          gpu: hasGpu ? gpu : null, gpuTemp: hw('temp_c'), gpuPower: hw('power_w'), vramUsedGb: hw('vram_used_gb'),
        );
        recent.add(row); // the graphs use this even when saving to the file is switched off
        if (recent.length > recentMax) recent.removeRange(0, recent.length - recentMax);
        if (Prefs.recordHistory) store.append(row);
      }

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

/// "1.4 MB" for the activity log.
String formatBytesShort(num bytes) {
  if (bytes < 1024) return '${bytes.toStringAsFixed(0)} B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
  final mb = kb / 1024;
  return mb < 1024 ? '${mb.toStringAsFixed(1)} MB' : '${(mb / 1024).toStringAsFixed(2)} GB';
}
