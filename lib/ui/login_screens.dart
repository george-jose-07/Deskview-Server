import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import 'motion.dart';
import 'widgets.dart';

const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const minPassword = 8;
final emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

(int, String) passwordStrength(String pw) {
  if (pw.isEmpty) return (0, '');
  if (pw.length < minPassword) return (1, 'Too short');
  var score = 1;
  if (RegExp(r'[a-z]').hasMatch(pw) && RegExp(r'[A-Z]').hasMatch(pw)) score++;
  if (RegExp(r'\d').hasMatch(pw)) score++;
  if (RegExp(r'[^A-Za-z0-9]').hasMatch(pw)) score++;
  return (score, const {1: 'Weak', 2: 'Fair', 3: 'Good', 4: 'Strong'}[score]!);
}

/// Sign in and sign up share one layout: the DeskView panel on the left, the form on the right.
/// Below 860 px wide only the form is shown.
class _AuthLayout extends StatelessWidget {
  const _AuthLayout({required this.title, required this.subtitle, required this.form});
  final String title, subtitle;
  final Widget form;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return LayoutBuilder(builder: (context, box) {
      final split = box.maxWidth >= 860;
      return Row(children: [
        if (split) const Expanded(flex: 11, child: Padding(padding: EdgeInsets.all(12), child: _BrandPanel())),
        Expanded(
          flex: 9,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (!split) Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Image.asset('assets/deskview.png', width: 44, height: 44),
                      const SizedBox(width: 10),
                      Text('DeskView', style: displayStyle(40, color: p.text)),
                    ]),
                  ),
                  Appear(child: Text(title, style: displayStyle(46, color: p.text))),
                  const SizedBox(height: 6),
                  Appear(delay: 60, child: Text(subtitle, style: TextStyle(color: p.muted, fontSize: 13.5))),
                  Appear(delay: 120, child: form),
                ]),
              ),
            ),
          ),
        ),
      ]);
    });
  }
}

class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  Widget _point(BuildContext context, IconData icon, String text) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(children: [
        Container(
          width: 36, height: 36,
          decoration: BoxDecoration(color: p.panel.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(11)),
          child: Icon(icon, size: 19, color: p.accent),
        ),
        const SizedBox(width: 14),
        Expanded(child: Text(text, style: TextStyle(color: p.text, fontSize: 14))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      decoration: BoxDecoration(
        color: p.tint(p.accent, p.dark ? 0.2 : 0.17),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: p.tint(p.accent, 0.4)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(27),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(36, 32, 36, 0),
          child: LayoutBuilder(builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Image.asset('assets/deskview.png', width: 40, height: 40),
                    const SizedBox(width: 12),
                    Text('DeskView', style: displayStyle(34, color: p.text)),
                  ]),
                  const SizedBox(height: 40),
                  Appear(delay: 80, child: Text('Watch this laptop.', style: displayStyle(60, color: p.text))),
                  Appear(delay: 160, child: Text('Reach it from your phone.', style: displayStyle(60, color: p.accent))),
                  const SizedBox(height: 28),
                  Appear(delay: 260, child: _point(context, Icons.monitor_heart_rounded, 'Live CPU, memory, disk and network readings')),
                  Appear(delay: 320, child: _point(context, Icons.phone_iphone_rounded, 'See the screen and take control from your phone')),
                  Appear(delay: 380, child: _point(context, Icons.folder_shared_rounded, 'Open the folders you choose to share')),
                  const Spacer(),
                  SizedBox(height: 110, child: PulseTrace(load: 55, color: p.accent)),
                ]),
              ),
            ),
          )),
        ),
      ),
    );
  }
}

/// One line of feedback under a form. Always reserves the same height, so the form does not jump when a message appears.
class _FormMessage extends StatelessWidget {
  const _FormMessage(this.text, this.error);
  final String text;
  final bool error;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return SizedBox(
      height: 40,
      child: Align(
        alignment: Alignment.centerLeft,
        child: AnimatedSwitcher(
          duration: motion(200),
          child: Row(key: ValueKey(text), children: [
            if (text.isNotEmpty && error) ...[Icon(Icons.error_outline_rounded, size: 16, color: p.bad), const SizedBox(width: 8)],
            Expanded(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: error ? p.bad : p.muted))),
          ]),
        ),
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen(this.app, {super.key});
  final AppState app;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final email = TextEditingController(), password = TextEditingController();
  final passwordFocus = FocusNode();

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    passwordFocus.dispose();
    super.dispose();
  }

  void _submit() async {
    final pw = password.text;
    await widget.app.signIn(email.text.trim(), pw);
    password.clear();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal, app = widget.app;
    return _AuthLayout(
      title: 'Welcome back',
      subtitle: 'Sign in to add this laptop to your account.',
      form: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const FieldLabel('Email', top: 26),
        DvField(controller: email, autofocus: true, icon: Icons.mail_outline_rounded, onSubmit: passwordFocus.requestFocus),
        const FieldLabel('Password'),
        DvField(controller: password, focusNode: passwordFocus, reveal: true, icon: Icons.lock_outline_rounded, onSubmit: _submit),
        const SizedBox(height: 10),
        _FormMessage(app.loginMsg, app.loginMsgError),
        DvButton(app.busy ? 'Signing in...' : 'Sign in', app.busy ? null : _submit, kind: 'primary', size: DvSize.lg, expand: true),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('New to DeskView?', style: TextStyle(fontSize: 12.5, color: p.muted)),
          DvButton('Create an account', app.busy ? null : () {
            app.setSignupMsg('');
            app.go(Screen.signup);
          }, kind: 'link', size: DvSize.sm),
        ]),
      ]),
    );
  }
}

