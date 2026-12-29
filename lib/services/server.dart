// The WebRTC server: the laptop answers the phone's offer (signalled through Firestore
// calls/<deviceId>) and serves the stats, screen, control, files and info data channels.
import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart' show Firebase;
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;

import '../core/app_core.dart';
import '../ui/hw_panel.dart' show HwMonitor;
import 'chan.dart';
import 'clipboard_share.dart';
import 'device_details.dart';
import 'file_share.dart';
import 'firebase_service.dart';
import 'input_control.dart';
import 'net_tools.dart';
import 'screen_stream.dart';
import 'system_stats.dart';

/// Live copy of this laptop's and the call's Firestore documents (listeners replace polling).
class Live {
  bool accessGranted = false;
  String? ownerUid;
  bool viewOnly = false; // the phone may watch but not control
  bool viewOnlyLocked = false;
  final Completer<void> accessReady = Completer<void>();
  Map<String, dynamic>? callData;
  final StreamController<void> changes = StreamController<void>.broadcast();
  final List<StreamSubscription> subs = [];
}

class ServerRunner extends ChangeNotifier {
  bool running = false;
  String status = 'Stopped';
  Live live = Live();
  VoidCallback? onLiveChanged;

  /// Shows "Allow this phone?" and returns the answer. Set by the app.
  Future<bool> Function(String phone)? onApprove;
  final Map<String, Future<bool>> _asked = {}; // one question per connection attempt

  bool _stopping = false;
  Completer<void> _stopSignal = Completer<void>();
  Future<void>? _task;
  bool _warned = false;

  void _setStatus(String s) {
    status = s;
    notifyListeners();
  }

  void start() {
    if (running) return;
    running = true;
    _stopping = false;
    _stopSignal = Completer<void>();
    notifyListeners();
    _task = _main();
  }

  Future<void> stop() async {
    if (!running) return;
    _setStatus('Stopping...');
    _stopping = true;
    if (!_stopSignal.isCompleted) _stopSignal.complete();
    await _task;
  }

  // ---------- listeners ----------
  void _startListeners() {
    final l = live;
    l.subs.add(FirebaseService.deviceRef.snapshots().listen((snap) {
      final data = snap.data();
      if (!snap.exists || data == null) {
        l.accessGranted = false;
        l.ownerUid = null;
        l.viewOnly = false;
        l.viewOnlyLocked = false;
      } else {
        l.accessGranted = data['access_granted'] == true;
        l.ownerUid = data['owner_uid']?.toString();
        final vo = data['view_only'] == true;
        if (vo != l.viewOnly) {
          dlog(vo ? 'View only is ON: the phone can watch but not control' : 'View only is OFF: the phone can control this laptop');
        }
        l.viewOnly = vo;
        l.viewOnlyLocked = data['view_only_locked'] == true;
        // the phone asks "are you there?" by writing a new ping
        final ping = data['ping'];
        if (ping != null && ping != data['pong']) {
          FirebaseService.deviceRef
              .update({'pong': ping, 'online': true})
              .catchError((e) => dlog('Ping reply failed: $e'));
        }
      }
      if (!l.accessReady.isCompleted) l.accessReady.complete();
      onLiveChanged?.call();
      l.changes.add(null);
    }, onError: (e) => dlog('Device listener: $e')));
    l.subs.add(FirebaseService.callRef.snapshots().listen((snap) {
      l.callData = snap.exists ? snap.data() : null;
      l.changes.add(null);
    }, onError: (e) => dlog('Call listener: $e')));
  }

  Future<void> _stopListeners() async {
    for (final s in live.subs) {
      await s.cancel();
    }
    live.subs.clear();
  }

  // ---------- offers ----------
  /// True when the offer carries a valid login token from this laptop's owner account.
  Future<bool> _offerIsFromOwner(Map<String, dynamic> data) async {
    String uid;
    try {
      final key = Firebase.app().options.apiKey;
      final r = await http
          .post(Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=$key'),
          headers: {'Content-Type': 'application/json'}, body: jsonEncode({'idToken': (data['idToken'] ?? '').toString()}))
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
      uid = (jsonDecode(r.body)['users'][0]['localId']).toString(); // Google checks the token
    } catch (e) {
      dlog('Rejected an offer with an invalid login token: $e');
      return false;
    }
    if (uid != FirebaseService.auth.currentUser?.uid || uid != live.ownerUid) {
      dlog('Rejected an offer from an account that does not own this laptop');
      return false;
    }
    return true;
  }

  /// True when the offer is from the owner and, if asked for, allowed at this laptop.
  Future<bool> _admit(Map<String, dynamic> data) async {
    if (!await _offerIsFromOwner(data)) return false;
    final sid = data['sessionId'] as String;
    if (!Prefs.askToConnect) return true;
    if (!live.accessGranted) return true; // nothing is served while access is off
    return _asked[sid] ??= _askAtLaptop(data, sid);
  }

