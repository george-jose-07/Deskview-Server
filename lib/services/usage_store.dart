// Everything DeskView records about this laptop, kept as plain CSV files in MonitorData.
//
//   usage-YYYY-MM.csv   one row every 10 seconds: CPU, GPU, memory, disk and network
//   alert.csv           one row each time CPU, GPU or memory goes over its limit, and when it recovers
//
// Nothing in this file needs Flutter, so it can be tested with plain `dart`.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

const logIntervalSeconds = 10;

String _two(int v) => v.toString().padLeft(2, '0');

/// 2026-12-20 14:05:09 (local time). Sorts correctly as plain text, which cleanup relies on.
String csvTime(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';

/// The moment [months] calendar months before [now]. The day is capped at 28 so every month has it,
/// which can only keep a few extra days of data, never delete too much.
DateTime monthsBefore(DateTime now, int months) {
  final total = now.year * 12 + (now.month - 1) - months;
  return DateTime(total ~/ 12, total % 12 + 1, math.min(now.day, 28), now.hour, now.minute);
}

String _cell(String s) => s.replaceAll(RegExp(r'[,"\r\n]'), ' ').trim();

String _fileName(File f) => f.uri.pathSegments.isEmpty ? f.path : f.uri.pathSegments.last;

// ---------- appending ----------

/// Appends lines to CSV files. If a file is locked (for example it is open in Excel) the lines wait
/// in memory and are written with the next row, so nothing is lost.
class CsvAppender {
  CsvAppender(this.header);
  final String header;
  final Map<String, List<String>> _waiting = {};

  /// Returns true when everything, including earlier waiting lines, reached the disk.
  bool add(String path, String line) {
    final queue = _waiting.putIfAbsent(path, () => []);
    queue.add(line);
    try {
      final f = File(path);
      final fresh = !f.existsSync() || f.lengthSync() == 0;
      f.writeAsStringSync('${fresh ? '$header\n' : ''}${queue.join('\n')}\n', mode: FileMode.append);
      queue.clear();
      return true;
    } catch (_) {
      if (queue.length > 5000) queue.removeRange(0, queue.length - 5000);
      return false;
    }
  }
}

// ---------- usage rows ----------

const usageHeader = 'time,cpu_pct,gpu_pct,ram_pct,ram_used_gb,disk_used_pct,gpu_temp_c,gpu_power_w,'
    'vram_used_gb,net_down_bps,net_up_bps,disk_read_bps,disk_write_bps';

// column of each reading in a usage row
const _col = <String, int>{
  'cpu': 1, 'gpu': 2, 'ram': 3, 'ram_used': 4, 'disk': 5, 'gpu_temp': 6, 'gpu_power': 7,
  'vram_used': 8, 'net_down': 9, 'net_up': 10, 'disk_read': 11, 'disk_write': 12,
};

class UsageSample {
  const UsageSample({
    required this.time, required this.cpu, required this.ram, required this.ramUsedGb, required this.disk,
    required this.netDown, required this.netUp, required this.diskRead, required this.diskWrite,
    this.gpu, this.gpuTemp, this.gpuPower, this.vramUsedGb,
  });
  final DateTime time;
  final double cpu, ram, ramUsedGb, disk, netDown, netUp, diskRead, diskWrite;
  final double? gpu, gpuTemp, gpuPower, vramUsedGb; // empty in the file when there is no GPU reading

  /// Reads one row of a usage file. Null for the header line or a damaged row.
  static UsageSample? parse(String line) {
    final f = line.trim().split(',');
    if (f.length < 13) return null;
    final t = DateTime.tryParse(f[0]);
    double? d(int i) => double.tryParse(f[i]);
    final cpu = d(1), ram = d(3);
    if (t == null || cpu == null || ram == null) return null;
    return UsageSample(
      time: t, cpu: cpu, gpu: d(2), ram: ram, ramUsedGb: d(4) ?? 0, disk: d(5) ?? 0,
      gpuTemp: d(6), gpuPower: d(7), vramUsedGb: d(8),
      netDown: d(9) ?? 0, netUp: d(10) ?? 0, diskRead: d(11) ?? 0, diskWrite: d(12) ?? 0,
    );
  }

  String toCsv() {
    String n(double? v, int digits) => v == null ? '' : v.toStringAsFixed(digits);
    return '${csvTime(time)},${n(cpu, 1)},${n(gpu, 1)},${n(ram, 1)},${n(ramUsedGb, 2)},${n(disk, 1)},'
        '${n(gpuTemp, 0)},${n(gpuPower, 1)},${n(vramUsedGb, 2)},'
        '${netDown.round()},${netUp.round()},${diskRead.round()},${diskWrite.round()}';
  }
}

// ---------- summaries ----------

class MetricStats {
  const MetricStats({required this.avg, required this.peak, required this.low, required this.peakAt, required this.samples, required this.secondsAbove});
  final double avg, peak, low;
  final DateTime? peakAt;
  final int samples;
  final int secondsAbove; // time spent over the limit that was passed to the summary
}

/// One bar of a history chart (an hour or a day).
class Bucket {
  const Bucket({required this.start, required this.avg, required this.peak, required this.samples});
  final DateTime start;
  final double avg, peak;
  final int samples; // 0 means nothing was recorded in this bar
}

class UsageSummary {
  const UsageSummary({
    required this.from, required this.to, required this.bucketMinutes, required this.samples,
    required this.stats, required this.buckets, required this.downBytes, required this.upBytes,
  });
  final DateTime from, to;
  final int bucketMinutes, samples;
  final Map<String, MetricStats> stats; // by reading: cpu, gpu, ram, disk, net_down, net_up, disk_read, ...
  final Map<String, List<Bucket>> buckets;
  final double downBytes, upBytes; // estimated from the speeds that were recorded

  bool get isEmpty => samples == 0;
}

/// Reads the given usage files and boils them down to averages, peaks and chart bars for [from] to [to].
/// [limits] (for example {'cpu': 90}) are used to count how long a reading stayed above its limit.
UsageSummary summarizeUsage({
  required List<String> paths, required DateTime from, required DateTime to,
  required int bucketMinutes, required Map<String, double> limits,
}) {
  final n = math.max(1, (to.difference(from).inMinutes / bucketMinutes).ceil());
  final keys = _col.keys.toList();
  final sum = {for (final k in keys) k: 0.0};
  final cnt = {for (final k in keys) k: 0};
  final peak = {for (final k in keys) k: double.negativeInfinity};
  final low = {for (final k in keys) k: double.infinity};
  final above = {for (final k in keys) k: 0};
  final peakAt = <String, DateTime>{};
  final bSum = {for (final k in keys) k: List<double>.filled(n, 0)};
  final bCnt = {for (final k in keys) k: List<int>.filled(n, 0)};
  final bPeak = {for (final k in keys) k: List<double>.filled(n, 0)};
  var samples = 0;
  var down = 0.0, up = 0.0;
  DateTime? prev;

  for (final path in paths) {
    List<String> lines;
    try {
      lines = File(path).readAsLinesSync();
    } catch (_) {
      continue;
    }
    for (final line in lines) {
      if (line.isEmpty) continue;
      final first = line.codeUnitAt(0);
      if (first < 48 || first > 57) continue; // the header line
      final fields = line.split(',');
      if (fields.length < 6) continue;
      final t = DateTime.tryParse(fields[0]);
      if (t == null || t.isBefore(from) || !t.isBefore(to)) continue;

      // how many seconds this row stands for: rows are 10 s apart, and after a longer gap
      // (DeskView was not running) a row only stands for its own 10 s
      final gap = prev == null ? logIntervalSeconds : t.difference(prev).inSeconds;
      final dt = gap > 30 ? logIntervalSeconds : math.max(1, gap);
      prev = t;
      samples++;
      final bi = math.min(n - 1, math.max(0, t.difference(from).inMinutes ~/ bucketMinutes));

      for (final e in _col.entries) {
        if (e.value >= fields.length) continue;
        final v = double.tryParse(fields[e.value]);
        if (v == null) continue;
        final k = e.key;
        sum[k] = sum[k]! + v;
        cnt[k] = cnt[k]! + 1;
        if (v > peak[k]!) {
          peak[k] = v;
          peakAt[k] = t;
        }
        if (v < low[k]!) low[k] = v;
        final limit = limits[k];
        if (limit != null && v > limit) above[k] = above[k]! + dt;
        bSum[k]![bi] += v;
        bCnt[k]![bi] += 1;
        if (v > bPeak[k]![bi]) bPeak[k]![bi] = v;
        if (k == 'net_down') down += v * dt;
        if (k == 'net_up') up += v * dt;
      }
    }
  }

  final stats = <String, MetricStats>{};
  final buckets = <String, List<Bucket>>{};
  for (final k in keys) {
    if (cnt[k]! == 0) continue;
    stats[k] = MetricStats(
      avg: sum[k]! / cnt[k]!, peak: peak[k]!, low: low[k]!, peakAt: peakAt[k],
      samples: cnt[k]!, secondsAbove: above[k]!,
    );
    buckets[k] = [
      for (var i = 0; i < n; i++)
        Bucket(
          start: from.add(Duration(minutes: i * bucketMinutes)),
          avg: bCnt[k]![i] == 0 ? 0 : bSum[k]![i] / bCnt[k]![i],
          peak: bPeak[k]![i], samples: bCnt[k]![i],
        ),
    ];
  }
  return UsageSummary(
    from: from, to: to, bucketMinutes: bucketMinutes, samples: samples,
    stats: stats, buckets: buckets, downBytes: down, upBytes: up,
  );
}

// ---------- the usage files ----------

class StorageInfo {
  const StorageInfo({required this.files, required this.bytes, this.oldest, this.newest});
  final int files, bytes;
  final DateTime? oldest, newest; // first day of the oldest / newest month on disk
}

class UsageStore {
  UsageStore(this.dir);
  final Directory dir;
  final CsvAppender _out = CsvAppender(usageHeader);

  // "history-" files are what older versions wrote. They are listed and cleaned up, but not charted.
  static final _namePattern = RegExp(r'^(usage|history)-(\d{4})-(\d{2})\.csv$');

  String _path(String name) => '${dir.path}${Platform.pathSeparator}$name';
  File fileForMonth(int year, int month) => File(_path('usage-$year-${_two(month)}.csv'));

  void append(UsageSample s) => _out.add(fileForMonth(s.time.year, s.time.month).path, s.toCsv());

  List<File> _files({required bool legacy}) {
    try {
      final out = <File>[];
      for (final e in dir.listSync()) {
        if (e is! File) continue;
        final m = _namePattern.firstMatch(_fileName(e));
        if (m == null || (!legacy && m.group(1) != 'usage')) continue;
        out.add(e);
      }
      out.sort((a, b) => a.path.compareTo(b.path));
      return out;
    } catch (_) {
      return const [];
    }
  }

  StorageInfo info() {
    var bytes = 0, count = 0;
    DateTime? oldest, newest;
    for (final f in _files(legacy: true)) {
      final m = _namePattern.firstMatch(_fileName(f))!;
      final month = DateTime(int.parse(m.group(2)!), int.parse(m.group(3)!));
      try {
        bytes += f.lengthSync();
      } catch (_) {}
      count++;
      if (oldest == null || month.isBefore(oldest)) oldest = month;
      if (newest == null || month.isAfter(newest)) newest = month;
    }
    return StorageInfo(files: count, bytes: bytes, oldest: oldest, newest: newest);
  }

  /// The newest [count] rows that were saved, oldest first. Only the end of the file is read, so it is quick
  /// even when the month's file is large.
  List<UsageSample> readRecent(int count, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final out = <UsageSample>[];
    var month = DateTime(n.year, n.month);
    for (var i = 0; i < 2 && out.length < count; i++) {
      final f = fileForMonth(month.year, month.month);
      month = DateTime(month.year, month.month - 1);
      if (!f.existsSync()) continue;
      try {
        final raf = f.openSync();
        List<String> lines;
        try {
          final len = raf.lengthSync();
          final start = math.max(0, len - 200 * 1024);
          raf.setPositionSync(start);
          lines = utf8.decode(raf.readSync(len - start), allowMalformed: true).split('\n');
          if (start > 0 && lines.isNotEmpty) lines.removeAt(0); // the first line is cut in half
        } finally {
          raf.closeSync();
        }
        final rows = <UsageSample>[];
        for (var j = lines.length - 1; j >= 0 && rows.length < count - out.length; j--) {
          final row = UsageSample.parse(lines[j]);
          if (row != null) rows.add(row);
        }
        out.insertAll(0, rows.reversed);
      } catch (_) {}
    }
    return out;
  }

  Future<UsageSummary> summarize(DateTime from, DateTime to, int bucketMinutes, Map<String, double> limits) {
    final paths = <String>[];
    var month = DateTime(from.year, from.month);
    while (month.isBefore(to)) {
      final f = fileForMonth(month.year, month.month);
      if (f.existsSync()) paths.add(f.path);
      month = DateTime(month.year, month.month + 1);
    }
    // the files can be large, so they are read away from the screen's thread
    return Isolate.run(() => summarizeUsage(paths: paths, from: from, to: to, bucketMinutes: bucketMinutes, limits: limits));
  }

  /// Deletes everything recorded before [cutoff]. Whole old months are deleted, the month that
  /// contains the cutoff is trimmed row by row. Returns the bytes freed.
  int cleanup(DateTime cutoff) {
    var freed = 0;
    for (final f in _files(legacy: true)) {
      final m = _namePattern.firstMatch(_fileName(f))!;
      final y = int.parse(m.group(2)!), mo = int.parse(m.group(3)!);
      try {
        if (!DateTime(y, mo + 1).isAfter(cutoff)) {
          freed += f.lengthSync();
          f.deleteSync();
        } else if (DateTime(y, mo).isBefore(cutoff)) {
          freed += _trim(f, cutoff);
        }
      } catch (_) {}
    }
    return freed;
  }

  int deleteAll() {
    var freed = 0;
    for (final f in _files(legacy: true)) {
      try {
        freed += f.lengthSync();
        f.deleteSync();
      } catch (_) {}
    }
    return freed;
  }
}

/// Rewrites [f] without the rows older than [cutoff]. Returns the bytes freed.
int _trim(File f, DateTime cutoff) {
  final before = f.lengthSync();
  final keep = csvTime(cutoff);
  final lines = f.readAsLinesSync();
  final out = <String>[];
  for (var i = 0; i < lines.length; i++) {
    // the first line is the header; every other line starts with its time, which sorts as text
    if (i == 0 || lines[i].compareTo(keep) >= 0) out.add(lines[i]);
  }
  f.writeAsStringSync('${out.join('\n')}\n');
  return before - f.lengthSync();
}

// ---------- alert.csv ----------

const alertHeader = 'time,metric,event,value_pct,limit_pct,duration_s,busiest_program,notified';

/// event is "exceeded" when a reading goes over its limit and "recovered" when it comes back down
/// (the recovered row carries the highest value and how long it lasted).
class AlertEvent {
  const AlertEvent({
    required this.time, required this.metric, required this.event, required this.value, required this.limit,
    this.durationS = 0, this.top = '', this.notified = false,
  });
  final DateTime time;
  final String metric, event, top;
  final double value, limit;
  final int durationS;
  final bool notified;

  String toCsv() => '${csvTime(time)},$metric,$event,${value.toStringAsFixed(1)},${limit.toStringAsFixed(0)},'
      '$durationS,${_cell(top)},${notified ? 'yes' : 'no'}';

  static AlertEvent? parse(String line) {
    final f = line.split(',');
    if (f.length < 8) return null;
    final t = DateTime.tryParse(f[0]);
    final value = double.tryParse(f[3]), limit = double.tryParse(f[4]);
    if (t == null || value == null || limit == null) return null;
    return AlertEvent(
      time: t, metric: f[1], event: f[2], value: value, limit: limit,
      durationS: int.tryParse(f[5]) ?? 0, top: f[6], notified: f[7].trim() == 'yes',
    );
  }
}

class AlertStore {
  AlertStore(this.dir);
  final Directory dir;
  final CsvAppender _out = CsvAppender(alertHeader);

  File get file => File('${dir.path}${Platform.pathSeparator}alert.csv');

  void append(AlertEvent e) => _out.add(file.path, e.toCsv());

  /// Oldest first.
  List<AlertEvent> read({DateTime? since}) {
    try {
      if (!file.existsSync()) return const [];
      final out = <AlertEvent>[];
      for (final line in file.readAsLinesSync()) {
        final e = AlertEvent.parse(line);
        if (e == null || (since != null && e.time.isBefore(since))) continue;
        out.add(e);
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  int get bytes {
    try {
      return file.existsSync() ? file.lengthSync() : 0;
    } catch (_) {
      return 0;
    }
  }

  /// Drops the rows older than [cutoff]. Returns the bytes freed.
  int trim(DateTime cutoff) {
    try {
      if (!file.existsSync()) return 0;
      return _trim(file, cutoff);
    } catch (_) {
      return 0;
    }
  }

  int clear() {
    try {
      if (!file.existsSync()) return 0;
      final n = file.lengthSync();
      file.deleteSync();
      return n;
    } catch (_) {
      return 0;
    }
  }
}
