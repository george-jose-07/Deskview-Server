import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import '../services/firebase_service.dart';
import 'bento.dart';
import 'controls.dart';
import 'extras.dart';
import 'motion.dart';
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

  Widget _chip(bool on, String yes, String no) => Align(alignment: Alignment.centerLeft, child: DvChip(on ? yes : no, kind: on ? 'good' : 'muted', small: true));

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final running = app.runner.running, access = app.access;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 8),
      child: Bento([
        // the control: big ON / OFF, a live trace while the server runs, and the three buttons
        BentoTile(
          Tile(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Remote access', style: TextStyle(color: p.muted, fontSize: 13)),
              SizedBox(
                height: 62,
                child: Row(children: [
                  AnimatedDefaultTextStyle(
                    duration: motion(320),
                    style: displayStyle(58, color: access ? p.good : p.bad),
                    child: Text(access ? 'ON' : 'OFF'),
                  ),
                  const SizedBox(width: 18),
                  Expanded(child: PulseTrace(load: running ? 60 : 4, color: running ? p.good : p.muted)),
                ]),
              ),
              const SizedBox(height: 4),
              Row(children: [
                Text('Server', style: TextStyle(color: p.muted, fontSize: 13)),
                const SizedBox(width: 8),
                Flexible(child: Text(app.runner.status, maxLines: 1, overflow: TextOverflow.ellipsis)),
              ]),
              const SizedBox(height: 14),
              Wrap(spacing: 8, runSpacing: 8, children: [
                DvButton('Grant access', !access && !app.busy ? app.grant : null, kind: 'primary', icon: Icons.lock_open_rounded),
                DvButton('Revoke access', access && !app.busy ? app.revoke : null, kind: 'danger', icon: Icons.block_rounded),
                DvButton(running ? 'Stop server' : 'Start server', (running || access) && !app.busy ? app.toggleServer : null,
                    icon: running ? Icons.stop_rounded : Icons.play_arrow_rounded),
              ]),
            ]),
          ),
          w: 7, m: 6,
        ),
        BentoTile(
          Tile(
            icon: Icons.verified_user_rounded, title: 'What is allowed right now',
            child: SingleChildScrollView(
              child: Column(children: [
                InfoRow('See the screen', _chip(access, 'Allowed', 'Blocked'), labelWidth: 150),
                InfoRow('Move mouse and type', _chip(access && !app.viewOnly, 'Allowed', app.viewOnly ? 'View only' : 'Blocked'), labelWidth: 150),
                InfoRow('Open shared folders', _chip(access && Prefs.filesAccess && app.folders.isNotEmpty, '${app.folders.length} shared', app.folders.isEmpty ? 'None shared' : 'Blocked'), labelWidth: 150),
                InfoRow('Clipboard sync', _chip(access && Prefs.clipboardSync, 'Allowed', 'Blocked'), labelWidth: 150),
                InfoRow('View-only switch', _chip(!app.viewLocked, 'Phone can change it', 'Locked to this laptop'), labelWidth: 150),
              ]),
            ),
          ),
          w: 5, m: 6,
        ),
        BentoTile(
          Tile(
            child: Center(
              child: SwitchRow(
                title: 'View only', note: "Your phone can watch this laptop's screen but can't move the mouse or type.",
                value: app.viewOnly, onChanged: (v) => app.saveViewOptions(viewOnlyValue: v),
              ),
            ),
          ),
          w: 6, m: 6, rows: 1,
        ),
        BentoTile(
          Tile(
            child: Center(
              child: SwitchRow(
                title: 'Only this laptop can change view only',
                note: 'When on, the View only switch in the phone app is locked. You can turn it on or off only here.',
                value: app.viewLocked, onChanged: (v) => app.saveViewOptions(lockedValue: v),
              ),
            ),
          ),
          w: 6, m: 6, rows: 1,
        ),
        BentoTile(
          Tile(
            child: Center(
              child: SwitchRow(
                title: 'Allow shared folders', note: 'Your phone can browse and transfer files in the shared folders.',
                value: Prefs.filesAccess, onChanged: (v) => app.changePrefs(() => Prefs.filesAccess = v),
              ),
            ),
          ),
          w: 6, m: 6, rows: 1,
        ),
        BentoTile(
          Tile(
            child: Center(
              child: SwitchRow(
                title: 'Sync clipboard', note: 'Copied text is shared between this laptop and your phone.',
                value: Prefs.clipboardSync, onChanged: (v) => app.changePrefs(() => Prefs.clipboardSync = v),
              ),
            ),
          ),
          w: 6, m: 6, rows: 1,
        ),
        BentoTile(
          Tile(
            child: Center(
              child: SwitchRow(
                title: 'Ask before each connection', note: 'Shows "Allow this phone?" here. No answer means no.',
                value: Prefs.askToConnect, onChanged: (v) => app.changePrefs(() => Prefs.askToConnect = v),
              ),
            ),
          ),
          w: 12, m: 6, rows: 1,
        ),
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
    final devices = app.devices.where((d) => !app.pendingDelete.contains(d.id)).toList();
    return Column(children: [
      Expanded(
        child: Tile(
          pad: 8,
          child: Loadable(
            loading: !app.devicesLoaded,
            skeleton: Column(children: [
              for (var i = 0; i < 3; i++)
                SizedBox(
                  height: 64,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(children: [
                      const Skeleton(12, 12, radius: 6),
                      const SizedBox(width: 14),
                      Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [Skeleton(150.0 - i * 22, 12), const SizedBox(height: 7), const Skeleton(70, 9)]),
                      const Spacer(),
                      const Skeleton(78, 24, radius: 12),
                    ]),
                  ),
                ),
            ]),
            child: devices.isEmpty
                ? const EmptyNote('No devices on this account yet', 'Sign in to DeskView on your phone and it will show up here.', icon: Icons.devices_other_rounded)
                : ListView.separated(
                    itemCount: devices.length,
                    separatorBuilder: (_, __) => Divider(height: 1, indent: 12, endIndent: 12, color: p.line),
                    itemBuilder: (_, i) {
                      final d = devices[i];
                      final mine = d.id == FirebaseService.deviceId;
                      final online = mine ? app.runner.running : d.online;
                      final access = mine ? app.access : d.accessGranted;
                      final selected = app.selectedDevice == d.id;
                      return AnimatedContainer(
                        duration: motion(160),
                        decoration: BoxDecoration(color: selected ? p.selected : Colors.transparent, borderRadius: BorderRadius.circular(Dv.radiusInner)),
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(Dv.radiusInner),
                            onTap: () => app.selectDevice(d.id),
                            child: SizedBox(
                              height: 64,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                child: Row(children: [
                                  AnimatedContainer(
                                    duration: motion(240), width: 12, height: 12, margin: const EdgeInsets.only(right: 14),
                                    decoration: BoxDecoration(shape: BoxShape.circle, color: online ? p.good : p.tint(p.muted, 0.5)),
                                  ),
                                  Icon(mine ? Icons.laptop_windows_rounded : Icons.devices_rounded, size: 22, color: mine ? p.accent : p.muted),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Row(children: [
                                        Flexible(child: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: mine ? p.accent : p.text))),
                                        if (mine) ...[const SizedBox(width: 8), const DvChip('This laptop', kind: 'accent', small: true)],
                                      ]),
                                      Text(online ? 'Online' : 'Offline', style: TextStyle(fontSize: 12, color: online ? p.good : p.muted)),
                                    ]),
                                  ),
                                  DvChip(access ? 'Access on' : 'Access off', kind: access ? 'good' : 'muted', small: true),
                                  Builder(builder: (button) => IconButton(
                                    tooltip: 'Device options', icon: const Icon(Icons.more_vert_rounded),
                                    onPressed: () => deviceMenu(button, app, d.id, d.name),
                                  )),
                                ]),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Row(children: [
        StatefulBuilder(builder: (_, set) => IconButton.outlined(
          tooltip: 'Refresh devices',
          onPressed: () { set(() => _turns++); app.refreshDevices(); },
          icon: AnimatedRotation(turns: _turns, duration: motion(600), curve: Curves.easeInOutCubic, child: const Icon(Icons.refresh_rounded)),
        )),
      ]),
    ]);
  }
}

