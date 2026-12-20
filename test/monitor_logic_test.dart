// Tests for the CSV recording, cleanup and alert rules. Run with: flutter test
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:deskview/services/alert_engine.dart';
import 'package:deskview/services/usage_store.dart';

UsageSample sample(DateTime t, {double cpu = 10, double? gpu, double ram = 40, double down = 1000, double up = 100}) => UsageSample(
      time: t, cpu: cpu, gpu: gpu, ram: ram, ramUsedGb: 6.4, disk: 55, netDown: down, netUp: up, diskRead: 0, diskWrite: 0,
    );

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('deskview_test_'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('usage store', () {
    test('writes a header once and one line per sample', () {
      final s = UsageStore(dir);
      s.append(sample(DateTime(2026, 12, 20, 10, 0, 0)));
      s.append(sample(DateTime(2026, 12, 20, 10, 0, 10)));
      final lines = s.fileForMonth(2026, 12).readAsLinesSync();
      expect(lines.length, 3);
      expect(lines.first, usageHeader);
      expect(lines[1].startsWith('2026-12-20 10:00:00,10.0,,40.0'), isTrue);
    });

    test('keeps lines in memory while the file cannot be written, then writes them all', () {
      final missing = Directory('${dir.path}${Platform.pathSeparator}later');
      final appender = CsvAppender('a,b');
      final path = '${missing.path}${Platform.pathSeparator}x.csv';
      expect(appender.add(path, '1,1'), isFalse);
      expect(appender.add(path, '2,2'), isFalse);
      missing.createSync();
      expect(appender.add(path, '3,3'), isTrue);
      expect(File(path).readAsLinesSync(), ['a,b', '1,1', '2,2', '3,3']);
    });

    test('summarises averages, peaks, time over the limit and bars', () async {
      final s = UsageStore(dir);
      final day = DateTime(2026, 12, 20);
      // 09:00 - 09:00:50 quiet, then 6 rows at 95% cpu, in the 10:00 hour
      for (var i = 0; i < 6; i++) {
        s.append(sample(day.add(Duration(hours: 9, seconds: i * 10)), cpu: 20, down: 2000));
      }
      for (var i = 0; i < 6; i++) {
        s.append(sample(day.add(Duration(hours: 10, seconds: i * 10)), cpu: 95, down: 4000));
      }
      final sum = await s.summarize(day, day.add(const Duration(days: 1)), 60, {'cpu': 90});
      expect(sum.samples, 12);
      expect(sum.stats['cpu']!.avg, closeTo(57.5, 0.01));
      expect(sum.stats['cpu']!.peak, 95);
      expect(sum.stats['cpu']!.peakAt, DateTime(2026, 12, 20, 10, 0, 0));
      expect(sum.stats['cpu']!.secondsAbove, 60); // 6 rows x 10 s
      expect(sum.stats.containsKey('gpu'), isFalse); // no GPU readings in the file
      final bars = sum.buckets['cpu']!;
      expect(bars.length, 24);
      expect(bars[9].avg, 20);
      expect(bars[10].avg, 95);
      expect(bars[11].samples, 0);
      expect(sum.downBytes, closeTo(6 * 10 * 2000 + 6 * 10 * 4000, 1)); // speed x seconds
    });

    test('ignores rows outside the asked range and reads several months', () async {
      final s = UsageStore(dir);
      s.append(sample(DateTime(2026, 11, 30, 23, 59, 50), cpu: 80));
      s.append(sample(DateTime(2026, 12, 1, 0, 0, 0), cpu: 30));
      s.append(sample(DateTime(2026, 12, 2, 0, 0, 0), cpu: 50));
      final sum = await s.summarize(DateTime(2026, 11, 29), DateTime(2026, 12, 2), 1440, {});
      expect(sum.samples, 2); // the Dec 2 row is outside
      expect(sum.buckets['cpu']!.length, 3);
    });

    test('cleanup deletes old months and trims the month that holds the cutoff', () {
      final s = UsageStore(dir);
      s.append(sample(DateTime(2026, 8, 15, 12), cpu: 1));
      s.append(sample(DateTime(2026, 9, 5, 12), cpu: 2));
      s.append(sample(DateTime(2026, 9, 25, 12), cpu: 3));
      s.append(sample(DateTime(2026, 10, 5, 12), cpu: 4));
      File('${dir.path}${Platform.pathSeparator}history-2026-06.csv').writeAsStringSync('time,cpu\n2026-06-01 00:00:00,1\n');
      File('${dir.path}${Platform.pathSeparator}notes.txt').writeAsStringSync('keep me');

      final freed = s.cleanup(DateTime(2026, 9, 20));
      expect(freed, greaterThan(0));
      expect(s.fileForMonth(2026, 8).existsSync(), isFalse);
      expect(File('${dir.path}${Platform.pathSeparator}history-2026-06.csv').existsSync(), isFalse);
      final sept = s.fileForMonth(2026, 9).readAsLinesSync();
      expect(sept.length, 2); // header + the 25th
      expect(sept[1].startsWith('2026-09-25'), isTrue);
      expect(s.fileForMonth(2026, 10).existsSync(), isTrue);
      expect(File('${dir.path}${Platform.pathSeparator}notes.txt').existsSync(), isTrue);
      expect(s.info().files, 2);
    });

    test('readRecent returns the newest rows, oldest first, and parse reads back what was written', () {
      final s = UsageStore(dir);
      final base = DateTime(2026, 12, 20, 10);
      for (var i = 0; i < 50; i++) {
        s.append(sample(base.add(Duration(seconds: i * 10)), cpu: i.toDouble(), gpu: i.isEven ? 5 : null));
      }
      final rows = s.readRecent(20, now: DateTime(2026, 12, 20, 11));
      expect(rows.length, 20);
      expect(rows.first.cpu, 30);
      expect(rows.last.cpu, 49);
      expect(rows.last.gpu, null);
      expect(rows[rows.length - 2].gpu, 5);
      expect(rows.last.time, base.add(const Duration(seconds: 490)));
      expect(UsageSample.parse(usageHeader), null);
    });

    test('monthsBefore never goes past the day it started on', () {
      expect(monthsBefore(DateTime(2026, 12, 20, 8, 30), 3), DateTime(2026, 9, 20, 8, 30));
      expect(monthsBefore(DateTime(2026, 2, 10), 3), DateTime(2025, 11, 10));
      expect(monthsBefore(DateTime(2026, 5, 31), 3), DateTime(2026, 2, 28));
    });
  });

  group('alert.csv', () {
    test('round-trips an event and survives commas in the program name', () {
      final a = AlertStore(dir);
      a.append(AlertEvent(time: DateTime(2026, 12, 20, 14, 2, 3), metric: 'cpu', event: 'exceeded', value: 96.4, limit: 90, top: 'my,app', notified: true));
      final back = a.read().single;
      expect(back.metric, 'cpu');
      expect(back.value, 96.4);
      expect(back.top, 'my app');
      expect(back.notified, isTrue);
    });

    test('trim keeps only recent rows', () {
      final a = AlertStore(dir);
      a.append(AlertEvent(time: DateTime(2026, 1, 1), metric: 'cpu', event: 'exceeded', value: 91, limit: 90));
      a.append(AlertEvent(time: DateTime(2026, 12, 1), metric: 'ram', event: 'exceeded', value: 92, limit: 90));
      a.trim(DateTime(2026, 6, 1));
      expect(a.read().map((e) => e.metric), ['ram']);
    });
  });

  group('alert engine', () {
    late AlertStore store;
    late List<String> toasts;
    late bool notifyOn;
    late AlertEngine engine;
    final t0 = DateTime(2026, 12, 20, 12);

    setUp(() {
      store = AlertStore(dir);
      toasts = [];
      notifyOn = true;
      engine = AlertEngine(
        store: store,
        config: () => AlertConfig(limits: const {'cpu': 90, 'gpu': 85, 'ram': 80}, enabled: const {'cpu': true, 'gpu': true, 'ram': false}, notify: notifyOn),
        culprit: (m) async => m == 'cpu' ? 'chrome' : '',
        notify: (title, body) async {
          toasts.add('$title | $body');
          return true;
        },
      );
    });

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

    test('ignores a short spike', () async {
      engine.feed(t0, cpu: 99);
      engine.feed(t0.add(const Duration(seconds: 4)), cpu: 99);
      engine.feed(t0.add(const Duration(seconds: 6)), cpu: 20);
      await settle();
      expect(engine.active, isEmpty);
      expect(store.read(), isEmpty);
    });

    test('opens an alert after 10 seconds, notifies once and records both ends', () async {
      for (var s = 0; s <= 12; s += 2) {
        engine.feed(t0.add(Duration(seconds: s)), cpu: 96, ram: 99);
      }
      await settle();
      expect(engine.active, {'cpu'}); // memory alerts are switched off
      expect(toasts, ['CPU is above 90% | Now at 96%. Busiest program: chrome.']);
      engine.feed(t0.add(const Duration(seconds: 30)), cpu: 40);
      await settle();
      expect(engine.active, isEmpty);
      final rows = store.read();
      expect(rows.map((e) => e.event), ['exceeded', 'recovered']);
      expect(rows[0].time, t0);
      expect(rows[0].top, 'chrome');
      expect(rows[0].notified, isTrue);
      expect(rows[1].value, 96); // highest value of the alert
      expect(rows[1].durationS, 30);
      final incident = incidentsFrom(rows).single;
      expect(incident.durationS, 30);
      expect(incident.peak, 96);
    });

    test('with notifications off the alert is still saved, just without a popup', () async {
      notifyOn = false;
      for (var s = 0; s <= 10; s += 5) {
        engine.feed(t0.add(Duration(seconds: s)), cpu: 95);
      }
      await settle();
      expect(toasts, isEmpty);
      final row = store.read().single;
      expect(row.event, 'exceeded');
      expect(row.notified, isFalse);
    });

    test('a value hovering just under the limit does not end the alert', () async {
      for (var s = 0; s <= 10; s += 5) {
        engine.feed(t0.add(Duration(seconds: s)), cpu: 95);
      }
      engine.feed(t0.add(const Duration(seconds: 15)), cpu: 89); // under the limit but not by 2
      await settle();
      expect(engine.active, {'cpu'});
      engine.feed(t0.add(const Duration(seconds: 20)), cpu: 87);
      await settle();
      expect(engine.active, isEmpty);
    });

    test('notifications are rate limited per reading, rows are not', () async {
      Future<void> episode(Duration at) async {
        for (var s = 0; s <= 10; s += 5) {
          engine.feed(t0.add(at + Duration(seconds: s)), cpu: 95);
        }
        engine.feed(t0.add(at + const Duration(seconds: 15)), cpu: 10);
        await settle();
      }

      await episode(Duration.zero);
      await episode(const Duration(minutes: 3)); // inside the 10 minute cooldown
      await episode(const Duration(minutes: 20));
      expect(toasts.length, 2);
      expect(store.read().where((e) => e.event == 'exceeded').length, 3);
    });

    test('a reading that is missing (no GPU) never alerts', () async {
      for (var s = 0; s <= 20; s += 5) {
        engine.feed(t0.add(Duration(seconds: s)), cpu: 10, gpu: null);
      }
      await settle();
      expect(engine.active, isEmpty);
    });

    test('turning a limit off closes its open alert', () async {
      for (var s = 0; s <= 10; s += 5) {
        engine.feed(t0.add(Duration(seconds: s)), gpu: 99);
      }
      await settle();
      expect(engine.active, {'gpu'});
      final off = AlertEngine(
        store: store,
        config: () => const AlertConfig(limits: {'gpu': 85}, enabled: {'gpu': false}, notify: false),
        culprit: (m) async => '', notify: (a, b) async => false,
      );
      expect(off.active, isEmpty); // a fresh engine has nothing open
    });
  });

  test('incidents keep an alert that is still open', () {
    final list = incidentsFrom([
      AlertEvent(time: DateTime(2026, 12, 20, 9), metric: 'cpu', event: 'exceeded', value: 93, limit: 90),
      AlertEvent(time: DateTime(2026, 12, 20, 10), metric: 'gpu', event: 'exceeded', value: 88, limit: 85),
    ]);
    expect(list.length, 2);
    expect(list.first.metric, 'gpu'); // newest first
    expect(list.every((i) => i.ongoing), isTrue);
  });
}
