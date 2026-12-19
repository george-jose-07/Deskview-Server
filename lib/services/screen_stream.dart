// Screen capture -> JPEG frames over the "screen" data channel.
// GDI does the capture and the resize; a worker isolate does the JPEG encoding so the
// window never stutters.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:image/image.dart' as img;

import '../core/app_core.dart';
import '../core/win_api.dart';
import 'chan.dart';

/// max_width: picture width sent to the phone, quality: JPEG 1-95, fps: maximum frames per second,
/// sharp: better scaling for text (bigger frames, slower).
const List<Map<String, Object>> qualityLevels = [
  {'max_width': 480, 'quality': 30, 'fps': 4, 'sharp': false}, // 0
  {'max_width': 640, 'quality': 35, 'fps': 5, 'sharp': false}, // 1 low
  {'max_width': 800, 'quality': 45, 'fps': 6, 'sharp': false}, // 2
  {'max_width': 960, 'quality': 50, 'fps': 8, 'sharp': false}, // 3 medium
  {'max_width': 1280, 'quality': 60, 'fps': 10, 'sharp': false}, // 4 high
  {'max_width': 1600, 'quality': 70, 'fps': 12, 'sharp': true}, // 5
  {'max_width': 1920, 'quality': 75, 'fps': 15, 'sharp': true}, // 6 ultra
];
const Map<String, int> presetLevels = {'low': 1, 'medium': 3, 'high': 4, 'ultra': 6};
const int autoMaxLevel = 5; // "auto" never goes above this; ultra is chosen by hand
const int maxFrameBytes = 240000; // a data channel message must stay under 256 KB

class ScreenSettings {
  String preset = 'medium';
  bool auto = false;
  int level = 3;
  void set(String p, bool a, int l) {
    preset = p;
    auto = a;
    level = l;
  }
}

final ScreenSettings screenSettings = ScreenSettings();

/// The screen being viewed. monitor: index into the monitor list (0 = all screens together).
/// rect: (left, top, width, height) of that screen on the Windows desktop.
class ViewState {
  int? monitor;
  (int, int, int, int)? rect;
}

final ViewState viewState = ViewState();

class Mon {
  Mon(this.left, this.top, this.width, this.height);
  final int left, top, width, height;
}

/// Every screen on this PC. Entry 0 is all screens together (same layout as mss).
List<Mon> listMonitors() {
  final out = <Mon>[];
  final cb = NativeCallable<Int32 Function(IntPtr, IntPtr, Pointer<Int32>, IntPtr)>.isolateLocal(
    (int hMonitor, int hdc, Pointer<Int32> r, int data) {
      out.add(Mon(r[0], r[1], r[2] - r[0], r[3] - r[1]));
      return 1;
    },
    exceptionalReturn: 0,
  );
  try {
    enumDisplayMonitors(0, nullptr, cb.nativeFunction, 0);
  } finally {
    cb.close();
  }
  final all = Mon(getSystemMetrics(76), getSystemMetrics(77), getSystemMetrics(78), getSystemMetrics(79));
  return [all, ...out];
}

/// The primary screen is the one at the desktop origin.
int defaultMonitorIndex(List<Mon> m) {
  for (var i = 1; i < m.length; i++) {
    if (m[i].left == 0 && m[i].top == 0) return i;
  }
  return m.length > 1 ? 1 : 0;
}

// ---------- worker isolate: capture + draw pointer + JPEG ----------

class _WorkerState {
  int? lastKey;
}

int _hash(Uint8List bytes, int seed) {
  final w = bytes.buffer.asUint32List(bytes.offsetInBytes, bytes.lengthInBytes ~/ 4);
  var h = 2166136261 ^ seed;
  for (var i = 0; i < w.length; i++) {
    h = ((h ^ w[i]) * 16777619) & 0xFFFFFFFF;
  }
  return h;
}

