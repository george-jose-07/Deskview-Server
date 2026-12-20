import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import '../services/alert_engine.dart';
import '../services/live_monitor.dart';
import '../services/usage_store.dart';
import 'controls.dart';
import 'metric_detail.dart' show AlertLine;
import 'page_frame.dart';
import 'widgets.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) => PageFrame(
        title: 'Settings',
        subtitle: 'Theme, startup, alerts and saved data.',
        scroll: false,
        child: DvTabs(
          initial: app.settingsTab,
          labels: const ['Theme', 'General', 'Alerts', 'Data', 'Activity'],
          pages: [_ThemeTab(app), _GeneralTab(app), _AlertsTab(app), _DataTab(app), const _ActivityTab()],
        ),
      );
}

Widget _scroll(Widget child) => SingleChildScrollView(padding: const EdgeInsets.only(right: 6), child: Panel(padding: 22, child: child));

// ---------- Theme ----------

class _ThemeTab extends StatelessWidget {
  const _ThemeTab(this.app);
  final AppState app;

  Widget _modeButton(BuildContext context, String mode, IconData icon, String label) {
    final p = context.pal;
    final sel = Prefs.mode == mode;
    return Expanded(
      child: InkWell(
        onTap: () => app.setMode(mode),
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: motion(180),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: sel ? p.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: sel ? p.accent : p.line, width: sel ? 2 : 1),
          ),
          child: Column(children: [
            Icon(icon, size: 26, color: sel ? p.accent : p.muted),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(fontSize: 12, color: sel ? p.text : p.muted, fontWeight: sel ? FontWeight.bold : FontWeight.normal)),
          ]),
        ),
      ),
    );
  }

  /// A small preview of one colour family in the mode that is showing right now.
  Widget _swatch(BuildContext context, String key) {
    final p = context.pal;
    final selected = Prefs.accent == key;
    final theme = accentThemes[key]!;
    final c = theme.of(p.dark);
    return InkWell(
      onTap: () => app.setAccent(key),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 118, padding: const EdgeInsets.fromLTRB(9, 9, 9, 6),
        decoration: BoxDecoration(color: p.panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: selected ? p.accent : p.line, width: selected ? 2 : 1)),
        child: Column(children: [
          Container(
            height: 54, width: double.infinity,
            decoration: BoxDecoration(color: c.background, borderRadius: BorderRadius.circular(8), border: Border.all(color: c.line)),
            padding: const EdgeInsets.all(6),
            child: Container(
              decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(5), border: Border.all(color: c.line)),
              padding: const EdgeInsets.all(5),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(width: 22, height: 5, decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(3))),
                const SizedBox(height: 6),
                Container(width: 30, height: 4, decoration: BoxDecoration(color: c.muted, borderRadius: BorderRadius.circular(2))),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (selected) ...[Icon(Icons.check_circle_rounded, size: 14, color: p.accent), const SizedBox(width: 4)],
            Text(theme.title, style: TextStyle(fontSize: 12, color: selected ? p.text : p.muted, fontWeight: selected ? FontWeight.bold : FontWeight.normal)),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return _scroll(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Mode', style: TextStyle(fontWeight: FontWeight.bold)),
      Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 12),
        child: Text('Sun for light, moon for dark. Auto follows Windows.', style: TextStyle(fontSize: 12, color: p.muted)),
      ),
      SizedBox(
        width: 400,
        child: Row(children: [
          _modeButton(context, 'light', Icons.light_mode_rounded, 'Light'),
          const SizedBox(width: 10),
          _modeButton(context, 'dark', Icons.dark_mode_rounded, 'Dark'),
          const SizedBox(width: 10),
          _modeButton(context, 'auto', Icons.brightness_auto_rounded, 'Auto'),
        ]),
      ),
      Padding(padding: const EdgeInsets.symmetric(vertical: 18), child: Divider(height: 1, color: p.line)),
      const Text('Colour', style: TextStyle(fontWeight: FontWeight.bold)),
      Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 12),
        child: Text(
          'In light mode each colour is soft and light (light blue, light green...). In dark mode it is deep and dark. '
          'Default is plain white in light mode and plain black in dark mode.',
          style: TextStyle(fontSize: 12, color: p.muted),
        ),
      ),
      Wrap(spacing: 10, runSpacing: 10, children: [for (final k in accentThemes.keys) _swatch(context, k)]),
      Padding(padding: const EdgeInsets.symmetric(vertical: 18), child: Divider(height: 1, color: p.line)),
      SwitchRow(
        title: 'Reduce motion', note: 'Turns off the sliding, sweeping and fading animations.',
        value: Prefs.reduceMotion, onChanged: app.setReduceMotion,
      ),
    ]));
  }
}

