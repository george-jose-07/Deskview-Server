import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../core/app_core.dart';
import '../core/win_api.dart';

// ---------- NVIDIA GPU through NVML (optional: no NVIDIA GPU just means no GPU numbers) ----------

class Nvml {
  Nvml._(this.lib, this.handle);
  final DynamicLibrary lib;
  final int handle;

  static Nvml? tryLoad() {
    for (final path in ['nvml.dll', r'C:\Program Files\NVIDIA Corporation\NVSMI\nvml.dll']) {
      try {
        final lib = DynamicLibrary.open(path);
        final init = lib.lookupFunction<Int32 Function(), int Function()>('nvmlInit_v2');
        if (init() != 0) continue;
        final getHandle = lib.lookupFunction<Int32 Function(Uint32, Pointer<IntPtr>),
            int Function(int, Pointer<IntPtr>)>('nvmlDeviceGetHandleByIndex_v2');
        final out = calloc<IntPtr>();
        final rc = getHandle(0, out);
        final h = out.value;
        calloc.free(out);
        if (rc == 0) return Nvml._(lib, h);
      } catch (_) {}
    }
    return null;
  }

  int? u32(String fn, [int? arg]) {
    final out = calloc<Uint32>();
    try {
      int rc;
      if (arg == null) {
        rc = lib.lookupFunction<Int32 Function(IntPtr, Pointer<Uint32>), int Function(int, Pointer<Uint32>)>(fn)(handle, out);
      } else {
        rc = lib.lookupFunction<Int32 Function(IntPtr, Uint32, Pointer<Uint32>),
            int Function(int, int, Pointer<Uint32>)>(fn)(handle, arg, out);
      }
      return rc == 0 ? out.value : null;
    } catch (_) {
      return null;
    } finally {
      calloc.free(out);
    }
  }

  int? u64(String fn) {
    final out = calloc<Uint64>();
    try {
      final rc = lib.lookupFunction<Int32 Function(IntPtr, Pointer<Uint64>),
          int Function(int, Pointer<Uint64>)>(fn)(handle, out);
      return rc == 0 ? out.value : null;
    } catch (_) {
      return null;
    } finally {
      calloc.free(out);
    }
  }

  String? name() {
    final buf = calloc<Uint8>(96);
    try {
      final rc = lib.lookupFunction<Int32 Function(IntPtr, Pointer<Utf8>, Uint32),
          int Function(int, Pointer<Utf8>, int)>('nvmlDeviceGetName')(handle, buf.cast<Utf8>(), 96);
      return rc == 0 ? buf.cast<Utf8>().toDartString() : null;
    } catch (_) {
      return null;
    } finally {
      calloc.free(buf);
    }
  }

  String? driverVersion() {
    final buf = calloc<Uint8>(96);
    try {
      final rc = lib.lookupFunction<Int32 Function(Pointer<Utf8>, Uint32),
          int Function(Pointer<Utf8>, int)>('nvmlSystemGetDriverVersion')(buf.cast<Utf8>(), 96);
      return rc == 0 ? buf.cast<Utf8>().toDartString() : null;
    } catch (_) {
      return null;
    } finally {
      calloc.free(buf);
    }
  }

  int? gpuUtilization() {
    final out = calloc<Uint32>(2);
    try {
      final rc = lib.lookupFunction<Int32 Function(IntPtr, Pointer<Uint32>),
          int Function(int, Pointer<Uint32>)>('nvmlDeviceGetUtilizationRates')(handle, out);
      return rc == 0 ? out[0] : null;
    } catch (_) {
      return null;
    } finally {
      calloc.free(out);
    }
  }

  ({int total, int used})? memory() {
    final out = calloc<Uint64>(3);
    try {
      final rc = lib.lookupFunction<Int32 Function(IntPtr, Pointer<Uint64>),
          int Function(int, Pointer<Uint64>)>('nvmlDeviceGetMemoryInfo')(handle, out);
      return rc == 0 ? (total: out[0], used: out[2]) : null;
    } catch (_) {
      return null;
    } finally {
      calloc.free(out);
    }
  }
}

