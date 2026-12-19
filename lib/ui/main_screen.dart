import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import '../services/firebase_service.dart';
import '../services/system_stats.dart';
import 'widgets.dart';

class MainScreen extends StatelessWidget {
  const MainScreen(this.app, {super.key});
  final AppState app;

  String _greeting() {
    final h = DateTime.now().hour;
    return h < 12 ? 'Good morning' : (h < 18 ? 'Good afternoon' : 'Good evening');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final u = app.user;
    final name = (u?.name.trim().isNotEmpty ?? false) ? u!.name : (u?.email.split('@').first ?? '');
    final shown = name.length <= 24 ? name : '${name.substring(0, 23)}…';
    final running = app.runner.running, access = app.access;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      child: Column(children: [
        Row(children: [
          Image.asset('assets/deskview.png', width: 34, height: 34),
          const SizedBox(width: 10),
          Text('DeskView', style: displayStyle(36, color: p.text)),
          const Spacer(),
          InkWell(
            onTap: app.openSettings,
            child: Row(children: [
              Avatar(name),
              const SizedBox(width: 10),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_greeting(), style: TextStyle(fontSize: 11, color: p.muted)),
                Text(shown, style: const TextStyle(fontWeight: FontWeight.bold)),
              ]),
            ]),
          ),
          const SizedBox(width: 10),
          DvButton('Settings', app.openSettings, kind: 'ghost', height: 34),
        ]),
        const SizedBox(height: 14),
        Panel(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Remote access', style: TextStyle(color: p.muted)),
                AnimatedDefaultTextStyle(
                  duration: motion(320),
                  style: displayStyle(68, color: access ? p.good : p.bad),
                  child: Text(access ? 'ON' : 'OFF'),
                ),
                Row(children: [
                  Text('Server', style: TextStyle(color: p.muted)),
                  const SizedBox(width: 8),
                  Text(app.runner.status),
                ]),
                const SizedBox(height: 14),
                Wrap(spacing: 8, children: [
                  DvButton('Grant access', !access && !app.busy ? app.grant : null, kind: 'primary'),
                  DvButton('Revoke access', access && !app.busy ? app.revoke : null, kind: 'danger'),
                  DvButton(running ? 'Stop server' : 'Start server', (running || access) && !app.busy ? app.toggleServer : null),
                ]),
              ]),
            ),
            Pulse(active: running),
          ]),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: DvTabs(
            labels: const ['Devices', 'Folders', 'System', 'Activity'],
            pages: [_DevicesTab(app), _FoldersTab(app), const SystemTab(), const _ActivityTab()],
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Text('Closing this window keeps DeskView running in the tray.', style: TextStyle(fontSize: 12, color: p.muted)),
          const Spacer(),
          DvButton('Quit', app.quit, kind: 'ghost', height: 30),
        ]),
      ]),
    );
  }
}

// ---------- Devices ----------

class _DevicesTab extends StatelessWidget {
  const _DevicesTab(this.app);
  final AppState app;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Column(children: [
      Expanded(
        child: Panel(
          padding: 6,
          child: !app.devicesLoaded
              ? Column(children: [
                  for (var i = 0; i < 3; i++)
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(children: [
                        const Skeleton(14, 14),
                        const SizedBox(width: 14),
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Skeleton(150.0 - i * 22, 12), const SizedBox(height: 7), const Skeleton(70, 9)]),
                        const Spacer(),
                        const Skeleton(78, 24),
                      ]),
                    ),
                ])
              : app.devices.isEmpty
                  ? Center(child: Text('No devices on this account yet.', style: TextStyle(color: p.muted)))
                  : ListView.separated(
                      itemCount: app.devices.length,
                      separatorBuilder: (_, __) => Divider(height: 1, indent: 12, endIndent: 12, color: p.line),
                      itemBuilder: (_, i) {
                        final d = app.devices[i];
                        final mine = d.id == FirebaseService.deviceId;
                        final online = mine ? app.runner.running : d.online;
                        final access = mine ? app.access : d.accessGranted;
                        final selected = app.selectedDevice == d.id;
                        return Material(
                          color: selected ? p.selected : Colors.transparent,
                          child: InkWell(
                            onTap: () {
                              app.selectDevice(d.id);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                              child: Row(children: [
                                Container(
                                  width: 14, height: 14, margin: const EdgeInsets.only(right: 12),
                                  decoration: BoxDecoration(shape: BoxShape.circle, color: online ? p.good : Color.lerp(p.muted, p.panel, 0.45)),
                                ),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Row(children: [
                                      Flexible(child: Text(d.name, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.bold, color: mine ? p.accent : p.text))),
                                      if (mine) ...[const SizedBox(width: 8), const DvChip('This laptop', kind: 'accent', small: true)],
                                    ]),
                                    Text(online ? 'Online' : 'Offline', style: TextStyle(fontSize: 12, color: online ? p.good : p.muted)),
                                  ]),
                                ),
                                DvChip(access ? 'Access on' : 'Access off', kind: access ? 'good' : 'muted'),
                              ]),
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ),
      const SizedBox(height: 10),
      Row(children: [
        DvButton('Refresh', app.refreshDevices, height: 34),
        const SizedBox(width: 8),
        DvButton('Remove selected', app.removeSelected, height: 34),
      ]),
    ]);
  }
}

// ---------- Folders ----------

class _FoldersTab extends StatefulWidget {
  const _FoldersTab(this.app);
  final AppState app;
  @override
  State<_FoldersTab> createState() => _FoldersTabState();
}

