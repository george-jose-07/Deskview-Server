import 'dart:async';
import 'ui/extras.dart' show undoBar;
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:path/path.dart' as p;
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'core/app_core.dart';
import 'core/theme.dart';
import 'services/alert_engine.dart' show alertMetrics, alertNames;
import 'services/file_share.dart';
import 'services/firebase_service.dart';
import 'services/live_monitor.dart';
import 'services/server.dart';
import 'services/toast.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
final GlobalKey<ScaffoldMessengerState> messengerKey = GlobalKey<ScaffoldMessengerState>();

enum Screen { splash, login, signup, main }

/// Pages of the side panel.
enum NavPage { home, permission, network, profile, settings, about }

class AppState extends ChangeNotifier with TrayListener, WindowListener {
  AppState({required this.canAutostart});
  final bool canAutostart;
  bool get devBuild => !kReleaseMode; // running from `flutter run`, not the packaged DeskView.exe
  final ServerRunner runner = ServerRunner();

  Screen screen = Screen.splash; // first screen while the saved login is checked
  NavPage page = NavPage.home;
  AppUser? user;
  List<DeviceInfo> devices = [];
  bool devicesLoaded = false;
  bool busy = false;
  bool accessCache = false;
  String? selectedDevice;
  String loginMsg = 'Checking the saved login...';
  bool loginMsgError = false;
  String signupMsg = '';
  bool signupMsgError = false;
  bool viewOnly = false, viewLocked = false, autostart = false;
  int settingsTab = 0; // which tab Settings opens on (0 Theme, 1 General, 2 Alerts, 3 Data, 4 Activity)
  String displayName = '';
  bool nameLoaded = false;
  List<String> folders = [];
  String settingsProfileMsg = '', settingsPasswordMsg = '';
  bool settingsProfileErr = false, settingsPasswordErr = false;
  Profile? profile;
  bool profileLoading = false;

  final DateTime _started = DateTime.now();
  int _registerFailures = 0;
  double _viewPauseUntil = 0;
  bool _hintShown = false;
  StreamSubscription<List<DeviceInfo>>? _devSub;
  StreamSubscription<bool>? _removedSub;
  bool _mayCreateDevice = false; // true only between a typed sign-in and registration
  bool _signingOut = false;
  bool? _lastTrayRunning;
  double _tipAt = 0;

  // ---------- startup ----------
  Future<void> init({required bool startHidden}) async {
    runner.addListener(_runnerChanged);
    runner.onLiveChanged = _liveChanged;
    runner.onApprove = askToAllow;
    windowManager.addListener(this);
    trayManager.addListener(this);
    folders = loadSharedFolders();
    // watching starts with the app, not with the window: history, alerts and the tray tooltip need it
    LiveMonitor.instance.addListener(_monitorChanged);
    LiveMonitor.instance.start(visible: !startHidden);
    if (canAutostart) {
      launchAtStartup.setup(appName: 'DeskView', appPath: Platform.resolvedExecutable, args: ['--hidden']);
      try {
        autostart = await launchAtStartup.isEnabled();
      } catch (_) {}
    }
    await _initTray();
    unawaited(tryRestore(startHidden: startHidden));
  }

  void _runnerChanged() {
    _updateTray();
    notifyListeners();
  }

  void _liveChanged() {
    // while a change is being saved, don't read the old value back
    if (runner.running && runner.live.accessReady.isCompleted && nowSec() > _viewPauseUntil) {
      viewOnly = runner.live.viewOnly;
      viewLocked = runner.live.viewOnlyLocked;
    }
    notifyListeners();
  }

  // ---------- helpers ----------
  bool get access {
    if (runner.running && runner.live.accessReady.isCompleted) accessCache = runner.live.accessGranted;
    return accessCache;
  }

  void toast(String text, [String kind = 'info']) {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    final pal = ctx.pal;
    final c = switch (kind) { 'good' => pal.good, 'bad' => pal.bad, 'warn' => pal.warn, _ => pal.accent };
    messengerKey.currentState?.clearSnackBars();
    messengerKey.currentState?.showSnackBar(SnackBar(
      duration: const Duration(milliseconds: 2800),
      width: 380,
      content: Row(children: [
        Container(width: 4, height: 22, color: c),
        const SizedBox(width: 12),
        Expanded(child: Text(text)),
      ]),
    ));
  }