String _throttleReason(int mask) {
  if (mask == 0) return '';
  if (mask & (0x20 | 0x40) != 0) return 'temperature';
  if (mask & (0x4 | 0x80) != 0) return 'power limit';
  if (mask & 0x8 != 0) return 'hardware slowdown';
  return '';
}

// ---------- CPU load per core (NtQuerySystemInformation, like psutil) ----------

class CpuSampler {
  List<int> _prevIdle = [], _prevTotal = [];

  ({List<int> idle, List<int> total})? _times() {
    final n = Platform.numberOfProcessors;
    final size = n * 48; // SYSTEM_PROCESSOR_PERFORMANCE_INFORMATION is 48 bytes on 64-bit Windows
    final buf = calloc<Uint8>(size);
    final ret = calloc<Uint32>();
    try {
      if (ntQuerySystemInformation(8, buf, size, ret) != 0) return null;
      final bd = buf.asTypedList(size).buffer.asByteData();
      final idle = <int>[], total = <int>[];
      for (var i = 0; i < n; i++) {
        final o = i * 48;
        idle.add(bd.getInt64(o, Endian.little));
        total.add(bd.getInt64(o + 8, Endian.little) + bd.getInt64(o + 16, Endian.little));
      }
      return (idle: idle, total: total);
    } finally {
      calloc.free(buf);
      calloc.free(ret);
    }
  }

  /// Percent busy per core since the previous call.
  Future<List<double>> cores() async {
    if (_prevTotal.isEmpty) {
      final first = _times();
      if (first != null) {
        _prevIdle = first.idle;
        _prevTotal = first.total;
      }
      await Future.delayed(const Duration(milliseconds: 300));
    }
    final now = _times();
    final n = Platform.numberOfProcessors;
    if (now == null) return List.filled(n, 0.0);
    final out = <double>[];
    for (var i = 0; i < now.total.length; i++) {
      final dt = now.total[i] - (i < _prevTotal.length ? _prevTotal[i] : 0);
      final di = now.idle[i] - (i < _prevIdle.length ? _prevIdle[i] : 0);
      out.add(dt > 0 ? ((1 - di / dt) * 100).clamp(0.0, 100.0) : 0.0);
    }
    _prevIdle = now.idle;
    _prevTotal = now.total;
    return out;
  }

  Future<double> total() async {
    final c = await cores();
    return c.isEmpty ? 0 : c.reduce((a, b) => a + b) / c.length;
  }
}

// ---------- network and disk counters ----------

class NetCounters {
  static final Map<int, int> _prevIn = {}, _prevOut = {};
  static int _down = 0, _up = 0;

  /// Bytes received / sent since DeskView started (64-bit, built from Windows' 32-bit counters).
  static ({int down, int up}) read() {
    final size = calloc<Uint32>();
    try {
      getIfTable(nullptr.cast<Uint8>(), size, 0);
      if (size.value < 4) return (down: _down, up: _up);
      final buf = calloc<Uint8>(size.value);
      try {
        if (getIfTable(buf, size, 0) != 0) return (down: _down, up: _up);
        final bd = buf.asTypedList(size.value).buffer.asByteData();
        final rows = bd.getUint32(0, Endian.little);
        for (var i = 0; i < rows; i++) {
          final o = 4 + i * 860; // MIB_IFROW is 860 bytes
          if (o + 860 > size.value) break;
          final type = bd.getUint32(o + 516, Endian.little);
          if (type == 24 || type == 131) continue; // loopback, tunnels
          final index = bd.getUint32(o + 512, Endian.little);
          final inO = bd.getUint32(o + 552, Endian.little);
          final outO = bd.getUint32(o + 576, Endian.little);
          if (_prevIn.containsKey(index)) {
            _down += (inO - _prevIn[index]!) & 0xFFFFFFFF; // survives the 32-bit wrap
            _up += (outO - _prevOut[index]!) & 0xFFFFFFFF;
          }
          _prevIn[index] = inO;
          _prevOut[index] = outO;
        }
      } finally {
        calloc.free(buf);
      }
    } finally {
      calloc.free(size);
    }
    return (down: _down, up: _up);
  }
}