/// args: [id, left, top, width, height, maxWidth, quality, sharp, cursorFx, cursorFy, ctxKey]
Object? _captureAndEncode(List a, _WorkerState st) {
  final left = a[1] as int, top = a[2] as int, width = a[3] as int, height = a[4] as int;
  final maxWidth = a[5] as int;
  var quality = a[6] as int;
  final sharp = a[7] as bool;
  final cfx = a[8] as double?, cfy = a[9] as double?;
  final ctxKey = a[10] as int;

  final scale = maxWidth / width < 1.0 ? maxWidth / width : 1.0;
  final outW = (width * scale).floor().clamp(16, 100000), outH = (height * scale).floor().clamp(16, 100000);

  final screen = getDC(0);
  final mem = createCompatibleDC(screen);
  final bmp = createCompatibleBitmap(screen, outW, outH);
  final old = selectObject(mem, bmp);
  final bmi = calloc<Uint8>(44);
  final buf = calloc<Uint8>(outW * outH * 4);
  try {
    setStretchBltMode(mem, sharp ? 4 : 3); // HALFTONE for text, COLORONCOLOR for speed
    // SRCCOPY | CAPTUREBLT so layered windows are included
    if (stretchBlt(mem, 0, 0, outW, outH, screen, left, top, width, height, 0x00CC0020 | 0x40000000) == 0) {
      throw 'capture failed';
    }
    // the screen capture does not include the mouse pointer, so draw a red marker
    if (cfx != null && cfy != null) {
      final cx = (cfx * outW).toInt(), cy = (cfy * outH).toInt();
      final r = outW ~/ 120 < 4 ? 4 : outW ~/ 120;
      final pen = createPen(0, 2, 0x0000FF); // red (COLORREF is 0x00BBGGRR)
      final oldPen = selectObject(mem, pen);
      final oldBrush = selectObject(mem, getStockObject(5)); // NULL_BRUSH
      ellipse(mem, cx - r, cy - r, cx + r, cy + r);
      selectObject(mem, oldPen);
      selectObject(mem, oldBrush);
      deleteObject(pen);
    }
    selectObject(mem, old);
    final h = bmi.asTypedList(44).buffer.asByteData();
    h.setUint32(0, 40, Endian.little);
    h.setInt32(4, outW, Endian.little);
    h.setInt32(8, -outH, Endian.little); // top-down
    h.setUint16(12, 1, Endian.little);
    h.setUint16(14, 32, Endian.little);
    h.setUint32(16, 0, Endian.little); // BI_RGB
    if (getDIBits(screen, bmp, 0, outH, buf, bmi, 0) == 0) throw 'read failed';
    final pixels = Uint8List.fromList(buf.asTypedList(outW * outH * 4));

    // skip the frame when nothing changed (picture, pointer, screen choice or quality)
    final key = _hash(pixels, ctxKey);
    if (key == st.lastKey) return null;
    st.lastKey = key;

    for (var i = 3; i < pixels.length; i += 4) {
      pixels[i] = 255; // GDI leaves alpha at 0
    }
    final image = img.Image.fromBytes(
      width: outW, height: outH, bytes: pixels.buffer, numChannels: 4, order: img.ChannelOrder.bgra,
    );
    var jpg = img.encodeJpg(image, quality: quality);
    while (jpg.length > maxFrameBytes && quality > 15) {
      quality -= 10;
      jpg = img.encodeJpg(image, quality: quality);
    }
    return Uint8List.fromList(jpg);
  } finally {
    calloc.free(bmi);
    calloc.free(buf);
    deleteObject(bmp);
    deleteDC(mem);
    releaseDC(0, screen);
  }
}

void _workerMain(SendPort main) {
  final port = ReceivePort();
  main.send(port.sendPort);
  final st = _WorkerState();
  port.listen((msg) {
    final a = msg as List;
    try {
      main.send([a[0], _captureAndEncode(a, st)]);
    } catch (e) {
      main.send([a[0], 'error: $e']);
    }
  });
}

// ---------- the streaming loop ----------

