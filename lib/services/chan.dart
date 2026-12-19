import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_webrtc/flutter_webrtc.dart';

/// One live connection to a phone. Channels check [alive] so they stop with the session.
class SessionCtx {
  bool alive = true;
}

/// A small wrapper around a WebRTC data channel (text, binary, state, back-pressure).
class Chan {
  Chan(this.raw) {
    open = raw.state == RTCDataChannelState.RTCDataChannelOpen;
    raw.onDataChannelState = (s) {
      final wasOpen = open;
      open = s == RTCDataChannelState.RTCDataChannelOpen;
      if (open && !_opened.isCompleted) _opened.complete();
      if (wasOpen && !open) onClose?.call();
    };
    raw.onMessage = (m) {
      if (m.isBinary) {
        onBinary?.call(m.binary);
      } else {
        onText?.call(m.text);
      }
    };
    if (open) _opened.complete();
  }

  final RTCDataChannel raw;
  bool open = false;
  final Completer<void> _opened = Completer<void>();
  void Function(String text)? onText;
  void Function(Uint8List bytes)? onBinary;
  void Function()? onClose;

  String get label => raw.label ?? '';

  Future<bool> waitOpen([Duration timeout = const Duration(seconds: 10)]) async {
    try {
      await _opened.future.timeout(timeout);
      return true;
    } catch (_) {
      return open;
    }
  }

  void sendText(String s) => raw.send(RTCDataChannelMessage(s));
  void sendBytes(Uint8List b) => raw.send(RTCDataChannelMessage.fromBinary(b));

  /// Bytes still waiting to be sent. Looked up dynamically because the name changed between
  /// flutter_webrtc versions; 0 when it can't be read.
  Future<int> buffered() async {
    try {
      final v = await (raw as dynamic).getBufferedAmount();
      if (v is int) return v;
    } catch (_) {}
    try {
      final v = (raw as dynamic).bufferedAmount;
      if (v is int) return v;
    } catch (_) {}
    return 0;
  }
}
