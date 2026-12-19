import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'app_state.dart';
import 'core/app_core.dart';
import 'core/win_api.dart';
import 'firebase_options.dart'; // created by: flutterfire configure
import 'ui/app.dart';

ServerSocket? _singleInstanceLock;

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // only one copy at a time
  try {
    _singleInstanceLock = await ServerSocket.bind(InternetAddress.loopbackIPv4, 47615);
  } on SocketException {
    final text = 'DeskView is already running.\n\nLook for its icon in the system tray (it may be under the ^ arrow).'.toNativeUtf16();
    final title = 'DeskView'.toNativeUtf16();
    messageBox(0, text, title, 0x40);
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

  final state = AppState(canAutostart: kReleaseMode);
  await state.init(startHidden: startHidden);
  runApp(DeskViewApp(state));
}
