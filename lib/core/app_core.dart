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

// ---------- preferences (light / dark mode, colour family, reduced motion) ----------

class Prefs {
  static const modes = ['light', 'dark', 'auto'];
  static String mode = 'auto'; // light, dark, or auto (follows Windows)
  static String accent = 'default'; // a key of accentThemes
  static bool reduceMotion = false;
  static final File _file = File(dataPath('prefs.json'));

  // Older versions saved one combined name such as "ocean". Keep those people's look.
  static const _legacy = <String, (String, String)>{
    'auto': ('auto', 'default'), 'midnight': ('dark', 'blue'), 'ocean': ('dark', 'teal'),
    'forest': ('dark', 'green'), 'plum': ('dark', 'purple'), 'graphite': ('dark', 'default'),
    'light': ('light', 'default'),
  };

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
    } catch (_) {}
  }

  static void save() {
    try {
      _file.writeAsStringSync(jsonEncode({'mode': mode, 'accent': accent, 'reduce_motion': reduceMotion}));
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
