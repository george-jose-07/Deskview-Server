import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/theme.dart';
import 'login_screens.dart' show months;
import 'page_frame.dart';
import 'widgets.dart';

/// Your account: name, date of birth, password and sign out.
class ProfilePage extends StatefulWidget {
  const ProfilePage(this.app, {super.key});
  final AppState app;
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final nameCtl = TextEditingController();
  int? day, month, year;
  String? _filledFor;

  @override
  void dispose() {
    nameCtl.dispose();
    super.dispose();
  }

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
  }

  void _save() {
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

  Widget _drop(String hint, int? value, List<int> items, ValueChanged<int?> on, double w, {String Function(int)? label}) => SizedBox(
        width: w,
        child: DropdownButtonFormField<int>(
          value: value, isExpanded: true, hint: Text(hint), menuMaxHeight: 320,
          items: [for (final i in items) DropdownMenuItem(value: i, child: Text(label != null ? label(i) : '$i'))],
          onChanged: on,
        ),
      );

  Widget _divider(Pal p) => Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Divider(height: 1, color: p.line));

  @override
  Widget build(BuildContext context) {
    final p = context.pal, app = widget.app;
    _fill();
    final shownName = (app.user?.name.trim().isNotEmpty ?? false) ? app.user!.name : (app.user?.email ?? '');
    return PageFrame(
      title: 'Profile',
      subtitle: 'Your DeskView account.',
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(children: [
          Panel(
            padding: 20,
            child: Row(children: [
              Avatar(shownName, size: 64),
              const SizedBox(width: 18),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(shownName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                  const SizedBox(height: 2),
                  Text(app.user?.email ?? '', style: TextStyle(color: p.muted)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 6, children: [
                    DvChip(app.displayName.isEmpty ? 'This laptop' : app.displayName, kind: 'accent', small: true),
                    DvChip(app.access ? 'Remote access on' : 'Remote access off', kind: app.access ? 'good' : 'muted', small: true),
                  ]),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          Panel(
            padding: 22,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const FieldLabel('Full name', top: 0),
              Loadable(
                loading: app.profileLoading,
                skeleton: const Skeleton(double.infinity, 50, radius: 10),
                child: TextField(controller: nameCtl),
              ),
              const FieldLabel('Email', top: 12),
              Text(app.user?.email ?? ''),
              const FieldLabel('Date of birth', top: 12),
              Loadable(
                loading: app.profileLoading,
                skeleton: const Row(children: [
                  Skeleton(80, 50, radius: 10),
                  SizedBox(width: 8),
                  Skeleton(150, 50, radius: 10),
                  SizedBox(width: 8),
                  Skeleton(100, 50, radius: 10),
                ]),
                child: Row(children: [
                  _drop('Day', day, [for (var d = 1; d <= 31; d++) d], (v) => setState(() => day = v), 80),
                  const SizedBox(width: 8),
                  _drop('Month', month, [for (var m = 1; m <= 12; m++) m], (v) => setState(() => month = v), 150, label: (m) => months[m - 1]),
                  const SizedBox(width: 8),
                  _drop('Year', year, [for (var y = DateTime.now().year; y >= 1900; y--) y], (v) => setState(() => year = v), 100),
                ]),
              ),
              const SizedBox(height: 16),
              Row(children: [
                DvButton('Save details', app.busy || app.profileLoading ? null : _save, kind: 'primary'),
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
            ]),
          ),
        ]),
      ),
    );
  }
}