  Future<bool> _askAtLaptop(Map<String, dynamic> data, String sid) async {
    final name = cleanName(data['clientName']);
    await _tellPhone({'pendingFor': sid});
    var allowed = false;
    try {
      allowed = await Future.any([
        onApprove?.call(name.isEmpty ? 'Phone' : name) ?? Future.value(false),
        _stopSignal.future.then((_) => false),
      ]);
    } catch (e) {
      dlog('Could not ask about the connection: $e');
    }
    if (!allowed && !_stopping) {
      dlog('Connection was not allowed');
      await _tellPhone({'rejectedFor': sid});
    }
    return allowed;
  }

  Future<void> _tellPhone(Map<String, dynamic> fields) async {
    try {
      await FirebaseService.callRef.update(fields);
    } catch (e) {
      dlog('Could not update the phone: $e');
    }
  }

  bool _isNewOffer(Map<String, dynamic>? data, Set<String> handled, [String? current]) {
    final sid = data?['sessionId'];
    return data != null && data['offer'] != null && sid is String && sid != current && !handled.contains(sid);
  }

  Future<Map<String, dynamic>?> _waitForOffer(Set<String> handled) async {
    while (!_stopping) {
      final data = live.callData;
      if (_isNewOffer(data, handled)) {
        if (await _admit(data!)) return data;
        handled.add(data['sessionId'] as String); // don't check the same bad offer again
        continue;
      }
      await Future.any([live.changes.stream.first, _stopSignal.future]);
    }
    return null;
  }

  // ---------- channels ----------
  Future<void> _sendStats(Chan ch, SessionCtx ctx) async {
    dlog('Stats streaming started');
    final hw = HwMonitor.instance..attach();
    try {
      while (ctx.alive && ch.open) {
        try {
          final data = await SystemStats.instance.collect();
          final d = hw.data;
          if (d != null) {
            data['gpus'] = d['gpus'];
            data['cpu_mhz'] = d['mhz'];
            data['disk_ms'] = hw.diskMs;
            final extra = d['battery'];
            final basic = data['battery'];
            if (extra is Map && basic is Map) data['battery'] = {...extra, ...basic};
          }
          ch.sendText(jsonEncode(data));
        } catch (e) {
          dlog('Stats send failed: $e');
          break;
        }
        await Future.delayed(const Duration(milliseconds: 1500));
      }
    } finally {
      hw.detach();
    }
    dlog('Stats streaming stopped');
  }

  void _attachInfo(Chan ch) {
    void reply(Map<String, dynamic> data) {
      try {
        ch.sendText(jsonEncode(data));
      } catch (e) {
        dlog('Could not send an info reply: $e');
      }
    }

    Future<void> answer(Object? op, Object? req, Map msg) async {
      try {
        switch (op) {
          case 'device':
            dlog("Phone asked for this PC's details");
            reply({'op': op, 'id': req, 'data': await getDeviceDetails(fresh: msg['fresh'] == true)});
          case 'wifi':
            reply({'op': op, 'id': req, 'data': await readWifiConnection()});
          case 'wifi_quality':
            dlog('Phone asked for a connection quality check');
            reply({'op': op, 'id': req, 'data': await checkConnectionQuality()});
          case 'wifi_scan':
            dlog('Phone asked for the nearby Wi-Fi networks');
            reply({'op': op, 'id': req, 'data': await scanWifi()});
          case 'lan_scan':
            dlog('Phone asked for the devices on the network');
            reply({'op': op, 'id': req, 'data': await runExclusive('lan', scanLan)});
          case 'speed_latency':
            dlog('Phone started an internet speed test');
            reply({'op': op, 'id': req, 'data': await runExclusive('speed', speedLatency)});
          case 'speed_down':
            reply({'op': op, 'id': req, 'data': await runExclusive('speed', speedDownload)});
          case 'speed_up':
            reply({'op': op, 'id': req, 'data': await runExclusive('speed', speedUpload)});
          case 'network_history':
            reply({'op': op, 'id': req, 'data': networkMonitor.snapshot()});
          default:
            reply({'op': 'error', 'id': req, 'message': 'Unknown request'});
        }
      } on FriendlyError catch (e) {
        reply({'op': 'error', 'id': req, 'message': e.message});
      } catch (e) {
        dlog('Could not read the details: $e');
        reply({'op': 'error', 'id': req, 'message': 'The laptop could not read that information'});
      }
    }

    ch.onText = (text) {
      Map msg;
      try {
        msg = jsonDecode(text) as Map;
      } catch (_) {
        return;
      }
      if (msg['op'] == 'hello') {
        reply({'op': 'hello'}); // lets the phone know the channel is ready
      } else {
        unawaited(answer(msg['op'], msg['id'], msg));
      }
    };
  }

  void _onDataChannel(RTCDataChannel raw, SessionCtx ctx) {
    final ch = Chan(raw);
    dlog('Data channel opened: ${ch.label}');
    switch (ch.label) {
      case 'stats':
        unawaited(ch.waitOpen().then((_) => _sendStats(ch, ctx)));
      case 'screen':
        unawaited(ch.waitOpen().then((_) => streamScreen(ch, ctx)));
      case 'control':
        ch.onText = (m) => handleControl(m, viewOnly: live.viewOnly);
        ch.onClose = releaseAllInputs;
      case 'files':
        attachFileChannel(ch, ctx, viewOnly: () => live.viewOnly);
      case 'clipboard':
        unawaited(attachClipboardChannel(ch, ctx, viewOnly: () => live.viewOnly));
      case 'info':
        _attachInfo(ch);
    }
  }

