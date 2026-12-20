import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import 'motion.dart';

/// Shown first while the saved login is checked: the icon, a heartbeat line and a short status.
/// Afterwards the app goes to the sign-in screen, or straight to Home when someone is signed in.
class SplashScreen extends StatelessWidget {
  const SplashScreen(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: Prefs.reduceMotion ? 1 : 0, end: 1),
          duration: motion(800), curve: Curves.easeOutBack,
          builder: (_, t, child) => Opacity(opacity: t.clamp(0, 1).toDouble(), child: Transform.scale(scale: 0.6 + 0.4 * t, child: child)),
          child: Image.asset('assets/deskview.png', width: 112, height: 112),
        ),
        const SizedBox(height: 8),
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: Prefs.reduceMotion ? 1 : 0, end: 1),
          duration: motion(700), curve: Curves.easeOutCubic,
          builder: (_, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child)),
          child: Text('DeskView', style: displayStyle(60, color: p.text)),
        ),
        const SizedBox(height: 18),
        SizedBox(width: 260, height: 56, child: PulseTrace(load: 35, color: p.accent)),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: motion(200),
          child: Text(
            app.loginMsg.isEmpty ? 'Loading...' : app.loginMsg,
            key: ValueKey(app.loginMsg), style: TextStyle(fontSize: 12.5, color: p.muted),
          ),
        ),
      ]),
    );
  }
}