  Future<bool> confirm(String message) async {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return false;
    return await showDialog<bool>(
      context: ctx,
      builder: (c) => AlertDialog(
        title: const Text('DeskView'),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('No')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Yes')),
        ],
      ),
    ) ??
        false;
  }

  void info(String message) {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    showDialog<void>(
      context: ctx,
      builder: (c) => AlertDialog(
        title: const Text('DeskView'),
        content: Text(message),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
  }

  void _setBusy(bool v) {
    busy = v;
    notifyListeners();
  }

  void go(Screen s) {
    screen = s;
    notifyListeners();
  }

  void setLoginMsg(String t, {bool error = false}) {
    loginMsg = t;
    loginMsgError = error;
    notifyListeners();
  }

  void setSignupMsg(String t, {bool error = false}) {
    signupMsg = t;
    signupMsgError = error;
    notifyListeners();
  }

  /// Keeps the splash screen up long enough to be seen.
  Future<void> _splashHold() async {
    final left = const Duration(milliseconds: 1800) - DateTime.now().difference(_started);
    if (!left.isNegative) await Future.delayed(left);
  }

  // ---------- sign in / up / out ----------
  Future<void> tryRestore({bool startHidden = false}) async {
    if (user != null) return;
    try {
      final fb = await FirebaseAuth.instance.authStateChanges().first.timeout(
          const Duration(seconds: 4), onTimeout: () => FirebaseAuth.instance.currentUser);
      if (fb == null) {
        await _splashHold();
        screen = Screen.login;
        setLoginMsg('');
        if (startHidden) showWindow(); // nobody is signed in: the user has to see this
        return;
      }
      await fb.getIdToken(true); // rejected here when the password changed or the account was removed
      await _splashHold();
      await enterMain(AppUser(email: fb.email ?? '', uid: fb.uid, name: fb.displayName ?? ''));
    } on FirebaseAuthException catch (e) {
      if (e.code == 'network-request-failed') {
        dlog('Could not restore the saved login: ${e.code}');
        setLoginMsg('Waiting for the internet...');
        Timer(const Duration(seconds: 10), () => tryRestore());
      } else {
        await FirebaseAuth.instance.signOut();
        screen = Screen.login;
        setLoginMsg('');
        showWindow();
      }
    } catch (e) {
      dlog('Could not restore the saved login: $e');
      setLoginMsg('Waiting for the internet...');
      Timer(const Duration(seconds: 10), () => tryRestore());
    }
  }

  Future<void> signIn(String email, String password) async {
    if (email.isEmpty || password.isEmpty) {
      setLoginMsg('Enter your email and password.', error: true);
      return;
    }
    setLoginMsg('Signing in...');
    _setBusy(true);
    try {
      final u = await FirebaseService.signIn(email, password);
      _setBusy(false);
      await enterMain(u, freshLogin: true);
    } catch (e) {
      _setBusy(false);
      setLoginMsg(e.toString(), error: true);
    }
  }

  Future<void> signUp(String name, String email, String password, DateTime dob) async {
    setSignupMsg('Creating your account...');
    _setBusy(true);
    try {
      final u = await FirebaseService.createAccount(name: name, email: email, password: password, dob: dob);
      _setBusy(false);
      setSignupMsg('');
      await enterMain(u, freshLogin: true);
    } catch (e) {
      _setBusy(false);
      setSignupMsg(e.toString(), error: true);
    }
  }

  Future<void> enterMain(AppUser u, {bool freshLogin = false}) async {
    user = u;
    _mayCreateDevice = freshLogin;
    screen = Screen.main;
    page = NavPage.home;
    notifyListeners();
    dlog('Signed in as ${u.email}');
    unawaited(FirebaseService.loadProfile(u.uid).then((pf) {
      if (user == null) return;
      user!.name = pf.name;
      notifyListeners();
    }).catchError((_) {}));
    _subscribeDevices(u.uid);
    await _register();
  }

  Future<void> _register() async {
    final u = user;
    if (u == null) return;
    _setBusy(true);
    try {
      final granted = await FirebaseService.registerDevice(u, allowCreate: _mayCreateDevice);
      _setBusy(false);
      if (user != u) return; // signed out while we were waiting
      _registerFailures = 0;
      _mayCreateDevice = false;
      _watchRemoval(u.uid);
      accessCache = granted;
      if (granted) {
        dlog('Remote access is already ON - starting the server');
        runner.start();
      } else {
        dlog("Remote access is OFF. Press 'Grant access' to turn it on.");
      }
    } on DeviceRemoved {
      _setBusy(false);
      if (user == u) await _signOutRemoved();
    } catch (e) {
      _setBusy(false);
      if (user != u) return;
      _registerFailures++;
      final wait = (30 * (1 << (_registerFailures - 1))).clamp(30, 600).toInt();
      dlog('Could not reach Firebase: $e. Trying again in $wait seconds...');
      Timer(Duration(seconds: wait), _register);
    }
  }

  /// Signs out as soon as this laptop is deleted from the phone, another laptop or Firebase.
  void _watchRemoval(String uid) {
    _removedSub?.cancel();
    _removedSub = FirebaseService.onAccountStream(uid).listen((onAccount) {
      if (!onAccount) unawaited(_signOutRemoved());
    }, onError: (e) => dlog('Removal listener: $e'));
  }

  Future<void> _signOutRemoved() => signOut('This laptop was deleted from your account.');

  Future<void> signOut([String message = '', bool error = false]) async {
    if (_signingOut || user == null) return;
    _signingOut = true;
    await _removedSub?.cancel();
    _removedSub = null;
    await runner.stop();
    await FirebaseAuth.instance.signOut();
    await _devSub?.cancel();
    user = null;
    devices = [];
    accessCache = false;
    nameLoaded = false;
    devicesLoaded = false;
    dlog('Signed out');
    _signingOut = false;
    screen = Screen.login;
    setLoginMsg(message, error: error);
    showWindow();
  }

  Future<void> confirmSignOut() async {
    if (await confirm('Sign out of DeskView on this laptop?\n\nRemote access stops until you sign in again.')) {
      await signOut();
    }
  }

  // ---------- devices ----------
  void _subscribeDevices(String uid) {
    _devSub?.cancel();
    _devSub = FirebaseService.devicesStream(uid).listen((list) {
      devices = list;
      devicesLoaded = true;
      for (final d in list) {
        if (d.id != FirebaseService.deviceId) continue;
        if (nowSec() > _viewPauseUntil) {
          viewOnly = d.viewOnly;
          viewLocked = d.viewOnlyLocked;
        }
        if (!nameLoaded) {
          displayName = d.name; // first time only, so what you type is never overwritten
          nameLoaded = true;
        }
      }
      notifyListeners();
    }, onError: (e) {
      devicesLoaded = true;
      dlog('Could not load your devices: $e');
      notifyListeners();
    });
  }

  void setProfileMsg(String text, {bool error = false}) {
    settingsProfileMsg = text;
    settingsProfileErr = error;
    notifyListeners();
  }

  void selectDevice(String id) {
    selectedDevice = id;
    notifyListeners();
  }

  void refreshDevices() {
    final u = user;
    if (u != null) _subscribeDevices(u.uid);
  }

  final Set<String> pendingDelete = {};

  /// Hides the device now and deletes it after 5 seconds unless Undo is pressed.
  void deleteWithUndo(String id) {
    if (!pendingDelete.add(id)) return;
    notifyListeners();
    final owner = user?.uid;
    final timer = Timer(const Duration(seconds: 5), () async {
      if (user?.uid == owner) await _delete(id);
      pendingDelete.remove(id);
      notifyListeners();
    });
    undoBar('Device deleted', () {
      timer.cancel();
      pendingDelete.remove(id);
      notifyListeners();
    });
  }

  Future<void> _delete(String id) async {
    final u = user;
    if (u == null) return;
    final mine = id == FirebaseService.deviceId;
    try {
      if (mine) {
        await _removedSub?.cancel(); // we sign out ourselves below
        await runner.stop(); // before deleting, so nothing is written afterwards
      }
      await FirebaseService.removeDevice(id, u.uid);
      dlog('Device deleted from your account');
      if (mine) {
        await _signOutRemoved();
      }
    } catch (e) {
      if (mine) _watchRemoval(u.uid);
      dlog('Could not delete the device: $e');
      toast('Could not delete the device', 'bad');
    }
  }

  // ---------- connection approval ----------
  Future<bool> _asking = Future.value(false);

  /// "Allow this phone?" No answer within 25 seconds counts as no.
  /// Questions are asked one at a time, so one answer never covers another phone.
  Future<bool> askToAllow(String phone) =>
      _asking = _asking.then((_) => _ask(phone), onError: (_) => _ask(phone));

  Future<bool> _ask(String phone) async {
    await showWindow();
    unawaited(showToast('DeskView', '$phone wants to connect'));
    final ctx = navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return false;
    BuildContext? dialog;
    final timer = Timer(const Duration(seconds: 25), () {
      final d = dialog;
      if (d != null && d.mounted) Navigator.of(d).pop(false);
    });
    final answer = await showDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      builder: (c) {
        dialog = c;
        return AlertDialog(
          title: const Text('Allow this phone?'),
          content: Text('$phone wants to connect to this laptop.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Decline')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Allow')),
          ],
        );
      },
    );
    timer.cancel();
    return answer ?? false;
  }

  // ---------- grant / revoke / server ----------
  Future<void> grant() async {
    _setBusy(true);
    try {
      await FirebaseService.setAccess(true);
      accessCache = true;
      dlog('Access granted from this laptop');
      toast('Remote access is on', 'good');
      runner.start();
    } catch (e) {
      dlog('Could not grant access: $e');
      toast('Could not turn remote access on', 'bad');
    }
    _setBusy(false);
  }

  Future<void> revoke() async {
    _setBusy(true);
    unawaited(runner.stop());
    try {
      await FirebaseService.setAccess(false);
      accessCache = false;
      dlog('Access revoked');
      toast('Remote access is off');
    } catch (e) {
      dlog('Could not revoke access: $e');
      toast('Could not turn remote access off', 'bad');
    }
    _setBusy(false);
  }

  void toggleServer() {
    if (runner.running) {
      unawaited(runner.stop());
    } else if (access) {
      runner.start();
    } else {
      info("Press 'Grant access' first.");
    }
  }

  // ---------- settings ----------
  Future<void> saveViewOptions({bool? viewOnlyValue, bool? lockedValue}) async {
    if (viewOnlyValue != null) viewOnly = viewOnlyValue;
    if (lockedValue != null) viewLocked = lockedValue;
    _viewPauseUntil = nowSec() + 3; // let the write land before reading the live value back
    notifyListeners();
    try {
      await FirebaseService.setViewOptions(viewOnly, viewLocked);
      dlog('View-only settings saved');
      toast('View-only settings saved', 'good');
    } catch (e) {
      _viewPauseUntil = 0;
      dlog('Could not save the view-only setting: $e');
    }
  }

  Future<void> saveName(String name) async {
    try {
      await FirebaseService.setDisplayName(name);
      displayName = name;
      dlog('Name saved. Your phone will show it in the device list');
      toast('Name saved', 'good');
    } catch (e) {
      dlog('Could not save the name: $e');
    }
  }

  void navigate(NavPage next) {
    if (screen == Screen.main && page == next) return;
    screen = Screen.main;
    page = next;
    if (next == NavPage.profile) unawaited(_loadProfile());
    notifyListeners();
  }

  /// Opens Settings on a tab. (The tab is only read when the page opens.)
  void openSettings({int tab = 0}) {
    settingsTab = tab;
    navigate(NavPage.settings);
  }

  Future<void> _loadProfile() async {
    final u = user;
    if (u == null) return;
    settingsProfileMsg = settingsPasswordMsg = '';
    profile = Profile(u.name, null);
    profileLoading = true;
    try {
      profile = await FirebaseService.loadProfile(u.uid);
    } catch (e) {
      settingsProfileMsg = 'Could not load your details: $e';
      settingsProfileErr = true;
    }
    profileLoading = false;
    notifyListeners();
  }

  Future<void> saveProfile(String name, DateTime dob) async {
    final u = user;
    if (u == null) return;
    _setBusy(true);
    settingsProfileMsg = 'Saving...';
    settingsProfileErr = false;
    try {
      await FirebaseService.saveProfile(u.uid, u.email, name, dob);
      settingsProfileMsg = 'Details saved.';
      dlog('Account details saved');
      u.name = name;
      toast('Details saved', 'good');
    } catch (e) {
      settingsProfileMsg = 'Could not save: $e';
      settingsProfileErr = true;
    }
    _setBusy(false);
  }

  Future<void> sendReset() async {
    final u = user;
    if (u == null) return;
    if (!await confirm('Send a password reset email to ${u.email}?')) return;
    _setBusy(true);
    settingsPasswordMsg = 'Sending...';
    settingsPasswordErr = false;
    try {
      await FirebaseService.sendPasswordReset(u.email);
      settingsPasswordMsg = "We sent a link to ${u.email}. Open it to choose a new password (check your spam folder if you can't find it).";
    } catch (e) {
      settingsPasswordMsg = e.toString();
      settingsPasswordErr = true;
    }
    _setBusy(false);
  }

  Future<void> setAutostart(bool wanted) async {
    try {
      wanted ? await launchAtStartup.enable() : await launchAtStartup.disable();
      autostart = await launchAtStartup.isEnabled();
      dlog(autostart
          ? 'DeskView will start hidden in the tray when you sign in to Windows'
          : 'DeskView will no longer start with Windows');
    } catch (e) {
      dlog('Could not change the startup setting: $e');
      toast('Could not change the startup setting', 'bad');
    }
    notifyListeners();
  }

  /// Changes one or more settings, saves them and refreshes the screen.
  void changePrefs(VoidCallback change) {
    change();
    Prefs.save();
    notifyListeners();
  }

  Future<void> testNotification() async {
    final ok = await LiveMonitor.instance.sendTestNotification();
    toast(ok ? 'Notification sent' : "Windows didn't accept the notification", ok ? 'good' : 'bad');
  }

  void setMode(String mode) {
    if (mode == Prefs.mode) return;
    Prefs.mode = mode;
    Prefs.save();
    notifyListeners();
  }

  void setAccent(String accent) {
    if (accent == Prefs.accent) return;
    Prefs.accent = accent;
    Prefs.save();
    notifyListeners();
  }

  void setReduceMotion(bool v) {
    Prefs.reduceMotion = v;
    Prefs.save();
    notifyListeners();
  }

  // ---------- shared folders ----------
  Future<void> addFolder() async {
    final path = await FilePicker.getDirectoryPath(dialogTitle: 'Choose a folder to share with your phone');
    if (path == null) return;
    final n = p.normalize(path);
    if (folders.contains(n)) return;
    folders = [...folders, n];
    saveSharedFolders(folders);
    dlog('Shared folder added: $n');
    toast('Folder shared', 'good');
    notifyListeners();
  }

  void removeFolder(String path) {
    folders = folders.where((f) => f != path).toList();
    saveSharedFolders(folders);
    dlog('Shared folder removed: $path');
    toast('Folder removed');
    notifyListeners();
  }

  Future<void> openFolder(String path) async {
    try {
      await Process.run('explorer', [path]);
    } catch (e) {
      toast('Could not open the folder: $e', 'bad');
    }
  }

  // ---------- tray + window ----------
  Future<void> _initTray() async {
    await trayManager.setIcon('assets/deskview_off.ico');
    await trayManager.setToolTip('DeskView - Stopped');
    await trayManager.setContextMenu(Menu(items: [
      MenuItem(key: 'open', label: 'Open DeskView'),
      MenuItem.separator(),
      MenuItem(key: 'quit', label: 'Quit'),
    ]));
  }

  void _updateTray() {
    if (_lastTrayRunning != runner.running) {
      _lastTrayRunning = runner.running;
      trayManager.setIcon(runner.running ? 'assets/deskview.ico' : 'assets/deskview_off.ico');
    }
    _tipAt = nowSec();
    trayManager.setToolTip(_trayTip());
  }

  /// "DeskView - Running", then the live numbers, then which readings are over their limit.
  String _trayTip() {
    final m = LiveMonitor.instance;
    final lines = ['DeskView - ${runner.status}'];
    if (m.ready) {
      lines.add('CPU ${m.cpu.round()}%   Memory ${m.ram.round()}%${m.hasGpu ? '   GPU ${m.gpu.round()}%' : ''}');
      if (m.alerting.isNotEmpty) lines.add('Above limit: ${[for (final k in alertMetrics) if (m.alerting.contains(k)) alertNames[k]].join(', ')}');
    }
    return lines.join('\n');
  }

  // the monitor ticks every second or every five seconds; the tray tooltip only needs to follow slowly
  void _monitorChanged() {
    if (nowSec() - _tipAt >= 5) _updateTray();
  }

  Future<void> showWindow() async {
    LiveMonitor.instance.setWindowVisible(true);
    await windowManager.show();
    await windowManager.focus();
    refreshDevices();
  }

  @override
  void onTrayIconMouseDown() => showWindow();
  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();
  @override
  void onTrayMenuItemClick(MenuItem item) {
    if (item.key == 'open') showWindow();
    if (item.key == 'quit') quit();
  }

  @override
  void onWindowMinimize() => LiveMonitor.instance.setWindowVisible(false);
  @override
  void onWindowRestore() => LiveMonitor.instance.setWindowVisible(true);

  @override
  void onWindowClose() async {
    LiveMonitor.instance.setWindowVisible(false);
    await windowManager.hide();
    if (!_hintShown) {
      _hintShown = true;
      dlog('Still running in the system tray. Right-click the tray icon (it may be under the ^ arrow) to open or quit.');
    }
  }

  /// Quits for real: lets the server mark this laptop offline first.
  Future<void> quit() async {
    dlog('Quitting...');
    try {
      await runner.stop().timeout(const Duration(seconds: 4));
    } catch (_) {}
    if (user != null) {
      await FirebaseService.setOnline(false).timeout(const Duration(seconds: 4), onTimeout: () {});
    }
    try {
      await trayManager.destroy();
    } catch (_) {}
    exit(0);
  }
}