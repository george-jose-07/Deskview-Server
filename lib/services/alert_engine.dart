// Decides when CPU, GPU or memory usage counts as an alert.
//
// An alert starts when a reading stays above its limit for [alertSustain] (so a one-second spike is
// ignored) and ends when it falls a little below the limit. Every start and end is written to
// alert.csv. A Windows notification is shown on top of that only when notifications are switched on,
// and at most once every [alertCooldown] per reading, so a flapping value cannot flood the screen.
//
// Nothing in this file needs Flutter, so it can be tested with plain `dart`.
import 'usage_store.dart';

const alertMetrics = ['cpu', 'gpu', 'ram'];
const alertNames = {'cpu': 'CPU', 'gpu': 'GPU', 'ram': 'Memory'};
const alertSustain = Duration(seconds: 10);
const alertCooldown = Duration(minutes: 10);
const alertRelease = 2.0; // a reading must drop this far below its limit before the alert is over

class AlertConfig {
  const AlertConfig({required this.limits, required this.enabled, required this.notify});
  final Map<String, int> limits;
  final Map<String, bool> enabled;
  final bool notify;

  double limit(String metric) => (limits[metric] ?? 90).toDouble();
  bool isOn(String metric) => enabled[metric] ?? true;
}

class _Track {
  DateTime? overSince, startedAt, lastNotified;
  bool active = false;
  double peak = 0;
  Future<void> starting = Future.value(); // the end of an alert waits for its start to be written first

  void reset() {
    overSince = null;
    startedAt = null;
    active = false;
    peak = 0;
  }
}

class AlertEngine {
  AlertEngine({required this.store, required this.config, required this.culprit, required this.notify, this.onChange});

  final AlertStore store;
  final AlertConfig Function() config;

  /// Name of the program using the most CPU or memory right now ('' when unknown).
  final Future<String> Function(String metric) culprit;

  /// Shows a notification. Returns true when it was shown.
  final Future<bool> Function(String title, String body) notify;

  /// Called whenever [active] or [recent] changed.
  final void Function()? onChange;

  final Map<String, _Track> _tracks = {for (final m in alertMetrics) m: _Track()};

  /// Readings that are over their limit right now (an alert is open).
  final Set<String> active = {};

  /// The latest events, newest first.
  List<AlertEvent> recent = const [];

  void loadRecent() {
    final all = store.read();
    recent = all.reversed.take(60).toList();
    onChange?.call();
  }

  /// Gives the engine the newest readings (0 to 100). Pass null for a reading that does not exist (no GPU).
  void feed(DateTime now, {double? cpu, double? gpu, double? ram}) {
    final cfg = config();
    _check('cpu', cpu, cfg, now);
    _check('gpu', gpu, cfg, now);
    _check('ram', ram, cfg, now);
  }

  void _check(String metric, double? value, AlertConfig cfg, DateTime now) {
    final t = _tracks[metric]!;
    if (value == null || !cfg.isOn(metric)) {
      if (t.active) _end(metric, t, now, cfg);
      t.reset();
      return;
    }
    final limit = cfg.limit(metric);
    if (value > limit) {
      t.overSince ??= now;
      if (value > t.peak) t.peak = value;
      if (!t.active && now.difference(t.overSince!) >= alertSustain) {
        t.active = true;
        t.startedAt = t.overSince;
        t.starting = _start(metric, t, value, limit, now);
      }
    } else if (t.active) {
      if (value <= limit - alertRelease) _end(metric, t, now, cfg);
    } else {
      t.overSince = null;
      t.peak = 0;
    }
  }

  Future<void> _start(String metric, _Track t, double value, double limit, DateTime now) async {
    active.add(metric);
    onChange?.call();
    String top = '';
    try {
      top = await culprit(metric).timeout(const Duration(seconds: 12), onTimeout: () => '');
    } catch (_) {}

    var notified = false;
    final cfg = config();
    final last = t.lastNotified;
    if (cfg.notify && (last == null || now.difference(last) >= alertCooldown)) {
      final name = alertNames[metric] ?? metric;
      final body = StringBuffer('Now at ${value.round()}%.');
      if (top.isNotEmpty) body.write(' Busiest program: $top.');
      try {
        notified = await notify('$name is above ${limit.round()}%', body.toString());
      } catch (_) {}
      if (notified) t.lastNotified = now;
    }
    _record(AlertEvent(
      time: t.startedAt ?? now, metric: metric, event: 'exceeded', value: value, limit: limit,
      top: top, notified: notified,
    ));
  }

  void _end(String metric, _Track t, DateTime now, AlertConfig cfg) {
    final started = t.startedAt ?? now;
    final peak = t.peak;
    final limit = cfg.limit(metric);
    final seconds = now.difference(started).inSeconds;
    final wait = t.starting;
    t.reset();
    active.remove(metric);
    onChange?.call();
    wait.whenComplete(() {
      _record(AlertEvent(time: now, metric: metric, event: 'recovered', value: peak, limit: limit, durationS: seconds));
    });
  }

  void _record(AlertEvent e) {
    store.append(e);
    recent = [e, ...recent].take(60).toList();
    onChange?.call();
  }
}

/// One alert from start to finish, built from the rows of alert.csv.
class AlertIncident {
  AlertIncident({required this.time, required this.metric, required this.limit, required this.peak, required this.top, required this.notified, this.durationS});
  final DateTime time;
  final String metric, top;
  final double limit;
  double peak;
  final bool notified;
  int? durationS; // null while the alert is still open

  bool get ongoing => durationS == null;
}

/// Pairs each "exceeded" row with the "recovered" row that follows it. [events] is oldest first.
/// The result is newest first.
List<AlertIncident> incidentsFrom(List<AlertEvent> events) {
  final open = <String, AlertIncident>{};
  final out = <AlertIncident>[];
  for (final e in events) {
    if (e.event == 'exceeded') {
      final i = AlertIncident(time: e.time, metric: e.metric, limit: e.limit, peak: e.value, top: e.top, notified: e.notified);
      open[e.metric] = i;
      out.add(i);
    } else if (e.event == 'recovered') {
      final i = open.remove(e.metric);
      if (i != null) {
        i.durationS = e.durationS;
        if (e.value > i.peak) i.peak = e.value;
      }
    }
  }
  return out.reversed.toList();
}
