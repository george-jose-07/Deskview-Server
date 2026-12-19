// Remote mouse and keyboard through SendInput (the Python app used pyautogui).
import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../core/app_core.dart';
import '../core/win_api.dart';
import 'screen_stream.dart';

const _allowedKeys = {
  'enter', 'backspace', 'tab', 'esc', 'space', 'delete',
  'up', 'down', 'left', 'right', 'home', 'end', 'pageup', 'pagedown',
};
const _modifierKeys = {'ctrl', 'alt', 'shift', 'win'};

final Set<String> _shortcutKeys = {
  ..._allowedKeys,
  ...'abcdefghijklmnopqrstuvwxyz0123456789'.split(''),
  for (var n = 1; n <= 12; n++) 'f$n',
};

const Map<String, int> _vk = {
  'enter': 0x0D, 'backspace': 0x08, 'tab': 0x09, 'esc': 0x1B, 'space': 0x20, 'delete': 0x2E,
  'up': 0x26, 'down': 0x28, 'left': 0x25, 'right': 0x27, 'home': 0x24, 'end': 0x23,
  'pageup': 0x21, 'pagedown': 0x22, 'ctrl': 0x11, 'alt': 0x12, 'shift': 0x10, 'win': 0x5B,
};
const _extended = {'up', 'down', 'left', 'right', 'home', 'end', 'pageup', 'pagedown', 'delete', 'win'};

final Set<String> heldButtons = {}; // mouse buttons currently held down by the phone

void _mouse({int dx = 0, int dy = 0, int data = 0, required int flags}) {
  final b = calloc<Uint8>(40);
  try {
    final bd = b.asTypedList(40).buffer.asByteData();
    bd.setUint32(0, 0, Endian.little); // INPUT_MOUSE
    bd.setInt32(8, dx, Endian.little);
    bd.setInt32(12, dy, Endian.little);
    bd.setUint32(16, data & 0xFFFFFFFF, Endian.little);
    bd.setUint32(20, flags, Endian.little);
    sendInput(1, b, 40);
  } finally {
    calloc.free(b);
  }
}

void _key({required int vk, int scan = 0, required int flags}) {
  final b = calloc<Uint8>(40);
  try {
    final bd = b.asTypedList(40).buffer.asByteData();
    bd.setUint32(0, 1, Endian.little); // INPUT_KEYBOARD
    bd.setUint16(8, vk, Endian.little);
    bd.setUint16(10, scan, Endian.little);
    bd.setUint32(12, flags, Endian.little);
    sendInput(1, b, 40);
  } finally {
    calloc.free(b);
  }
}

int _vkFor(String name) {
  if (_vk.containsKey(name)) return _vk[name]!;
  if (name.length == 1) return name.toUpperCase().codeUnitAt(0); // A-Z and 0-9 map to their own code
  final f = RegExp(r'^f(\d{1,2})$').firstMatch(name);
  if (f != null) return 0x6F + int.parse(f.group(1)!); // F1 = 0x70
  return 0;
}

void _keyDown(String name) => _key(vk: _vkFor(name), flags: _extended.contains(name) ? 0x1 : 0);
void _keyUp(String name) => _key(vk: _vkFor(name), flags: 0x2 | (_extended.contains(name) ? 0x1 : 0));

void _moveTo(int x, int y) {
  final vx = getSystemMetrics(76), vy = getSystemMetrics(77);
  final vw = getSystemMetrics(78), vh = getSystemMetrics(79);
  final nx = ((x - vx) * 65535 / (vw - 1)).round().clamp(0, 65535);
  final ny = ((y - vy) * 65535 / (vh - 1)).round().clamp(0, 65535);
  _mouse(dx: nx, dy: ny, flags: 0x0001 | 0x8000 | 0x4000); // MOVE | ABSOLUTE | VIRTUALDESK
}

int _down(String b) => b == 'right' ? 0x0008 : 0x0002;
int _up(String b) => b == 'right' ? 0x0010 : 0x0004;

/// Lets go of any mouse button the phone is holding, so a dropped connection can never
/// leave a button stuck down.
void releaseAllInputs() {
  for (final b in heldButtons.toList()) {
    try {
      _mouse(flags: _up(b));
    } catch (_) {}
  }
  heldButtons.clear();
}

(int, int) _toPixels(Map msg) {
  final r = viewState.rect ?? (0, 0, getSystemMetrics(0), getSystemMetrics(1));
  final fx = (double.parse(msg['x'].toString())).clamp(0.0, 1.0);
  final fy = (double.parse(msg['y'].toString())).clamp(0.0, 1.0);
  return (r.$1 + (fx * (r.$3 - 1)).toInt(), r.$2 + (fy * (r.$4 - 1)).toInt());
}

String _button(Map msg) => msg['button'] == 'right' ? 'right' : 'left';

/// Runs one command from the phone. Anything unexpected is ignored.
void handleControl(String raw, {required bool viewOnly}) {
  try {
    final msg = jsonDecode(raw) as Map;
    final kind = msg['type'];

    // In view-only mode nothing from the phone may move the mouse or type.
    // Switching screens and changing the picture quality still work.
    if (viewOnly && kind != 'quality' && kind != 'monitor') {
      releaseAllInputs();
      return;
    }

    switch (kind) {
      case 'move':
        final (x, y) = _toPixels(msg);
        _moveTo(x, y); // while a button is held, the button stays down, so this drags
      case 'click':
        final (x, y) = _toPixels(msg);
        final b = _button(msg);
        _moveTo(x, y);
        _mouse(flags: _down(b));
        _mouse(flags: _up(b));
      case 'mousedown':
        final (x, y) = _toPixels(msg);
        final b = _button(msg);
        _moveTo(x, y);
        _mouse(flags: _down(b));
        heldButtons.add(b);
      case 'mouseup':
        final b = _button(msg);
        _mouse(flags: _up(b));
        heldButtons.remove(b);
      case 'scroll':
        final amount = double.parse(msg['dy'].toString()).clamp(-1200.0, 1200.0).toInt();
        _mouse(data: amount, flags: 0x0800);
      case 'type':
        final text = (msg['text'] ?? '').toString();
        for (final unit in (text.length > 200 ? text.substring(0, 200) : text).codeUnits) {
          _key(vk: 0, scan: unit, flags: 0x4); // KEYEVENTF_UNICODE
          _key(vk: 0, scan: unit, flags: 0x4 | 0x2);
        }
      case 'key':
        final key = (msg['key'] ?? '').toString();
        if (_allowedKeys.contains(key)) {
          _keyDown(key);
          _keyUp(key);
        }
      case 'hotkey':
        final keys = [for (final k in asList(msg['keys'])) k.toString().toLowerCase()].take(4).toList();
        if (keys.isNotEmpty && keys.every((k) => _modifierKeys.contains(k) || _shortcutKeys.contains(k))) {
          for (final k in keys) {
            _keyDown(k);
          }
          for (final k in keys.reversed) {
            _keyUp(k);
          }
        }
      case 'quality':
        final preset = (msg['preset'] ?? '').toString();
        if (preset == 'auto') {
          screenSettings.set('auto', true, 3);
          dlog('Screen quality set to: auto');
        } else if (presetLevels.containsKey(preset)) {
          screenSettings.set(preset, false, presetLevels[preset]!);
          dlog('Screen quality set to: $preset');
        }
      case 'monitor':
        final i = int.tryParse((msg['index'] ?? '').toString());
        if (i != null) viewState.monitor = i; // the stream loop picks a valid screen
    }
  } catch (e) {
    dlog('Ignored a bad control message: $e');
  }
}