  // ---------- one connection lifecycle ----------
  // The newest offer always wins, so pressing Reconnect on the phone switches over right away.
  Future<void> _serveOneSession(Set<String> handled) async {
    if (!live.accessGranted) {
      _setStatus('Access is off');
      if (!_warned) {
        dlog('Access is off for this device. Waiting for it to be granted...');
        _warned = true;
      }
      await Future.any([Future.delayed(const Duration(seconds: 2)), _stopSignal.future]);
      return;
    }
    _warned = false;

    _setStatus('Waiting for the phone');
    final pc = await createPeerConnection({
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'}
      ],
      'sdpSemantics': 'unified-plan',
    });
    final ctx = SessionCtx();
    final over = Completer<void>();
    void end() {
      if (!over.isCompleted) over.complete();
    }

    var everConnected = false;
    var phone = 'Phone';
    Timer? watchdog;
    StreamSubscription? watcher;
    final checking = <String>{};

    try {
      pc.onConnectionState = (s) {
        dlog('Connection state: ${s.name}');
        if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          everConnected = true;
          _setStatus('Phone connected: $phone');
          dlog('Phone connected: $phone');
        }
        if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed || s == RTCPeerConnectionState.RTCPeerConnectionStateClosed) end();
      };
      pc.onDataChannel = (ch) => _onDataChannel(ch, ctx);
      final gathered = Completer<void>();
      pc.onIceGatheringState = (s) {
        if (s == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
      };

      dlog('Waiting for an offer from the phone...');
      final offerData = await _waitForOffer(handled);
      if (offerData == null) return;
      final sessionId = offerData['sessionId'] as String;
      handled.add(sessionId);
      final offer = Map<String, dynamic>.from(offerData['offer'] as Map);
      phone = cleanName(offerData['clientName']).isEmpty ? 'Phone' : cleanName(offerData['clientName']);
      dlog('Connection request from: $phone');

      await pc.setRemoteDescription(RTCSessionDescription(offer['sdp'] as String, offer['type'] as String));
      final answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);
      // the phone expects every network address inside the answer (no trickle ICE)
      await gathered.future.timeout(const Duration(seconds: 8), onTimeout: () {});
      final local = await pc.getLocalDescription();
      await FirebaseService.callRef.update({
        'answer': {'sdp': local!.sdp, 'type': local.type},
        'answerFor': sessionId, // lets the phone ignore answers meant for older attempts
      });
      dlog('Answer sent. Waiting for the connection...');

      // Turning access off in Firestore ends a live connection within ~1 second.
      watchdog = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!live.accessGranted && !over.isCompleted) {
          dlog('Access revoked - closing connection');
          end();
        }
      });
      // If a newer offer from the owner appears, end this session so the new one starts at once.
      watcher = live.changes.stream.listen((_) async {
        final data = live.callData;
        if (!_isNewOffer(data, handled, sessionId)) return;
        final sid = data!['sessionId'] as String;
        if (!checking.add(sid)) return;
        if (await _admit(data)) {
          dlog('A newer connection request arrived - switching to it');
          end();
        } else {
          handled.add(sid); // an invalid offer must never kick a live session
        }
        checking.remove(sid);
      });

      final answeredAt = nowSec();
      while (!over.isCompleted && !_stopping) {
        if (!everConnected && nowSec() - answeredAt > 40) {
          dlog('Phone never connected - resetting');
          break;
        }
        await Future.any([over.future, _stopSignal.future, Future.delayed(const Duration(milliseconds: 500))]);
      }
    } finally {
      ctx.alive = false;
      watchdog?.cancel();
      await watcher?.cancel();
      try {
        await pc.close();
        await pc.dispose();
      } catch (_) {}
      releaseAllInputs(); // never leave a mouse button stuck down
      dlog('Session ended');
    }
  }

  Future<void> _main() async {
    live = Live();
    _setStatus('Starting...');
    final handled = <String>{};
    try {
      await FirebaseService.clearOldSession();
      _startListeners();
      await live.accessReady.future.timeout(const Duration(seconds: 15), onTimeout: () {});
      await FirebaseService.setOnline(true);
      networkMonitor.start(); // records outages and data use while the server runs
      dlog('Server started');
      while (!_stopping) {
        try {
          await _serveOneSession(handled);
        } catch (e) {
          dlog('Session error: $e');
          await Future.any([Future.delayed(const Duration(seconds: 3)), _stopSignal.future]);
        }
      }
    } catch (e) {
      dlog('Server crashed: $e');
    } finally {
      networkMonitor.stop();
      await _stopListeners();
      await FirebaseService.setOnline(false);
      running = false;
      _setStatus('Stopped');
      dlog('Server stopped');
    }
  }
}