double _turns = 0;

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
        child: Tile(
          pad: 8,
          child: app.folders.isEmpty
              ? EmptyNote('No folders shared yet', 'Add one and your phone can open its files.', icon: Icons.folder_off_outlined,
                  action: DvButton('Add folder...', app.addFolder, kind: 'primary', size: DvSize.sm, icon: Icons.create_new_folder_rounded))
              : ListView(children: [
                  for (final f in app.folders)
                    AnimatedContainer(
                      duration: motion(160),
                      decoration: BoxDecoration(color: selected == f ? p.selected : Colors.transparent, borderRadius: BorderRadius.circular(Dv.radiusInner)),
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(Dv.radiusInner),
                          onTap: () => setState(() => selected = f),
                          onDoubleTap: () => app.openFolder(f),
                          child: SizedBox(
                            height: 52,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              child: Row(children: [
                                Icon(Icons.folder_rounded, color: p.series1),
                                const SizedBox(width: 14),
                                Expanded(child: Text(f, maxLines: 1, overflow: TextOverflow.ellipsis)),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ),
                ]),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        DvButton('Add folder...', app.addFolder, kind: 'primary', size: DvSize.sm, icon: Icons.create_new_folder_rounded),
        DvButton('Remove selected', selected == null ? null : () {
          app.removeFolder(selected!);
          setState(() => selected = null);
        }, size: DvSize.sm, icon: Icons.delete_outline_rounded),
        Text('Double-click a folder to open it', style: TextStyle(fontSize: 12, color: p.muted)),
      ]),
    ]);
  }
}