class SignupScreen extends StatefulWidget {
  const SignupScreen(this.app, {super.key});
  final AppState app;
  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final name = TextEditingController(), email = TextEditingController(), password = TextEditingController();
  int? day, month, year;

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  void _submit() {
    final app = widget.app;
    final n = name.text.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).join(' ');
    final e = email.text.trim(), pw = password.text;
    String? problem;
    if (n.length < 2) {
      problem = 'Enter your full name.';
    } else if (n.length > 60) {
      problem = 'That name is too long.';
    } else if (!emailPattern.hasMatch(e)) {
      problem = 'Enter a valid email address.';
    } else if (pw.length < minPassword) {
      problem = 'Use at least $minPassword characters for the password.';
    }
    DateTime? dob;
    if (problem == null) {
      if (day == null || month == null || year == null) {
        problem = 'Choose your date of birth.';
      } else {
        dob = DateTime(year!, month!, day!);
        if (dob.month != month || dob.day != day) {
          problem = "That date doesn't exist.";
        } else if (dob.isAfter(DateTime.now())) {
          problem = "Your date of birth can't be in the future.";
        }
      }
    }
    if (problem != null) {
      app.setSignupMsg(problem, error: true);
      return;
    }
    app.signUp(n, e, pw, dob!);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal, app = widget.app;
    final (score, label) = passwordStrength(password.text);
    final color = score <= 1 ? p.bad : (score == 2 ? p.warn : p.good);
    return _AuthLayout(
      title: 'Create your account',
      subtitle: 'One account for this laptop and your phone.',
      form: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const FieldLabel('Full name', top: 22),
        DvField(controller: name, autofocus: true, icon: Icons.person_outline_rounded, onSubmit: _submit),
        const FieldLabel('Email'),
        DvField(controller: email, icon: Icons.mail_outline_rounded, onSubmit: _submit),
        const FieldLabel('Password'),
        DvField(controller: password, reveal: true, icon: Icons.lock_outline_rounded, onSubmit: _submit, onChanged: (_) => setState(() {})),
        const SizedBox(height: 10),
        Row(children: [
          for (var i = 0; i < 4; i++)
            Expanded(
              child: AnimatedContainer(
                duration: motion(240), height: 6, margin: EdgeInsets.only(right: i < 3 ? 4 : 0),
                decoration: BoxDecoration(color: i < score ? color : p.line, borderRadius: BorderRadius.circular(3)),
              ),
            ),
          const SizedBox(width: 12),
          SizedBox(
            width: 120,
            child: Text(label.isEmpty ? 'At least $minPassword characters' : label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: label.isEmpty ? p.muted : color)),
          ),
        ]),
        const FieldLabel('Date of birth'),
        Row(children: [
          Expanded(flex: 3, child: DvDrop<int>(hint: 'Day', value: day, items: [for (var d = 1; d <= 31; d++) d], onChanged: (v) => setState(() => day = v))),
          const SizedBox(width: 8),
          Expanded(flex: 5, child: DvDrop<int>(hint: 'Month', value: month, items: [for (var m = 1; m <= 12; m++) m], onChanged: (v) => setState(() => month = v), label: (m) => months[m - 1])),
          const SizedBox(width: 8),
          Expanded(flex: 4, child: DvDrop<int>(hint: 'Year', value: year, items: [for (var y = DateTime.now().year; y >= 1900; y--) y], onChanged: (v) => setState(() => year = v))),
        ]),
        const SizedBox(height: 10),
        _FormMessage(app.signupMsg, app.signupMsgError),
        DvButton(app.busy ? 'Creating account...' : 'Create account', app.busy ? null : _submit, kind: 'primary', size: DvSize.lg, expand: true),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('Already have an account?', style: TextStyle(fontSize: 12.5, color: p.muted)),
          DvButton('Sign in', () => app.go(Screen.login), kind: 'link', size: DvSize.sm),
        ]),
      ]),
    );
  }
}
