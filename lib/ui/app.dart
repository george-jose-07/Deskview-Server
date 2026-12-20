import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import 'bento.dart' show GlassBackdrop;
import 'login_screens.dart';
import 'shell.dart';
import 'splash_screen.dart';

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
    final system = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    final dark = Prefs.mode == 'dark' || (Prefs.mode == 'auto' && system == Brightness.dark);
    return palFor(Prefs.accent, dark);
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
            body: Stack(fit: StackFit.expand, children: [
              if (Prefs.glass) const GlassBackdrop(),
              AnimatedSwitcher(
              duration: motion(320),
              switchInCurve: Curves.easeOutCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(scale: Tween<double>(begin: 0.985, end: 1).animate(animation), child: child),
              ),
              child: KeyedSubtree(
                key: ValueKey(app.screen),
                child: switch (app.screen) {
                  Screen.splash => SplashScreen(app),
                  Screen.login => LoginScreen(app),
                  Screen.signup => SignupScreen(app),
                  Screen.main => AppShell(app),
                },
              ),
            ),
            ]),
          ),
        );
      },
    );
  }
}