({int read, int write}) _diskBytes() {
  var read = 0, write = 0;
  for (var i = 0; i < 8; i++) {
    final path = '\\\\.\\PhysicalDrive$i'.toNativeUtf16();
    final h = createFile(path, 0, 3, nullptr, 3, 0, 0);
    calloc.free(path);
    if (h == -1 || h == 0) continue;
    final out = calloc<Uint8>(88);
    final got = calloc<Uint32>();
    try {
      if (deviceIoControl(h, 0x70020, nullptr, 0, out, 88, got, nullptr) != 0) {
        final bd = out.asTypedList(88).buffer.asByteData();
        read += bd.getInt64(0, Endian.little);
        write += bd.getInt64(8, Endian.little);
      }
    } finally {
      calloc.free(out);
      calloc.free(got);
      closeHandle(h);
    }
  }
  return (read: read, write: write);
}

// ---------- top programs (NtQuerySystemInformation, refreshed about every 5 seconds) ----------

typedef _Proc = ({int pid, String name, double cpu, int ws});

/// Every running program: id, name, CPU seconds used so far and working set in bytes.
/// Returns null if Windows would not give the list.
List<_Proc>? _listProcesses() {
  const infoClass = 5; // SystemProcessInformation
  const lengthMismatch = -1073741820; // STATUS_INFO_LENGTH_MISMATCH (0xC0000004)
  final needed = calloc<Uint32>();
  var size = 512 * 1024;
  try {
    // the list can grow between calls, so retry with a bigger buffer a few times
    for (var attempt = 0; attempt < 5; attempt++) {
      final buf = calloc<Uint8>(size);
      try {
        final status = ntQuerySystemInformation(infoClass, buf, size, needed);
        if (status == lengthMismatch) {
          size = (needed.value > size ? needed.value : size) + 64 * 1024;
          continue;
        }
        if (status != 0) return null;
        final bd = buf.asTypedList(size).buffer.asByteData();
        final out = <_Proc>[];
        var o = 0;
        while (true) {
          // offsets in SYSTEM_PROCESS_INFORMATION on 64-bit Windows
          final next = bd.getUint32(o, Endian.little);
          final user = bd.getInt64(o + 40, Endian.little);
          final kernel = bd.getInt64(o + 48, Endian.little);
          final nameBytes = bd.getUint16(o + 56, Endian.little);
          final namePtr = bd.getUint64(o + 64, Endian.little);
          final pid = bd.getUint64(o + 80, Endian.little);
          final ws = bd.getUint64(o + 144, Endian.little);
          var name = '';
          if (nameBytes > 0 && namePtr != 0) {
            name = Pointer<Utf16>.fromAddress(namePtr).toDartString(length: nameBytes ~/ 2);
            // Get-Process showed names without ".exe", so keep it that way
            if (name.toLowerCase().endsWith('.exe')) name = name.substring(0, name.length - 4);
          }
          // times are in 100 ns units
          out.add((pid: pid, name: name, cpu: (user + kernel) / 1e7, ws: ws));
          if (next == 0) break;
          o += next;
        }
        return out;
      } finally {
        calloc.free(buf);
      }
    }
    return null;
  } finally {
    calloc.free(needed);
  }
}

class _ProcSampler {
  double at = 0;
  Map<int, double> prev = {};
  List<Map<String, dynamic>> topCpu = [], topRam = [];
  bool busy = false;

