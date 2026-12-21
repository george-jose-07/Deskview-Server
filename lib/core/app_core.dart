import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'theme.dart' show accentThemes;

/// Folder that holds DeskView.exe. device_id.txt, prefs.json, shared_folders.json,
/// deskview.log and network_history.json live here, exactly like the Python app.
final String baseDir = p.dirname(Platform.resolvedExecutable);
String basePath(String name) => p.join(baseDir, name);

/// Everything DeskView saves (settings, logs, history) lives in this folder next to the .exe.
/// Files that older versions kept next to the .exe are moved in the first time.
final Directory dataDir = _prepareDataDir();
String dataPath(String name) => p.join(dataDir.path, name);

Directory _prepareDataDir() {
  final dir = Directory(p.join(baseDir, 'MonitorData'));
  try {
    dir.createSync(recursive: true);
    for (final name in ['prefs.json', 'deskview.log', 'network_history.json', 'shared_folders.json', 'device_id.txt']) {
      final old = File(basePath(name)), moved = File(p.join(dir.path, name));
      if (old.existsSync() && !moved.existsSync()) old.renameSync(moved.path);
    }
  } catch (_) {}
  return dir;
}

// ---------- activity log ----------

class AppLog {
  static final ValueNotifier<List<String>> lines = ValueNotifier<List<String>>(const []);
  static final File _file = File(dataPath('deskview.log'));

  static void init() {
    try {
      if (_file.existsSync() && _file.lengthSync() > 1000000) _file.deleteSync();
    } catch (_) {}
  }

  static String _time() {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(n.hour)}:${two(n.minute)}:${two(n.second)}';
  }

  static void add(String message) {
    final line = '${_time()}  $message';
    final next = [...lines.value, line];
    lines.value = next.length > 300 ? next.sublist(next.length - 300) : next;
    debugPrint(line);
    try {
      _file.writeAsStringSync('$line\n', mode: FileMode.append);
    } catch (_) {}
  }

  static void clear() => lines.value = const [];
}

/// Short helper used everywhere (the Python app's log()).
void dlog(String message) => AppLog.add(message);

// ---------- preferences (look, alert limits, history and clean-up) ----------

class Prefs {
  static const modes = ['light', 'dark', 'auto'];
  static String mode = 'auto'; // light, dark, or auto (follows Windows)
  static String accent = 'default'; // a key of accentThemes
  static bool reduceMotion = false;
  static bool glass = true; // frosted glass cards: translucent, blurring the colour behind them

  // alerts: a limit is a percentage (50 to 99). Each one can be switched off on its own.
  static const minLimit = 50, maxLimit = 99;
  static int cpuLimit = 90, gpuLimit = 90, ramLimit = 90;
  static bool cpuAlert = true, gpuAlert = true, ramAlert = true;
  static bool alertNotify = true; // false: alerts are only saved to alert.csv, no Windows notification

  // What the phone may do. Kept only on this laptop, so it can't be changed remotely.
  static bool filesAccess = false; // open the shared folders
  static bool clipboardSync = false;
  static bool askToConnect = false; // "Allow this phone?" before each connection

  // history in MonitorData/usage-YYYY-MM.csv
  static bool recordHistory = true;
  static bool cleanupAuto = false;
  static int cleanupMonths = 3;
  static const cleanupChoices = [1, 3, 6, 12];

  static final File _file = File(dataPath('prefs.json'));

  // Older versions saved one combined name such as "ocean". Keep those people's look.
  static const _legacy = <String, (String, String)>{
    'auto': ('auto', 'default'), 'midnight': ('dark', 'blue'), 'ocean': ('dark', 'teal'),
    'forest': ('dark', 'green'), 'plum': ('dark', 'purple'), 'graphite': ('dark', 'default'),
    'light': ('light', 'default'),
  };

  static int _limit(Object? v, int fallback) => v is num ? v.round().clamp(minLimit, maxLimit).toInt() : fallback;

