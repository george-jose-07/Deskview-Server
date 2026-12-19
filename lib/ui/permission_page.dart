import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import '../services/firebase_service.dart';
import 'page_frame.dart';
import 'widgets.dart';

/// Who can reach this laptop: remote access, view-only, the devices on the account, shared folders.
class PermissionPage extends StatelessWidget {
  const PermissionPage(this.app, {super.key});
  final AppState app;

  @override
  Widget build(BuildContext context) => PageFrame(
        title: 'Device permission',
        subtitle: 'Choose what your phone and your other devices are allowed to do on this laptop.',
        scroll: false,
        child: DvTabs(
          labels: const ['Access', 'Devices', 'Shared folders'],
          pages: [_AccessTab(app), _DevicesTab(app), _FoldersTab(app)],
        ),
      );
}

// ---------- Access ----------

class _AccessTab extends StatelessWidget {
  const _AccessTab(this.app);
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final running = app.runner.running, access = app.access;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(right: 6),
      child: Column(children: [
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
                  Flexible(child: Text(app.runner.status, overflow: TextOverflow.ellipsis)),
                ]),
                const SizedBox(height: 14),
                Wrap(spacing: 8, runSpacing: 8, children: [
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
        Panel(
          padding: 22,
          child: Column(children: [
            SwitchRow(
              title: 'View only', note: "Your phone can watch this laptop's screen but can't move the mouse or type.",
              value: app.viewOnly, onChanged: (v) => app.saveViewOptions(viewOnlyValue: v),
            ),
            Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Divider(height: 1, color: p.line)),
            SwitchRow(
              title: 'Only this laptop can change view only',
              note: 'When this is on, the View only switch in the phone app is locked. You can only turn view only on or off here.',
              value: app.viewLocked, onChanged: (v) => app.saveViewOptions(lockedValue: v),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        Panel(
          padding: 22,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SectionTitle(Icons.verified_user_rounded, 'What is allowed right now'),
            InfoRow('See the screen', _chip(access, 'Allowed', 'Blocked')),
            InfoRow('Move mouse and type', _chip(access && !app.viewOnly, 'Allowed', app.viewOnly ? 'View only' : 'Blocked')),
            InfoRow('Open shared folders', _chip(access && app.folders.isNotEmpty, '${app.folders.length} shared', app.folders.isEmpty ? 'None shared' : 'Blocked')),
            InfoRow('View-only switch', _chip(!app.viewLocked, 'Phone can change it', 'Locked to this laptop')),
          ]),
        ),
      ]),
    );
  }

  Widget _chip(bool on, String yes, String no) =>
      Align(alignment: Alignment.centerLeft, child: DvChip(on ? yes : no, kind: on ? 'good' : 'muted'));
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
          child: Loadable(
              loading: !app.devicesLoaded,
              skeleton: Column(children: [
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
                ]),
              child: app.devices.isEmpty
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
                            onTap: () => app.selectDevice(d.id),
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

// ---------- Shared folders ----------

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
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        DvButton('Add folder...', app.addFolder, kind: 'primary', height: 34),
        DvButton('Remove selected', selected == null ? null : () {
          app.removeFolder(selected!);
          setState(() => selected = null);
        }, height: 34),
        Text('Double-click a folder to open it', style: TextStyle(fontSize: 12, color: p.muted)),
      ]),
    ]);
  }
}
