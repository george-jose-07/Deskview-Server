import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Folder that holds DeskView.exe. device_id.txt, prefs.json, shared_folders.json,
/// deskview.log and network_history.json live here, exactly like the Python app.
final String baseDir = p.dirname(Platform.resolvedExecutable);
String basePath(String name) => p.join(baseDir, name);

// ---------- activity log ----------

class AppLog {
  static final ValueNotifier<List<String>> lines = ValueNotifier<List<String>>(const []);
  static final File _file = File(basePath('deskview.log'));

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

// ---------- preferences (theme + reduced motion) ----------

class Prefs {
  static const themes = ['auto', 'midnight', 'ocean', 'forest', 'plum', 'graphite', 'light'];
  static const themeTitles = {
    'auto': 'Auto', 'midnight': 'Midnight', 'ocean': 'Ocean', 'forest': 'Forest',
    'plum': 'Plum', 'graphite': 'Graphite', 'light': 'Light',
  };
  static String theme = 'auto';
  static bool reduceMotion = false;
  static final File _file = File(basePath('prefs.json'));

  static void load() {
    try {
      final saved = jsonDecode(_file.readAsStringSync()) as Map;
      if (themes.contains(saved['theme'])) theme = saved['theme'] as String;
      reduceMotion = saved['reduce_motion'] == true;
    } catch (_) {}
  }

  static void save() {
    try {
      _file.writeAsStringSync(jsonEncode({'theme': theme, 'reduce_motion': reduceMotion}));
    } catch (_) {}
  }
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
