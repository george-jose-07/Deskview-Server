import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import 'login_screens.dart';
import 'main_screen.dart';
import 'settings_screen.dart';

class DeskViewApp extends StatefulWidget {
  const DeskViewApp(this.app, {super.key});
  final AppState app;
  @override
  State<DeskViewApp> createState() => _DeskViewAppState();
}

class _DeskViewAppState extends State<DeskViewApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => setState(() {}); // "Auto" follows Windows

  Pal _pal() {
    final choice = Prefs.theme == 'auto'
        ? (WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark ? 'midnight' : 'light')
        : Prefs.theme;
    return palFor(choice);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.app,
      builder: (context, _) {
        final app = widget.app;
        final pal = _pal();
        windowManager.setBrightness(pal.dark ? Brightness.dark : Brightness.light);
        return MaterialApp(
          title: 'DeskView',
          debugShowCheckedModeBanner: false,
          navigatorKey: navigatorKey,
          scaffoldMessengerKey: messengerKey,
          theme: buildTheme(pal),
          home: Scaffold(
            body: AnimatedSwitcher(
              duration: motion(200),
              child: KeyedSubtree(
                key: ValueKey(app.screen),
                child: switch (app.screen) {
                  Screen.login => LoginScreen(app),
                  Screen.signup => SignupScreen(app),
                  Screen.main => MainScreen(app),
                  Screen.settings => SettingsScreen(app),
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