  void maybeRefresh() {
    // The CPU list needs two readings. While it is still empty, take the second one after ~1.5 s
    // instead of 4.5 s so "Busiest programs" fills in quickly after start-up.
    final wait = topCpu.isEmpty ? 1.5 : 4.5;
    if (busy || nowSec() - at < wait) return;
    busy = true;
    _run().whenComplete(() => busy = false);
  }

  Future<void> _run() async {
    try {
      final procs = _listProcesses();
      if (procs == null) return; // keep the last list
      final now = nowSec();
      // after a long pause the old reading says nothing about "right now", so start over
      final since = at > 0 ? now - at : 0.0;
      final elapsed = since > 30 ? 0.0 : since;
      final ncpu = Platform.numberOfProcessors;
      final cpuBy = <String, double>{}, ramBy = <String, int>{};
      final nextPrev = <int, double>{};
      for (final proc in procs) {
        final pid = proc.pid;
        if (pid == 0) continue; // the idle process
        final name = proc.name.isEmpty ? '?' : proc.name;
        final cpu = proc.cpu;
        ramBy[name] = (ramBy[name] ?? 0) + proc.ws;
        nextPrev[pid] = cpu;
        if (elapsed > 0 && prev.containsKey(pid)) {
          final used = cpu - prev[pid]!;
          if (used > 0) cpuBy[name] = (cpuBy[name] ?? 0) + used;
        }
      }
      prev = nextPrev;
      at = now;
      if (elapsed > 0) {
        final busiest = cpuBy.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        topCpu = [
          for (final e in busiest.take(6))
            {'name': e.key, 'value': round1((e.value / elapsed / ncpu * 100).clamp(0, 100))}
        ];
      }
      final biggest = ramBy.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      topRam = [for (final e in biggest.take(6)) {'name': e.key, 'value': (e.value / 1048576).round()}];
    } catch (_) {}
  }
}

// ---------- everything the phone dashboard shows ----------

class SystemStats {
  SystemStats._();
  static final SystemStats instance = SystemStats._();

  final Nvml? nvml = Nvml.tryLoad();
  final CpuSampler _statsCpu = CpuSampler();
  final _ProcSampler _procs = _ProcSampler();
  String get systemDrive => '${Platform.environment['SystemDrive'] ?? 'C:'}\\';

  String? gpuName() => nvml?.name();

  ({int total, int free})? diskUsage(String root) {
    final p = root.toNativeUtf16();
    final avail = calloc<Uint64>(), total = calloc<Uint64>(), free = calloc<Uint64>();
    try {
      if (getDiskFreeSpaceEx(p, avail, total, free) == 0) return null;
      return (total: total.value, free: free.value);
    } finally {
      calloc.free(p);
      calloc.free(avail);
      calloc.free(total);
      calloc.free(free);
    }
  }

  ({int total, int avail, int load})? memory() {
    final b = calloc<Uint8>(64);
    try {
      b.asTypedList(64).buffer.asByteData().setUint32(0, 64, Endian.little);
      if (globalMemoryStatusEx(b) == 0) return null;
      final bd = b.asTypedList(64).buffer.asByteData();
      return (total: bd.getUint64(8, Endian.little), avail: bd.getUint64(16, Endian.little), load: bd.getUint32(4, Endian.little));
    } finally {
      calloc.free(b);
    }
  }

  double ramTotalGb() => round2((memory()?.total ?? 0) / 1073741824);
  double storageTotalGb() => round2((diskUsage(systemDrive)?.total ?? 0) / 1073741824);
  int uptimeSeconds() => getTickCount64() ~/ 1000;

  /// Total bytes read from / written to all physical disks since boot.
  ({int read, int write}) diskBytes() => _diskBytes();

  /// The top-programs list is refreshed in the background (at most every ~5 seconds).
  void refreshProcesses() => _procs.maybeRefresh();

