import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import 'page_frame.dart';
import 'widgets.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) => PageFrame(
        title: 'Settings',
        subtitle: 'Theme, startup and activity.',
        scroll: false,
        child: DvTabs(
          labels: const ['Theme', 'General', 'Activity'],
          pages: [_ThemeTab(app), _GeneralTab(app), const _ActivityTab()],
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
    final p = context.pal, app = widget.app;
    if (!_filled && app.displayName.isNotEmpty) {
      deviceNameCtl.text = app.displayName;
      _filled = true;
    }
    return _scroll(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SwitchRow(
        title: 'Start DeskView when I sign in to Windows',
        note: 'DeskView then starts quietly in the system tray, so your phone can reach this laptop without you opening anything.'
            '${app.canAutostart ? '' : ' This works in the packaged app (DeskView.exe) only.'}',
        value: app.autostart, onChanged: app.canAutostart ? app.setAutostart : null,
      ),
      Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Divider(height: 1, color: p.line)),
      const Text('Name shown on your phone', style: TextStyle(fontWeight: FontWeight.bold)),
      Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 8),
        child: Text("This is how this laptop appears in the phone app's device list.", style: TextStyle(fontSize: 12, color: p.muted)),
      ),
      Loadable(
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
    ]));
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
