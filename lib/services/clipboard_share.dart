// Text clipboard sync with the phone over the "clipboard" data channel.
// Nothing is read or written unless "Sync clipboard" is on. Contents are never logged.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../core/app_core.dart';
import 'chan.dart';

const _maxChars = 32000; // keeps one message well under the data channel limit

Future<String?> _read() async {
  try {
    return (await Clipboard.getData(Clipboard.kTextPlain))?.text;
  } catch (_) {
    return null; // another program is holding the clipboard
  }
}

Future<void> attachClipboardChannel(Chan ch, SessionCtx ctx, {required bool Function() viewOnly}) async {
  String? last;
  var wasOn = false;

  ch.onText = (raw) async {
    // view only: the phone may receive text but not change this laptop
    if (!Prefs.clipboardSync || viewOnly()) return;
    try {
      final text = (jsonDecode(raw) as Map)['text'];
      if (text is! String || text.isEmpty || text.length > _maxChars) return;
      last = text; // so it isn't sent straight back
      await Clipboard.setData(ClipboardData(text: text));
    } catch (e) {
      dlog('Could not set the clipboard: $e');
    }
  };

  await ch.waitOpen();
  while (ctx.alive && ch.open) {
    if (Prefs.clipboardSync) {
      final text = await _read();
      // the first reading is only a starting point: what was copied earlier stays here
      if (wasOn && text != null && text != last && text.isNotEmpty && text.length <= _maxChars && ch.open) {
        try {
          ch.sendText(jsonEncode({'text': text}));
        } catch (e) {
          dlog('Could not send the clipboard: $e');
        }
      }
      if (text != null) last = text;
      wasOn = true;
    } else {
      wasOn = false;
    }
    await Future.delayed(const Duration(seconds: 1));
  }
}
