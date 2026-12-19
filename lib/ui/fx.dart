import 'package:flutter/widgets.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../core/app_core.dart';

extension DeskViewFx on Widget {
  /// Fades in and slides up a little. Stays still when "Reduce motion" is on.
  Widget enter({int delay = 0, double dy = 0.06}) => Prefs.reduceMotion
      ? this
      : animate(delay: delay.ms)
          .fadeIn(duration: 380.ms, curve: Curves.easeOut)
          .slideY(begin: dy, end: 0, duration: 380.ms, curve: Curves.easeOutCubic);

  /// Fades in and slides in from the left (side panel items).
  Widget enterFromLeft({int delay = 0}) => Prefs.reduceMotion
      ? this
      : animate(delay: delay.ms)
          .fadeIn(duration: 320.ms)
          .slideX(begin: -0.12, end: 0, duration: 320.ms, curve: Curves.easeOutCubic);
}
