import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/theme.dart';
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

class LoginScreen extends StatefulWidget {
  const LoginScreen(this.app, {super.key});
  final AppState app;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final email = TextEditingController(), password = TextEditingController();
  final passwordFocus = FocusNode();

  void _submit() async {
    final pw = password.text;
    await widget.app.signIn(email.text.trim(), pw);
    password.clear();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal, app = widget.app;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: SizedBox(
          width: 400,
          child: Panel(
            padding: 30,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Image.asset('assets/deskview.png', width: 88, height: 88),
              const SizedBox(height: 8),
              Text('DeskView', style: displayStyle(56, color: p.text)),
              Text('Sign in to add this laptop to your account', style: TextStyle(color: p.muted, fontSize: 13)),
              const Align(alignment: Alignment.centerLeft, child: FieldLabel('Email', top: 20)),
              TextField(controller: email, autofocus: true, onSubmitted: (_) => passwordFocus.requestFocus()),
              const Align(alignment: Alignment.centerLeft, child: FieldLabel('Password')),
              Focus(focusNode: passwordFocus, child: DvField(controller: password, reveal: true, onSubmit: _submit)),
              const SizedBox(height: 22),
              SizedBox(width: double.infinity, child: DvButton('Sign in', app.busy ? null : _submit, kind: 'primary', height: 44)),
              const SizedBox(height: 10),
              Text(app.loginMsg, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: app.loginMsgError ? p.bad : p.muted)),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('New to DeskView?', style: TextStyle(fontSize: 12, color: p.muted)),
                DvButton('Create an account', app.busy ? null : () {
                  app.setSignupMsg('');
                  app.go(Screen.signup);
                }, kind: 'link', height: 28),
              ]),
            ]),
          ),
        ),
      ),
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
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: SizedBox(
          width: 440,
          child: Panel(
            padding: 26,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Image.asset('assets/deskview.png', width: 48, height: 48),
                const SizedBox(width: 12),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Create your account', style: displayStyle(34, color: p.text)),
                  Text('Sign up to add this laptop to your account', style: TextStyle(fontSize: 12, color: p.muted)),
                ]),
              ]),
              const FieldLabel('Full name'),
              TextField(controller: name, autofocus: true, onSubmitted: (_) => _submit()),
              const FieldLabel('Email'),
              TextField(controller: email, onSubmitted: (_) => _submit()),
              const FieldLabel('Password'),
              DvField(controller: password, reveal: true, onSubmit: _submit, onChanged: (_) => setState(() {})),
              const SizedBox(height: 8),
              Row(children: [
                for (var i = 0; i < 4; i++)
                  Container(width: 36, height: 6, margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(color: i < score ? color : p.line, borderRadius: BorderRadius.circular(3))),
                const SizedBox(width: 6),
                Text(label.isEmpty ? 'Use at least $minPassword characters' : label, style: TextStyle(fontSize: 12, color: label.isEmpty ? p.muted : color)),
              ]),
              const FieldLabel('Date of birth'),
              Row(children: [
                _drop<int>('Day', day, [for (var d = 1; d <= 31; d++) d], (v) => setState(() => day = v), 80),
                const SizedBox(width: 8),
                _drop<int>('Month', month, [for (var m = 1; m <= 12; m++) m], (v) => setState(() => month = v), 150, label: (m) => months[m - 1]),
                const SizedBox(width: 8),
                _drop<int>('Year', year, [for (var y = DateTime.now().year; y >= 1900; y--) y], (v) => setState(() => year = v), 100),
              ]),
              const SizedBox(height: 22),
              SizedBox(width: double.infinity, child: DvButton('Create account', app.busy ? null : _submit, kind: 'primary', height: 44)),
              const SizedBox(height: 8),
              Center(child: Text(app.signupMsg, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: app.signupMsgError ? p.bad : p.muted))),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('Already have an account?', style: TextStyle(fontSize: 12, color: p.muted)),
                DvButton('Sign in', () => app.go(Screen.login), kind: 'link', height: 28),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _drop<T>(String hint, T? value, List<T> items, ValueChanged<T?> onChanged, double width, {String Function(T)? label}) {
    return SizedBox(
      width: width,
      child: DropdownButtonFormField<T>(
        value: value, isExpanded: true, hint: Text(hint), menuMaxHeight: 320,
        items: [for (final i in items) DropdownMenuItem(value: i, child: Text(label != null ? label(i) : '$i'))],
        onChanged: onChanged,
      ),
    );
  }
}
