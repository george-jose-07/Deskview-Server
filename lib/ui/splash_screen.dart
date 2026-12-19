import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';

/// Shown first while the saved login is checked: the icon, then a loading bar.
/// Afterwards the app goes to the sign-in screen, or straight to Home when someone is signed in.
class SplashScreen extends StatelessWidget {
  const SplashScreen(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final calm = Prefs.reduceMotion;
    Widget logo = Image.asset('assets/deskview.png', width: 120, height: 120);
    Widget title = Text('DeskView', style: displayStyle(56, color: p.text));
    Widget bar = SizedBox(
      width: 220,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(minHeight: 4, color: p.accent, backgroundColor: p.line),
      ),
    );
    if (!calm) {
      logo = logo
          .animate()
          .fadeIn(duration: 500.ms)
          .scale(begin: const Offset(0.6, 0.6), end: const Offset(1, 1), duration: 700.ms, curve: Curves.easeOutBack)
          .then(delay: 200.ms)
          .animate(onPlay: (c) => c.repeat(reverse: true))
          .scale(begin: const Offset(1, 1), end: const Offset(1.05, 1.05), duration: 1100.ms, curve: Curves.easeInOut);
      title = title.animate(delay: 350.ms).fadeIn(duration: 500.ms).slideY(begin: 0.3, end: 0, duration: 500.ms, curve: Curves.easeOutCubic);
      bar = bar.animate(delay: 800.ms).fadeIn(duration: 400.ms);
    }
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        logo,
        const SizedBox(height: 10),
        title,
        const SizedBox(height: 28),
        bar,
        const SizedBox(height: 14),
        Text(app.loginMsg.isEmpty ? 'Loading...' : app.loginMsg, style: TextStyle(fontSize: 12, color: p.muted)),
      ]),
    );
  }
}