class _FoldersTabState extends State<_FoldersTab> {
  String? selected;
  @override
  Widget build(BuildContext context) {
    final p = context.pal, app = widget.app;
    return Column(children: [
      Expanded(
        child: Panel(
          padding: 14,
          child: app.folders.isEmpty
              ? Center(child: Text('No folders shared yet.\nAdd one and your phone can open its files.', textAlign: TextAlign.center, style: TextStyle(color: p.muted)))
              : ListView(children: [
                  for (final f in app.folders)
                    GestureDetector(
                      onDoubleTap: () => app.openFolder(f),
                      child: ListTile(
                        dense: true, selected: selected == f, selectedTileColor: p.selected,
                        title: Text(f), onTap: () => setState(() => selected = f),
                      ),
                    ),
                ]),
        ),
      ),
      const SizedBox(height: 10),
      Row(children: [
        DvButton('Add folder...', app.addFolder, kind: 'primary', height: 34),
        const SizedBox(width: 8),
        DvButton('Remove selected', selected == null ? null : () {
          app.removeFolder(selected!);
          setState(() => selected = null);
        }, height: 34),
        const Spacer(),
        Text('Double-click a folder to open it', style: TextStyle(fontSize: 12, color: p.muted)),
      ]),
    ]);
  }
}

// ---------- System (live numbers for this laptop, only while the tab is open) ----------

class SystemTab extends StatefulWidget {
  const SystemTab({super.key});
  @override
  State<SystemTab> createState() => _SystemTabState();
}

class _SystemTabState extends State<SystemTab> {
  final cpu = CpuSampler();
  Timer? timer;
  double cpuV = 0, memV = 0, diskV = 0;
  String cpuNote = ' ', memNote = ' ', diskNote = ' ', netText = '';
  final down = <double>[], up = <double>[];
  ({int down, int up})? prev;
  double prevAt = 0;
  List<(String, String)> chips = [];

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) => _sample());
    _sample();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _sample() async {
    final s = SystemStats.instance;
    final c = await cpu.total();
    final mem = s.memory();
    final disk = s.diskUsage(s.systemDrive);
    final net = NetCounters.read();
    final now = nowSec();
    const gb = 1073741824;
    if (prev != null && now > prevAt) {
      final d = (net.down - prev!.down) / (now - prevAt), u = (net.up - prev!.up) / (now - prevAt);
      down.add(d < 0 ? 0 : d);
      up.add(u < 0 ? 0 : u);
      if (down.length > 60) down.removeAt(0);
      if (up.length > 60) up.removeAt(0);
      netText = 'Down ${formatSpeed(d)}      Up ${formatSpeed(u)}';
    }
    prev = net;
    prevAt = now;
    final threads = Platform.numberOfProcessors;
    final up0 = s.uptimeSeconds();
    final days = up0 ~/ 86400, hours = (up0 % 86400) ~/ 3600, minutes = (up0 % 3600) ~/ 60;
    final b = s.battery();
    final newChips = <(String, String)>[(days > 0 ? 'Up ${days}d ${hours}h' : 'Up ${hours}h ${minutes}m', 'accent')];
    if (b != null) {
      final pct = b['percent'] as int, plugged = b['plugged'] as bool;
      newChips.add(('Battery $pct%${plugged ? ', charging' : ''}', plugged || pct > 25 ? 'good' : 'warn'));
    }
    if (!mounted) return;
    setState(() {
      cpuV = c;
      memV = mem == null ? 0 : (mem.total - mem.avail) / mem.total * 100;
      diskV = disk == null || disk.total == 0 ? 0 : (disk.total - disk.free) / disk.total * 100;
      cpuNote = '$threads thread${threads == 1 ? '' : 's'}';
      memNote = mem == null ? ' ' : '${((mem.total - mem.avail) / gb).toStringAsFixed(1)} of ${(mem.total / gb).toStringAsFixed(0)} GB';
      diskNote = disk == null ? ' ' : '${((disk.total - disk.free) / gb).toStringAsFixed(0)} of ${(disk.total / gb).toStringAsFixed(0)} GB';
      chips = newChips;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget card(String title, double v, String note) => Expanded(
          child: Panel(
            padding: 12,
            child: Column(children: [
              Ring(v),
              const SizedBox(height: 8),
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(note, style: TextStyle(fontSize: 12, color: p.muted)),
            ]),
          ),
        );
    return SingleChildScrollView(
      child: Column(children: [
        Row(children: [card('Processor', cpuV, cpuNote), const SizedBox(width: 8), card('Memory', memV, memNote), const SizedBox(width: 8), card('Storage', diskV, diskNote)]),
        const SizedBox(height: 8),
        Panel(
          padding: 14,
          child: Column(children: [
            Row(children: [const Text('Network', style: TextStyle(fontWeight: FontWeight.bold)), const Spacer(), Text(netText, style: TextStyle(fontSize: 12, color: p.muted))]),
            const SizedBox(height: 8),
            Spark(a: down, b: up),
          ]),
        ),
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerLeft, child: Wrap(spacing: 8, children: [for (final c in chips) DvChip(c.$1, kind: c.$2)])),
      ]),
    );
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
        DvButton('Copy', () {
          Clipboard.setData(ClipboardData(text: AppLog.lines.value.join('\n')));
        }, height: 34),
        const SizedBox(width: 8),
        DvButton('Clear', AppLog.clear, height: 34),
      ]),
    ]);
  }
}