  /// Seconds since the top-programs list was last refreshed.
  double get processesAge => _procs.at == 0 ? double.infinity : nowSec() - _procs.at;

  /// Refreshes the top-programs list now and waits for it. Two calls a few seconds apart
  /// give a real CPU reading (the first one only takes a starting point).
  Future<void> refreshProcessesNow() async {
    while (_procs.busy) {
      await Future.delayed(const Duration(milliseconds: 200));
    }
    _procs.busy = true;
    try {
      await _procs._run();
    } finally {
      _procs.busy = false;
    }
  }
  List<Map<String, dynamic>> get topCpu => _procs.topCpu;
  List<Map<String, dynamic>> get topRam => _procs.topRam;

  Map<String, dynamic>? battery() {
    final b = calloc<Uint8>(12);
    try {
      if (getSystemPowerStatus(b) == 0) return null;
      final bd = b.asTypedList(12).buffer.asByteData();
      final flag = bd.getUint8(1), pct = bd.getUint8(2);
      if (flag == 128 || flag == 255 || pct == 255) return null; // desktop PC or no battery
      final plugged = bd.getUint8(0) == 1;
      final secs = bd.getUint32(4, Endian.little);
      return {
        'percent': pct, 'plugged': plugged,
        'minutes_left': (secs != 0xFFFFFFFF && !plugged) ? secs ~/ 60 : null,
      };
    } finally {
      calloc.free(b);
    }
  }

  List<Map<String, dynamic>> drives() {
    final out = <Map<String, dynamic>>[];
    final mask = getLogicalDrives();
    for (var i = 0; i < 26; i++) {
      if (mask & (1 << i) == 0) continue;
      final root = '${String.fromCharCode(65 + i)}:\\';
      final rp = root.toNativeUtf16();
      final type = getDriveType(rp);
      calloc.free(rp);
      if (type != 3) continue; // fixed disks only (no CD drives or USB sticks)
      final u = diskUsage(root);
      if (u == null || u.total == 0) continue;
      out.add({
        'name': root.substring(0, 2),
        'total_gb': round1(u.total / 1073741824),
        'free_gb': round1(u.free / 1073741824),
        'percent': round1((u.total - u.free) / u.total * 100),
      });
    }
    return out;
  }

  Map<String, dynamic> gpuHardware() {
    final n = nvml!;
    final power = n.u32('nvmlDeviceGetPowerUsage');
    final powerLimit = n.u32('nvmlDeviceGetEnforcedPowerLimit');
    final vram = n.memory();
    final reasons = n.u64('nvmlDeviceGetCurrentClocksEventReasons') ?? n.u64('nvmlDeviceGetCurrentClocksThrottleReasons') ?? 0;
    return {
      'temp_c': n.u32('nvmlDeviceGetTemperature', 0),
      'temp_limit_c': n.u32('nvmlDeviceGetTemperatureThreshold', 1),
      'power_w': power != null ? round1(power / 1000) : null,
      'power_limit_w': (powerLimit != null && powerLimit > 0) ? (powerLimit / 1000).round() : null,
      'core_mhz': n.u32('nvmlDeviceGetClockInfo', 0),
      'core_max_mhz': n.u32('nvmlDeviceGetMaxClockInfo', 0),
      'mem_mhz': n.u32('nvmlDeviceGetClockInfo', 2),
      'mem_max_mhz': n.u32('nvmlDeviceGetMaxClockInfo', 2),
      'fan_pct': n.u32('nvmlDeviceGetFanSpeed'),
      'vram_used_gb': vram != null ? round2(vram.used / 1073741824) : null,
      'vram_total_gb': vram != null ? round2(vram.total / 1073741824) : null,
      'throttle': _throttleReason(reasons),
    };
  }