// ---------- General ----------

Widget _page(List<Widget> children) =>
    SingleChildScrollView(padding: const EdgeInsets.only(right: 6, bottom: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children));

class _GeneralTab extends StatefulWidget {
  const _GeneralTab(this.app);
  final AppState app;
  @override
  State<_GeneralTab> createState() => _GeneralTabState();
}

class _GeneralTabState extends State<_GeneralTab> {
  final deviceNameCtl = TextEditingController();
  bool _filled = false;

  @override
  void dispose() {
    deviceNameCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    if (!_filled && app.displayName.isNotEmpty) {
      deviceNameCtl.text = app.displayName;
      _filled = true;
    }
    return _page([
      SettingsGroup(title: 'Startup', children: [
        SettingRow(
          title: 'Start DeskView when I sign in to Windows',
          note: 'DeskView starts hidden in the system tray. No window opens, and remote access, usage recording and alerts keep working. '
              'Click the tray icon to open it.'
              '${app.devBuild ? ' This is a development build, so Windows will start this build.' : ''}',
          trailing: Switch(value: app.autostart, onChanged: app.canAutostart ? app.setAutostart : null),
        ),
        const SettingRow(
          title: 'Closing the window',
          note: 'The close button hides DeskView in the tray. To stop it completely, use Quit in the side panel or the tray menu.',
        ),
      ]),
      SettingsGroup(title: 'This laptop', children: [
        SettingRow(
          title: 'Name shown on your phone',
          note: "This is how this laptop appears in the phone app's device list.",
          below: Loadable(
            loading: !app.devicesLoaded,
            skeleton: const Row(children: [
              Expanded(child: Skeleton(double.infinity, 50, radius: 10)),
              SizedBox(width: 10),
              Skeleton(104, 46, radius: 9),
            ]),
            child: Row(children: [
              Expanded(child: TextField(controller: deviceNameCtl, onSubmitted: (v) => app.saveName(v))),
              const SizedBox(width: 10),
              DvButton('Save name', () => app.saveName(deviceNameCtl.text), kind: 'primary', height: 46),
            ]),
          ),
        ),
      ]),
    ]);
  }
}

// ---------- Alerts ----------

/// Opens Explorer with [f] selected, or the data folder if the file is not there yet.
Future<void> _showInExplorer(File f) async {
  try {
    if (f.existsSync()) {
      await Process.run('explorer', ['/select,', f.path]);
    } else {
      await Process.run('explorer', [dataDir.path]);
    }
  } catch (_) {}
}

class _AlertsTab extends StatefulWidget {
  const _AlertsTab(this.app);
  final AppState app;
  @override
  State<_AlertsTab> createState() => _AlertsTabState();
}

class _AlertsTabState extends State<_AlertsTab> {
  final mon = LiveMonitor.instance;
  final Map<String, int> _drag = {}; // limits that are being dragged and not saved yet

  void _setLimit(String m, int v) => widget.app.changePrefs(() {
        switch (m) {
          case 'cpu':
            Prefs.cpuLimit = v;
          case 'gpu':
            Prefs.gpuLimit = v;
          default:
            Prefs.ramLimit = v;
        }
      });

  void _setOn(String m, bool v) => widget.app.changePrefs(() {
        switch (m) {
          case 'cpu':
            Prefs.cpuAlert = v;
          case 'gpu':
            Prefs.gpuAlert = v;
          default:
            Prefs.ramAlert = v;
        }
      });

