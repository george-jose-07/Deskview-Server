import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'app_state.dart';
import 'core/app_core.dart';
import 'core/win_api.dart';
import 'firebase_options.dart'; // created by: flutterfire configure
import 'ui/app.dart';

ServerSocket? _singleInstanceLock;
const _singleInstancePort = 47615;

/// Set once the app is up. A second launch (for example the desktop shortcut while DeskView is
/// sitting in the tray) asks the running copy to open its window.
VoidCallback? _onSecondLaunch;
bool _secondLaunchWaiting = false;

/// Asks the copy that is already running to show itself. True when it answered.
Future<bool> _wakeRunningCopy() async {
  try {
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, _singleInstancePort, timeout: const Duration(seconds: 2));
    socket.write('show');
    await socket.flush();
    final reply = await utf8.decoder.bind(socket.cast<List<int>>()).join().timeout(const Duration(seconds: 2));
    socket.destroy();
    return reply == 'deskview';
  } catch (_) {
    return false;
  }
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // only one copy at a time
  try {
    _singleInstanceLock = await ServerSocket.bind(InternetAddress.loopbackIPv4, _singleInstancePort);
    _singleInstanceLock!.listen((client) {
      client.write('deskview');
      client.flush().whenComplete(client.destroy);
      if (_onSecondLaunch != null) {
        _onSecondLaunch!();
      } else {
        _secondLaunchWaiting = true; // still starting up: open the window as soon as it can
      }
    }, onError: (_) {});
  } on SocketException {
    // a copy started by Windows at sign-in (--hidden) should never pop anything up
    if (!args.contains('--hidden') && !await _wakeRunningCopy()) {
      final text = 'DeskView is already running.\n\nLook for its icon in the system tray (it may be under the ^ arrow).'.toNativeUtf16();
      final title = 'DeskView'.toNativeUtf16();
      messageBox(0, text, title, 0x40);
    }
    exit(0);
  }

  AppLog.init();
  Prefs.load();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  await windowManager.ensureInitialized();
  final startHidden = args.contains('--hidden'); // set by the "start with Windows" entry
  final display = PlatformDispatcher.instance.displays.first;
  final screenH = display.size.height / display.devicePixelRatio;
  final options = WindowOptions(
    size: Size(1120, (screenH - 90).clamp(640, 800).toDouble()),
    minimumSize: const Size(720, 600),
    center: true,
    title: 'DeskView',
  );
  await windowManager.waitUntilReadyToShow(options, () async {
    if (startHidden) {
      await windowManager.hide();
    } else {
      await windowManager.show();
      await windowManager.focus();
    }
  });
  await windowManager.setPreventClose(true); // closing the window keeps DeskView in the tray

  // "Start with Windows" also works from a `flutter run` build, so it is not limited to release builds
  final state = AppState(canAutostart: true);
  await state.init(startHidden: startHidden);
  _onSecondLaunch = state.showWindow;
  if (_secondLaunchWaiting) state.showWindow();
  runApp(DeskViewApp(state));
}
