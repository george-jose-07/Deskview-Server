import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import 'bento.dart' show GlassBackdrop;
import 'extras.dart';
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

  Screen? _last;

  void _watchSplash() {
    final now = widget.app.screen;
    if (_last == Screen.splash && now == Screen.main && !Prefs.reduceMotion) logoFlying.value = true;
    _last = now;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.app,
      builder: (context, _) {
        final app = widget.app;
        final pal = _pal();
        WidgetsBinding.instance.addPostFrameCallback((_) => _watchSplash());
        windowManager.setBrightness(pal.dark ? Brightness.dark : Brightness.light);
        return MaterialApp(
          title: 'DeskView',
          debugShowCheckedModeBanner: false,
          navigatorKey: navigatorKey,
          scaffoldMessengerKey: messengerKey,
          theme: buildTheme(pal),
          home: Scaffold(
            body: OfflineGate(child: Stack(fit: StackFit.expand, children: [
              if (Prefs.glass) const GlassBackdrop(),
              AnimatedSwitcher(
              duration: motion(420),
              switchInCurve: Curves.easeOutCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(begin: Offset(child.key == const ValueKey(Screen.signup) ? 0.08 : child.key == const ValueKey(Screen.login) ? -0.08 : 0, 0), end: Offset.zero).animate(animation),
                  child: child,
                ),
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
              ValueListenableBuilder<bool>(
                valueListenable: logoFlying,
                builder: (context, flying, _) => !flying ? const SizedBox.shrink() : LayoutBuilder(
                  builder: (context, box) => TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1), duration: motion(700), curve: Curves.easeInOutCubic,
                    onEnd: () => logoFlying.value = false,
                    builder: (_, t, __) {
                      final from = Rect.fromLTWH((box.maxWidth - 112) / 2, (box.maxHeight - 301) / 2, 112, 112);
                      return Stack(children: [
                        Positioned.fromRect(rect: Rect.lerp(from, const Rect.fromLTWH(32, 34, 34, 34), t)!, child: Image.asset('assets/deskview.png')),
                      ]);
                    },
                  ),
                ),
              ),
            ])),
          ),
        );
      },
    );
  }
}