  Widget _limitRow(String m, String title, double? usage) {
    final p = context.pal;
    final on = Prefs.alertOn(m);
    final limit = _drag[m] ?? Prefs.limitOf(m);
    final missing = usage == null;
    final note = missing
        ? 'No NVIDIA graphics card was found, so there is nothing to measure.'
        : on
            ? 'Alert when $title stays above $limit% for 10 seconds.'
            : '$title alerts are off.';
    return SettingRow(
      title: '$title limit',
      note: note,
      dim: !on || missing,
      trailing: Switch(value: on && !missing, onChanged: missing ? null : (v) => _setOn(m, v)),
      below: Row(children: [
        Expanded(
          child: LimitBar(
            limit: limit, usage: usage, enabled: on && !missing,
            onChanged: (v) => setState(() => _drag[m] = v),
            onChangeEnd: (v) {
              _setLimit(m, v);
              setState(() => _drag.remove(m));
            },
          ),
        ),
        const SizedBox(width: 16),
        SizedBox(
          width: 74,
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('$limit%', style: displayStyle(30, color: on && !missing ? p.text : p.muted)),
            Text(usage == null ? 'no reading' : 'now ${usage.round()}%', style: TextStyle(fontSize: 11.5, color: usage != null && usage > limit && on ? p.bad : p.muted)),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final app = widget.app;
    return ListenableBuilder(
      listenable: mon,
      builder: (context, _) {
        final incidents = incidentsFrom(mon.alerts.recent.reversed.toList()).take(8).toList();
        return _page([
          SettingsGroup(
            title: 'Usage limits',
            note: 'The bar shows how much is in use right now. Drag the handle to set where an alert starts. '
                'Short spikes are ignored: usage has to stay above the limit for 10 seconds.',
            children: [
              _limitRow('cpu', 'CPU', mon.cpu),
              _limitRow('gpu', 'GPU', mon.hasGpu ? mon.gpu : null),
              _limitRow('ram', 'Memory', mon.ram),
            ],
          ),
          SettingsGroup(title: 'When a limit is passed', children: [
            SettingRow(
              title: 'Show a Windows notification',
              note: Prefs.alertNotify
                  ? 'A notification names the busiest program. The alert is also saved to alert.csv.'
                  : 'No pop-up. Alerts are only saved to alert.csv and listed below.',
              trailing: Switch(value: Prefs.alertNotify, onChanged: (v) => app.changePrefs(() => Prefs.alertNotify = v)),
            ),
            SettingRow(
              title: 'Check that notifications work',
              note: 'Sends a test notification now. If you do not see it, check that Windows is not in Do not disturb or Focus assist.',
              trailing: DvButton('Send test', app.testNotification, height: 36),
            ),
          ]),
          SettingsGroup(title: 'Recent alerts', children: [
            if (incidents.isEmpty)
              const EmptyNote('No alerts yet', 'An alert is recorded when CPU, GPU or memory stays above its limit. It will show up here.', icon: Icons.notifications_none_rounded)
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
                child: Column(children: [for (final i in incidents) AlertLine(i, showMetric: true)]),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
              child: Row(children: [
                Expanded(child: Text('Saved in alert.csv in the DeskView data folder.', style: TextStyle(fontSize: 12.5, color: p.muted))),
                DvButton('Show alert.csv', () => _showInExplorer(mon.alertStore.file), height: 34),
                const SizedBox(width: 8),
                DvButton('Clear alerts', incidents.isEmpty ? null : _clearAlerts, kind: 'danger', height: 34),
              ]),
            ),
          ]),
        ]);
      },
    );
  }

  Future<void> _clearAlerts() async {
    final app = widget.app;
    if (!await app.confirm('Delete all saved alerts? This cannot be undone.')) return;
    mon.alertStore.clear();
    mon.alerts.loadRecent();
    app.toast('Alerts cleared', 'good');
  }
}

// ---------- Data ----------

class _DataTab extends StatefulWidget {
  const _DataTab(this.app);
  final AppState app;
  @override
  State<_DataTab> createState() => _DataTabState();
}

class _DataTabState extends State<_DataTab> {
  final mon = LiveMonitor.instance;
  late StorageInfo info = mon.store.info();

  void _refresh() => setState(() => info = mon.store.info());

  String _months(int m) => m == 1 ? '1 month' : (m == 12 ? '1 year' : '$m months');

  String _stored() {
    if (info.files == 0) return 'Nothing saved yet.';
    final span = info.oldest == null || info.newest == null
        ? ''
        : (info.oldest == info.newest ? ' from ${monthYearText(info.oldest!)}' : ' from ${monthYearText(info.oldest!)} to ${monthYearText(info.newest!)}');
    final alerts = mon.alertStore.bytes;
    return '${info.files} file${info.files == 1 ? '' : 's'}, ${formatBytesShort(info.bytes)}$span.'
        '${alerts > 0 ? ' Alerts add ${formatBytesShort(alerts)}.' : ''}';
  }

  Future<void> _cleanNow() async {
    final app = widget.app;
    final months = Prefs.cleanupMonths;
    if (!await app.confirm('Delete usage history and alerts older than ${_months(months)}?\n\nThis cannot be undone.')) return;
    final freed = mon.cleanup(months);
    _refresh();
    app.toast(freed > 0 ? 'Cleaned up, ${formatBytesShort(freed)} freed' : 'Nothing was old enough to delete', freed > 0 ? 'good' : 'info');
  }

  Future<void> _deleteAll() async {
    final app = widget.app;
    if (!await app.confirm('Delete ALL saved usage history and alerts?\n\nDeskView will start recording again from now. This cannot be undone.')) return;
    final freed = mon.deleteAllData();
    _refresh();
    app.toast('Deleted, ${formatBytesShort(freed)} freed', 'good');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final app = widget.app;
    return _page([
      SettingsGroup(title: 'Usage history', children: [
        SettingRow(
          title: 'Record usage history',
          note: 'Saves CPU, GPU, memory, disk and network readings every 10 seconds as CSV files you can open in Excel. '
              'It keeps recording with the window closed. The averages and charts in Home come from these files.',
          trailing: Switch(value: Prefs.recordHistory, onChanged: (v) => app.changePrefs(() => Prefs.recordHistory = v)),
        ),
        SettingRow(
          title: 'Saved so far',
          note: _stored(),
          trailing: DvButton('Open folder', () => Process.run('explorer', [dataDir.path]), height: 36),
        ),
      ]),
      SettingsGroup(title: 'Clean up', note: 'Cleaning up deletes both the usage history and alert.csv for the period you choose.', children: [
        SettingRow(
          title: 'Keep data for',
          note: 'Anything older than this is removed by the two options below.',
          trailing: DvSegments<int>(
            options: [for (final m in Prefs.cleanupChoices) (m, _months(m))],
            value: Prefs.cleanupMonths,
            onChanged: (v) => app.changePrefs(() => Prefs.cleanupMonths = v),
          ),
        ),
        SettingRow(
          title: 'Clean up automatically',
          note: 'When DeskView starts and every 12 hours, delete data older than ${_months(Prefs.cleanupMonths)}.',
          trailing: Switch(value: Prefs.cleanupAuto, onChanged: (v) => app.changePrefs(() => Prefs.cleanupAuto = v)),
        ),
        SettingRow(
          title: 'Clean up now',
          note: 'Delete data older than ${_months(Prefs.cleanupMonths)} right away.',
          trailing: DvButton('Clean up now', info.files == 0 && mon.alertStore.bytes == 0 ? null : _cleanNow, height: 36),
        ),
        SettingRow(
          title: 'Delete everything',
          note: 'Removes all usage history and alerts, whatever their age.',
          trailing: DvButton('Delete all data', info.files == 0 && mon.alertStore.bytes == 0 ? null : _deleteAll, kind: 'danger', height: 36),
        ),
      ]),
      Padding(
        padding: const EdgeInsets.only(left: 2),
        child: SelectableText('Files are saved in ${dataDir.path}', style: TextStyle(fontSize: 12, color: p.muted)),
      ),
    ]);
  }
}

// ---------- Activity ----------

class _ActivityTab extends StatefulWidget {
  const _ActivityTab();
  @override
  State<_ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends State<_ActivityTab> {
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Column(children: [
      Expanded(
        child: Panel(
          padding: 12,
          child: ValueListenableBuilder<List<String>>(
            valueListenable: AppLog.lines,
            builder: (_, lines, __) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
              });
              return ListView.builder(
                controller: scroll, itemCount: lines.length,
                itemBuilder: (_, i) {
                  final line = lines[i];
                  final problem = RegExp(r'could not|failed|error|fatal|unreachable', caseSensitive: false).hasMatch(line.substring(8));
                  return SelectableText.rich(TextSpan(style: const TextStyle(fontFamily: 'Consolas', fontSize: 12), children: [
                    TextSpan(text: line.substring(0, 8), style: TextStyle(color: p.muted)),
                    TextSpan(text: line.substring(8), style: TextStyle(color: problem ? p.bad : p.text)),
                  ]));
                },
              );
            },
          ),
        ),
      ),
      const SizedBox(height: 10),
      Row(children: [
        DvButton('Copy', () => Clipboard.setData(ClipboardData(text: AppLog.lines.value.join('\n'))), height: 34),
        const SizedBox(width: 8),
        DvButton('Clear', AppLog.clear, height: 34),
      ]),
    ]);
  }
}