  // network + disk speed since the previous reading, in bytes per second
  double? _rateAt;
  int _pDown = 0, _pUp = 0, _pRead = 0, _pWrite = 0;
  Map<String, int> measureRates() {
    final now = nowSec();
    final net = NetCounters.read();
    final disk = _diskBytes();
    final prevAt = _rateAt;
    final p = (_pDown, _pUp, _pRead, _pWrite);
    _rateAt = now;
    _pDown = net.down;
    _pUp = net.up;
    _pRead = disk.read;
    _pWrite = disk.write;
    if (prevAt == null || now <= prevAt) {
      return {'net_down_bps': 0, 'net_up_bps': 0, 'disk_read_bps': 0, 'disk_write_bps': 0};
    }
    final s = now - prevAt;
    int rate(int cur, int before) {
      final v = ((cur - before) / s).floor();
      return v < 0 ? 0 : v; // a counter that restarted counts as 0
    }
    return {
      'net_down_bps': rate(net.down, p.$1), 'net_up_bps': rate(net.up, p.$2),
      'disk_read_bps': rate(disk.read, p.$3), 'disk_write_bps': rate(disk.write, p.$4),
    };
  }

  static const _wifiMaxAge = 15.0; // seconds
  Future<Map<String, dynamic>>? _wifi;
  double _wifiAt = 0;

  /// The small Wi-Fi block of the stats message (values are the strings netsh prints).
  /// netsh is a separate program, so its answer is reused for [_wifiMaxAge] seconds.
  Future<Map<String, dynamic>> wifiInfo() {
    final cached = _wifi;
    if (cached != null && nowSec() - _wifiAt < _wifiMaxAge) return cached;
    _wifiAt = nowSec();
    final fresh = _readWifi();
    _wifi = fresh;
    // a failed read is not kept
    fresh.then((_) {}, onError: (_) {
      _wifi = null;
    });
    return fresh;
  }

  Future<Map<String, dynamic>> _readWifi() async {
    final raw = await runCommand('netsh', ['wlan', 'show', 'interfaces'], timeout: const Duration(seconds: 10));
    String? extract(String field) {
      final m = RegExp('$field\\s*:\\s*(.+)').firstMatch(raw);
      return m?.group(1)?.trim();
    }

    return {
      'ssid': extract('SSID'), 'signal_percent': extract('Signal'), 'band': extract('Band'),
      'channel': extract('Channel'), 'receive_rate_mbps': extract(r'Receive rate \(Mbps\)'),
      'transmit_rate_mbps': extract(r'Transmit rate \(Mbps\)'), 'state': extract('State'),
    };
  }

  Future<Map<String, dynamic>> collect() async {
    final cores = await _statsCpu.cores();
    final mem = memory();
    final disk = diskUsage(systemDrive);
    _procs.maybeRefresh();
    final used = mem == null ? 0 : mem.total - mem.avail;
    final data = <String, dynamic>{
      'cpu_percent': cores.isEmpty ? 0.0 : round1(cores.reduce((a, b) => a + b) / cores.length),
      'cpu_cores': [for (final c in cores) c.round()],
      'ram_percent': mem == null ? 0.0 : round1(used / mem.total * 100),
      'ram_used_gb': round2(used / 1073741824),
      'ram_total_gb': round2((mem?.total ?? 0) / 1073741824),
      'disk_percent': disk == null || disk.total == 0 ? 0.0 : round1((disk.total - disk.free) / disk.total * 100),
      'disk_total_gb': round2((disk?.total ?? 0) / 1073741824),
      'drives': drives(),
      'gpu_percent': nvml?.gpuUtilization(),
      'gpu_name': gpuName(),
      'gpu_hw': nvml != null ? gpuHardware() : null,
      'disk_name': systemDrive.substring(0, systemDrive.length - 1),
      'top_cpu': _procs.topCpu,
      'top_ram': _procs.topRam,
      'battery': battery(),
      'uptime_s': uptimeSeconds(),
      'wifi': await wifiInfo(),
    };
    data.addAll(measureRates());
    return data;
  }
}