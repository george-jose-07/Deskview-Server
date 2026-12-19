import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import 'login_screens.dart' show months;
import 'widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen(this.app, {super.key});
  final AppState app;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final nameCtl = TextEditingController(), deviceNameCtl = TextEditingController();
  int? day, month, year;
  bool _filled = false;
  String? _filledFor;

  void _fill() {
    final pf = widget.app.profile;
    if (pf == null) return;
    final key = '${pf.name}|${pf.dob}';
    if (_filledFor == key) return;
    _filledFor = key;
    nameCtl.text = pf.name;
    day = pf.dob?.day;
    month = pf.dob?.month;
    year = pf.dob?.year;
    if (!_filled) {
      deviceNameCtl.text = widget.app.displayName;
      _filled = true;
    }
  }

  void _saveProfile() {
    final app = widget.app;
    final name = nameCtl.text.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).join(' ');
    String? problem;
    if (name.length < 2) {
      problem = 'Enter your full name.';
    } else if (name.length > 60) {
      problem = 'That name is too long.';
    } else if (day == null || month == null || year == null) {
      problem = 'Choose your date of birth.';
    }
    DateTime? dob;
    if (problem == null) {
      dob = DateTime(year!, month!, day!);
      if (dob.month != month || dob.day != day) {
        problem = "That date doesn't exist.";
      } else if (dob.isAfter(DateTime.now())) {
        problem = "Your date of birth can't be in the future.";
      }
    }
    if (problem != null) {
      app.setProfileMsg(problem, error: true);
      return;
    }
    app.saveProfile(name, dob!);
  }

  Widget _divider(Pal p) => Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Divider(height: 1, color: p.line));

  Widget _drop(String hint, int? value, List<int> items, ValueChanged<int?> on, double w, {String Function(int)? label}) => SizedBox(
        width: w,
        child: DropdownButtonFormField<int>(
          value: value, isExpanded: true, hint: Text(hint), menuMaxHeight: 320,
          items: [for (final i in items) DropdownMenuItem(value: i, child: Text(label != null ? label(i) : '$i'))],
          onChanged: on,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = context.pal, app = widget.app;
    _fill();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Column(children: [
        Row(children: [
          DvButton('‹  Back', () => app.go(Screen.main), kind: 'ghost', height: 32),
          const SizedBox(width: 10),
          Text('Settings', style: displayStyle(34, color: p.text)),
        ]),
        const SizedBox(height: 12),
        Expanded(
          child: DvTabs(
            labels: const ['Account', 'Appearance', 'Remote access', 'General'],
            pages: [_account(p, app), _appearance(p, app), _remote(p, app), _general(p, app)],
          ),
        ),
      ]),
    );
  }

  Widget _scroll(Widget child) => SingleChildScrollView(child: Panel(padding: 22, child: child));

  Widget _account(Pal p, AppState app) => _scroll(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const FieldLabel('Full name', top: 0),
        TextField(controller: nameCtl),
        const FieldLabel('Email', top: 12),
        Text(app.user?.email ?? ''),
        const FieldLabel('Date of birth', top: 12),
        Row(children: [
          _drop('Day', day, [for (var d = 1; d <= 31; d++) d], (v) => setState(() => day = v), 80),
          const SizedBox(width: 8),
          _drop('Month', month, [for (var m = 1; m <= 12; m++) m], (v) => setState(() => month = v), 150, label: (m) => months[m - 1]),
          const SizedBox(width: 8),
          _drop('Year', year, [for (var y = DateTime.now().year; y >= 1900; y--) y], (v) => setState(() => year = v), 100),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          DvButton('Save details', app.busy ? null : _saveProfile, kind: 'primary'),
          const SizedBox(width: 14),
          Expanded(child: Text(app.settingsProfileMsg, style: TextStyle(fontSize: 12, color: app.settingsProfileErr ? p.bad : p.muted))),
        ]),
        _divider(p),
        const Text('Password', style: TextStyle(fontWeight: FontWeight.bold)),
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 10),
          child: Text('To change your password, DeskView emails a link to your address. Open it and choose a new one.', style: TextStyle(fontSize: 12, color: p.muted)),
        ),
        Row(children: [
          DvButton('Send password reset email', app.busy ? null : app.sendReset),
          const SizedBox(width: 14),
          Expanded(child: Text(app.settingsPasswordMsg, style: TextStyle(fontSize: 12, color: app.settingsPasswordErr ? p.bad : p.muted))),
        ]),
        _divider(p),
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Sign out', style: TextStyle(fontWeight: FontWeight.bold)),
              Text('Remote access on this laptop stops until you sign in again.', style: TextStyle(fontSize: 12, color: p.muted)),
            ]),
          ),
          DvButton('Sign out', app.confirmSignOut, kind: 'danger'),
        ]),
      ]));

  Widget _appearance(Pal p, AppState app) => _scroll(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Theme', style: TextStyle(fontWeight: FontWeight.bold)),
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 12),
          child: Text('The same colour themes as the phone app. Auto follows Windows.', style: TextStyle(fontSize: 12, color: p.muted)),
        ),
        Wrap(spacing: 10, runSpacing: 10, children: [for (final t in Prefs.themes) _swatch(p, app, t)]),
        _divider(p),
        SwitchRow(
          title: 'Reduce motion', note: 'Turns off the sliding, sweeping and fading animations.',
          value: Prefs.reduceMotion, onChanged: app.setReduceMotion,
        ),
      ]));

  Widget _swatch(Pal p, AppState app, String name) {
    final selected = Prefs.theme == name;
    Widget mini(Pal c) => Container(
          width: name == 'auto' ? 46 : 96, height: 54,
          decoration: BoxDecoration(color: c.background, borderRadius: BorderRadius.circular(8)),
          padding: const EdgeInsets.all(6),
          child: Container(
            decoration: BoxDecoration(color: c.panel, borderRadius: BorderRadius.circular(5)),
            padding: const EdgeInsets.all(5),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(width: 18, height: 5, color: c.accent),
              const SizedBox(height: 6),
              Container(width: 22, height: 4, color: c.muted),
            ]),
          ),
        );
    return InkWell(
      onTap: () => app.changeTheme(name),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 118, padding: const EdgeInsets.fromLTRB(9, 9, 9, 6),
        decoration: BoxDecoration(color: p.panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: selected ? p.accent : p.line, width: selected ? 2 : 1)),
        child: Column(children: [
          name == 'auto' ? Row(children: [mini(palFor('midnight')), const SizedBox(width: 4), mini(palFor('light'))]) : mini(palFor(name)),
          const SizedBox(height: 8),
          Text(Prefs.themeTitles[name]!, style: TextStyle(fontSize: 12, color: selected ? p.text : p.muted, fontWeight: selected ? FontWeight.bold : FontWeight.normal)),
        ]),
      ),
    );
  }

  Widget _remote(Pal p, AppState app) => _scroll(Column(children: [
        SwitchRow(
          title: 'View only', note: "Your phone can watch this laptop's screen but can't move the mouse or type.",
          value: app.viewOnly, onChanged: (v) => app.saveViewOptions(viewOnlyValue: v),
        ),
        _divider(p),
        SwitchRow(
          title: 'Only this laptop can change view only',
          note: 'When this is on, the View only switch in the phone app is locked. You can only turn view only on or off here.',
          value: app.viewLocked, onChanged: (v) => app.saveViewOptions(lockedValue: v),
        ),
      ]));

  Widget _general(Pal p, AppState app) => _scroll(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SwitchRow(
          title: 'Start DeskView when I sign in to Windows',
          note: 'DeskView then starts quietly in the system tray, so your phone can reach this laptop without you opening anything.'
              '${app.canAutostart ? '' : ' This works in the packaged app (DeskView.exe) only.'}',
          value: app.autostart, onChanged: app.canAutostart ? app.setAutostart : null,
        ),
        _divider(p),
        const Text('Name shown on your phone', style: TextStyle(fontWeight: FontWeight.bold)),
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 8),
          child: Text("This is how this laptop appears in the phone app's device list.", style: TextStyle(fontSize: 12, color: p.muted)),
        ),
        Row(children: [
          Expanded(child: TextField(controller: deviceNameCtl, onSubmitted: (v) => app.saveName(v))),
          const SizedBox(width: 10),
          DvButton('Save name', () => app.saveName(deviceNameCtl.text), kind: 'primary', height: 46),
        ]),
      ]));
}
