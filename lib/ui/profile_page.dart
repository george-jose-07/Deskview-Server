import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/theme.dart';
import 'login_screens.dart' show months;
import 'bento.dart';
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

  @override
  Widget build(BuildContext context) {
    final p = context.pal, app = widget.app;
    _fill();
    final shownName = (app.user?.name.trim().isNotEmpty ?? false) ? app.user!.name : (app.user?.email ?? '');
    return PageFrame(
      title: 'Profile',
      subtitle: 'Your DeskView account.',
      child: Bento([
        // who you are
        BentoTile(
          Tile(
            child: Row(children: [
              Avatar(shownName, size: 68),
              const SizedBox(width: 20),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(shownName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19)),
                  const SizedBox(height: 2),
                  Text(app.user?.email ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted)),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 22,
                    child: Row(children: [
                      Flexible(child: DvChip(app.displayName.isEmpty ? 'This laptop' : app.displayName, kind: 'accent', small: true, icon: Icons.laptop_windows_rounded)),
                      const SizedBox(width: 8),
                      DvChip(app.access ? 'Remote access on' : 'Remote access off', kind: app.access ? 'good' : 'muted', small: true, dot: true),
                    ]),
                  ),
                ]),
              ),
            ]),
          ),
          w: 12, rows: 1,
        ),
        // details form
        BentoTile(
          Tile(
            icon: Icons.badge_rounded, title: 'Details',
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const FieldLabel('Full name', top: 0),
                Loadable(
                  loading: app.profileLoading,
                  skeleton: const Skeleton(double.infinity, Dv.field, radius: Dv.radiusInner),
                  child: TextField(controller: nameCtl),
                ),
                const FieldLabel('Email', top: 12),
                Text(app.user?.email ?? ''),
                const FieldLabel('Date of birth', top: 12),
                Loadable(
                  loading: app.profileLoading,
                  skeleton: const Row(children: [
                    Expanded(flex: 3, child: Skeleton(double.infinity, Dv.field, radius: Dv.radiusInner)),
                    SizedBox(width: 8),
                    Expanded(flex: 5, child: Skeleton(double.infinity, Dv.field, radius: Dv.radiusInner)),
                    SizedBox(width: 8),
                    Expanded(flex: 4, child: Skeleton(double.infinity, Dv.field, radius: Dv.radiusInner)),
                  ]),
                  child: Row(children: [
                    Expanded(flex: 3, child: DvDrop<int>(hint: 'Day', value: day, items: [for (var d = 1; d <= 31; d++) d], onChanged: (v) => setState(() => day = v))),
                    const SizedBox(width: 8),
                    Expanded(flex: 5, child: DvDrop<int>(hint: 'Month', value: month, items: [for (var m = 1; m <= 12; m++) m], onChanged: (v) => setState(() => month = v), label: (m) => months[m - 1])),
                    const SizedBox(width: 8),
                    Expanded(flex: 4, child: DvDrop<int>(hint: 'Year', value: year, items: [for (var y = DateTime.now().year; y >= 1900; y--) y], onChanged: (v) => setState(() => year = v))),
                  ]),
                ),
                const SizedBox(height: 16),
                Row(children: [
                  DvButton('Save details', app.busy || app.profileLoading ? null : _save, kind: 'primary', icon: Icons.check_rounded),
                  const SizedBox(width: 14),
                  Expanded(child: Text(app.settingsProfileMsg, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: app.settingsProfileErr ? p.bad : p.muted))),
                ]),
              ]),
            ),
          ),
          w: 7, m: 6, rows: 3,
        ),
        // password
        BentoTile(
          Tile(
            icon: Icons.key_rounded, title: 'Password', iconColor: p.series1,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('To change your password, DeskView emails a link to your address. Open it and choose a new one.', style: TextStyle(fontSize: 12.5, color: p.muted, height: 1.4)),
                const SizedBox(height: 12),
                DvButton('Send password reset email', app.busy ? null : app.sendReset, icon: Icons.forward_to_inbox_rounded),
                if (app.settingsPasswordMsg.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(app.settingsPasswordMsg, style: TextStyle(fontSize: 12, color: app.settingsPasswordErr ? p.bad : p.muted)),
                ],
              ]),
            ),
          ),
          w: 5, m: 6,
        ),
        // sign out
        BentoTile(
          Tile(
            child: Row(children: [
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Sign out', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text('Remote access on this laptop stops until you sign in again.', style: TextStyle(fontSize: 12, color: p.muted)),
                ]),
              ),
              const SizedBox(width: 12),
              DvButton('Sign out', app.confirmSignOut, kind: 'danger', icon: Icons.logout_rounded),
            ]),
          ),
          w: 5, m: 6, rows: 1,
        ),
      ]),
    );
  }
}