Future<void> streamScreen(Chan channel, SessionCtx ctx) async {
  screenSettings.set('medium', false, 3); // every viewing starts on Medium
  viewState.monitor = null; // start on the primary screen
  final worker = await FrameWorker.start();
  var monitors = <Mon>[];
  int? current;
  var listedAt = 0.0;
  String? lastInfo;
  var windowStart = nowSec();
  var waited = 0.0; // time spent waiting for a congested connection
  var calmWindows = 0;
  var noUpgradeUntil = 0.0;
  final cursorPos = calloc<Int32>(2);
  dlog('Screen streaming started');

  try {
    while (ctx.alive && channel.open) {
      final started = nowSec();

      // Which screen? Re-read the list now and then (screens can be plugged in or out)
      if (current == null || viewState.monitor != current || started - listedAt > 10) {
        monitors = listMonitors();
        listedAt = started;
        var wanted = viewState.monitor;
        if (wanted == null || wanted < 0 || wanted >= monitors.length) wanted = defaultMonitorIndex(monitors);
        current = wanted;
        viewState.monitor = current;
        final m = monitors[current];
        viewState.rect = (m.left, m.top, m.width, m.height);
      }

      // Auto quality: step down fast when the connection can't keep up, back up slowly
      if (started - windowStart >= 2.0) {
        if (screenSettings.auto) {
          final level = screenSettings.level;
          final busy = waited / (started - windowStart);
          if (busy > 0.30 && level > 0) {
            screenSettings.level = level - 1;
            noUpgradeUntil = started + 30;
            calmWindows = 0;
          } else if (busy < 0.05) {
            calmWindows++;
            if (calmWindows >= 3 && level < autoMaxLevel && started >= noUpgradeUntil) {
              screenSettings.level = level + 1;
              calmWindows = 0;
            }
          } else {
            calmWindows = 0;
          }
        }
        windowStart = started;
        waited = 0.0;
      }

      final level = screenSettings.level;
      final s = qualityLevels[level];

      // Tell the phone which screens exist and what quality is sent (only when it changes)
      final info = jsonEncode({
        'type': 'screen_info',
        'monitors': [
          for (var i = 0; i < monitors.length; i++) {'index': i, 'width': monitors[i].width, 'height': monitors[i].height}
        ],
        'monitor': current,
        'preset': screenSettings.preset,
        'width': s['max_width'],
      });
      if (info != lastInfo) {
        lastInfo = info;
        try {
          channel.sendText(info);
        } catch (e) {
          dlog('Screen send failed: $e');
          break;
        }
      }

      // Previous frame still on its way out: wait instead of piling up
      if (await channel.buffered() > 65536) {
        await Future.delayed(const Duration(milliseconds: 20));
        waited += 0.02;
        continue;
      }

      final (left, top, width, height) = viewState.rect!;
      getCursorPos(cursorPos);
      final px = cursorPos[0], py = cursorPos[1];
      final inside = px >= left && px < left + width && py >= top && py < top + height;
      final fx = inside ? (px - left) / width : null;
      final fy = inside ? (py - top) / height : null;

      Object? result;
      try {
        result = await worker.grab([
          left, top, width, height, s['max_width'], s['quality'], s['sharp'], fx, fy, current! * 31 + level,
        ]);
      } catch (e) {
        result = 'error: $e';
      }
      if (result is String) {
        dlog('Screen capture failed: $result');
        listedAt = 0.0; // re-read the screen list and try again
        await Future.delayed(const Duration(seconds: 1));
        continue;
      }
      if (result is Uint8List) {
        try {
          channel.sendBytes(result);
        } catch (e) {
          dlog('Screen send failed: $e');
          break;
        }
      }

      final elapsed = nowSec() - started;
      final wait = 1 / (s['fps'] as int) - elapsed;
      if (wait > 0) await Future.delayed(Duration(microseconds: (wait * 1e6).round()));
    }
  } finally {
    calloc.free(cursorPos);
    worker.stop();
    dlog('Screen streaming stopped');
  }
}

/// Talks to the encoding isolate.
class FrameWorker {
  FrameWorker._(this._isolate, this._send, this._rx, this._pending);
  final Isolate _isolate;
  final SendPort _send;
  final ReceivePort _rx;
  final Map<int, Completer<Object?>> _pending;
  int _id = 0;

  static Future<FrameWorker> start() async {
    final rx = ReceivePort();
    final ready = Completer<SendPort>();
    final pending = <int, Completer<Object?>>{};
    rx.listen((m) {
      if (m is SendPort) {
        ready.complete(m);
      } else if (m is List) {
        pending.remove(m[0])?.complete(m[1]);
      }
    });
    final iso = await Isolate.spawn(_workerMain, rx.sendPort);
    return FrameWorker._(iso, await ready.future, rx, pending);
  }

  Future<Object?> grab(List<Object?> args) {
    final c = Completer<Object?>();
    final id = _id++;
    _pending[id] = c;
    _send.send([id, ...args]);
    return c.future;
  }

  void stop() {
    for (final c in _pending.values) {
      if (!c.isCompleted) c.complete(null);
    }
    _isolate.kill(priority: Isolate.immediate);
    _rx.close();
  }
}