  static void load() {
    try {
      final saved = jsonDecode(_file.readAsStringSync()) as Map;
      final m = saved['mode'], a = saved['accent'], old = saved['theme'];
      if (m is String && modes.contains(m)) {
        mode = m;
      } else if (old is String && _legacy.containsKey(old)) {
        mode = _legacy[old]!.$1;
        accent = _legacy[old]!.$2;
      }
      if (a is String && accentThemes.containsKey(a)) accent = a;
      reduceMotion = saved['reduce_motion'] == true;
      glass = saved['glass'] != false;
      filesAccess = saved['files_access'] == true;
      clipboardSync = saved['clipboard_sync'] == true;
      askToConnect = saved['ask_to_connect'] == true;

      cpuLimit = _limit(saved['cpu_limit'], 90);
      gpuLimit = _limit(saved['gpu_limit'], 90);
      ramLimit = _limit(saved['ram_limit'], 90);
      cpuAlert = saved['cpu_alert'] != false;
      gpuAlert = saved['gpu_alert'] != false;
      ramAlert = saved['ram_alert'] != false;
      alertNotify = saved['alert_notify'] != false;
      recordHistory = saved['record_history'] != false;
      cleanupAuto = saved['cleanup_auto'] == true;
      final months = saved['cleanup_months'];
      if (months is int && cleanupChoices.contains(months)) cleanupMonths = months;
    } catch (_) {}
  }

  static void save() {
    try {
      _file.writeAsStringSync(jsonEncode({
        'mode': mode, 'accent': accent, 'reduce_motion': reduceMotion, 'glass': glass,
        'cpu_limit': cpuLimit, 'gpu_limit': gpuLimit, 'ram_limit': ramLimit,
        'cpu_alert': cpuAlert, 'gpu_alert': gpuAlert, 'ram_alert': ramAlert,
        'alert_notify': alertNotify,
        'files_access': filesAccess, 'clipboard_sync': clipboardSync, 'ask_to_connect': askToConnect,
        'record_history': recordHistory, 'cleanup_auto': cleanupAuto, 'cleanup_months': cleanupMonths,
      }));
    } catch (_) {}
  }

  static int limitOf(String metric) => switch (metric) { 'cpu' => cpuLimit, 'gpu' => gpuLimit, _ => ramLimit };
  static bool alertOn(String metric) => switch (metric) { 'cpu' => cpuAlert, 'gpu' => gpuAlert, _ => ramAlert };
}

Duration motion(int ms) => Prefs.reduceMotion ? Duration.zero : Duration(milliseconds: ms);

// ---------- small helpers ----------

String cleanName(Object? value, {int limit = 40}) {
  var text = (value ?? '').toString().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).join(' ');
  text = String.fromCharCodes(text.runes.where((c) => c >= 32 && c != 127));
  if (text.length > limit) text = text.substring(0, limit);
  return text.trim();
}

String formatSpeed(num bytesPerSecond) {
  if (bytesPerSecond < 1024) return '${bytesPerSecond.toStringAsFixed(0)} B/s';
  final kb = bytesPerSecond / 1024;
  return kb < 1024 ? '${kb.toStringAsFixed(0)} KB/s' : '${(kb / 1024).toStringAsFixed(1)} MB/s';
}

double round1(num v) => (v * 10).round() / 10;
double round2(num v) => (v * 100).round() / 100;
List asList(Object? v) => v == null ? const [] : (v is List ? v : [v]);
int nowMs() => DateTime.now().millisecondsSinceEpoch;
double nowSec() => DateTime.now().millisecondsSinceEpoch / 1000.0;

// ---------- running Windows tools without a console window ----------

Uint8List _utf16le(String s) {
  final out = Uint8List(s.length * 2);
  for (var i = 0; i < s.length; i++) {
    out[i * 2] = s.codeUnitAt(i) & 0xff;
    out[i * 2 + 1] = s.codeUnitAt(i) >> 8;
  }
  return out;
}

Future<String> runCommand(String exe, List<String> args,
    {Duration timeout = const Duration(seconds: 30)}) async {
  final proc = await Process.start(exe, args);
  final out = proc.stdout.transform(const Utf8Decoder(allowMalformed: true)).join();
  proc.stderr.drain<void>();
  try {
    await proc.exitCode.timeout(timeout);
  } on TimeoutException {
    proc.kill();
  }
  return out.timeout(const Duration(seconds: 3), onTimeout: () => '');
}

/// Runs a fixed PowerShell script (never anything sent by the phone).
Future<String> runPowerShell(String script, {Duration timeout = const Duration(seconds: 30)}) =>
    runCommand('powershell.exe', [
      '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
      '-EncodedCommand', base64.encode(_utf16le(script)),
    ], timeout: timeout);

Future<Map<String, dynamic>?> powerShellJson(String script,
    {Duration timeout = const Duration(seconds: 30)}) async {
  final out = await runPowerShell(script, timeout: timeout);
  final start = out.indexOf('{');
  if (start < 0) return null;
  return jsonDecode(out.substring(start)) as Map<String, dynamic>;
}
