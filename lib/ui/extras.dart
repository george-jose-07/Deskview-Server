import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import '../services/firebase_service.dart';

/// True while the splash icon is flying to the side panel.
final logoFlying = ValueNotifier(false);

/// Covers the app with an offline page while Firebase cannot be reached.
class OfflineGate extends StatefulWidget {
  const OfflineGate({super.key, required this.child});
  final Widget child;
  @override
  State<OfflineGate> createState() => _OfflineGateState();
}

class _OfflineGateState extends State<OfflineGate> {
  bool offline = false, checking = false;
  double turns = 0;
  late final Timer timer = Timer.periodic(const Duration(seconds: 8), (_) => check());

  @override
  void initState() {
    super.initState();
    timer;
    check();
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  Future<void> check() async {
    if (checking) return;
    setState(() => checking = true);
    var ok = true;
    try {
      (await Socket.connect('firestore.googleapis.com', 443, timeout: const Duration(seconds: 4))).destroy();
    } catch (_) {
      ok = false;
    }
    if (mounted) setState(() { offline = !ok; checking = false; });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Stack(fit: StackFit.expand, children: [
      ExcludeFocus(excluding: offline, child: widget.child),
      AnimatedSwitcher(
        duration: motion(300),
        child: !offline ? const SizedBox.shrink() : Material(
          color: Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 1),
          child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.wifi_off_rounded, size: 64, color: p.muted),
            const SizedBox(height: 16),
            Text("You're offline", style: displayStyle(40, color: p.text)),
            const SizedBox(height: 8),
            Text('Check your internet connection, then try again.', style: TextStyle(color: p.muted)),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: checking ? null : () { setState(() => turns++); check(); },
              icon: AnimatedRotation(turns: turns, duration: motion(700), curve: Curves.easeInOutCubic, child: const Icon(Icons.refresh_rounded)),
              label: const Text('Retry'),
            ),
          ])),
        ),
      ),
    ]);
  }
}

/// Opens Edit name / Delete device, growing out of the button that was pressed.
Future<void> deviceMenu(BuildContext button, AppState app, String id, String name) async {
  final box = button.findRenderObject()! as RenderBox;
  final at = box.localToGlobal(box.size.bottomRight(Offset.zero));
  final size = MediaQuery.sizeOf(button);
  final up = at.dy > size.height - 130;
  final choice = await showGeneralDialog<String>(
    context: button, barrierDismissible: true, barrierLabel: 'Close menu', barrierColor: Colors.transparent,
    transitionDuration: motion(180),
    transitionBuilder: (_, a, __, child) {
      final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
      return FadeTransition(opacity: c, child: ScaleTransition(
        scale: Tween<double>(begin: 0.85, end: 1).animate(c),
        alignment: Alignment(2 * at.dx / size.width - 1, 2 * at.dy / size.height - 1),
        child: child));
    },
    pageBuilder: (ctx, _, __) => Stack(children: [
      Positioned(
        right: size.width - at.dx, width: 190,
        top: up ? null : at.dy, bottom: up ? size.height - at.dy + box.size.height : null,
        child: Material(elevation: 8, borderRadius: BorderRadius.circular(12), clipBehavior: Clip.antiAlias,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(leading: const Icon(Icons.edit_rounded), title: const Text('Edit name'), onTap: () => Navigator.pop(ctx, 'edit')),
            ListTile(leading: const Icon(Icons.delete_outline_rounded), title: const Text('Delete device'), onTap: () => Navigator.pop(ctx, 'delete')),
          ])),
      ),
    ]),
  );
  if (!button.mounted || choice == null) return;
  if (choice == 'edit') {
    var next = name;
    final ok = await showDialog<bool>(context: button, builder: (ctx) => AlertDialog(
      title: const Text('Edit device name'),
      content: TextFormField(initialValue: name, autofocus: true, maxLength: 40,
        onChanged: (v) => next = v, onFieldSubmitted: (_) => Navigator.pop(ctx, true)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save name')),
      ],
    ));
    if (ok != true || next.trim().isEmpty || next.trim() == name) return;
    Future<void> save(String v) async {
      try {
        await FirebaseService.renameDevice(id, v);
      } catch (e) {
        dlog('Could not rename the device: $e');
        app.toast('Could not rename the device', 'bad');
        rethrow;
      }
    }
    try {
      await save(next.trim());
      undoBar('Name saved', () => save(name));
    } catch (_) {}
  } else {
    final mine = id == FirebaseService.deviceId;
    final ok = await showDialog<bool>(context: button, builder: (ctx) => AlertDialog(
      title: Text('Delete $name?'),
      content: Text(mine
          ? 'This laptop is removed from your account, remote access stops and you are signed out.'
          : 'The device and its data are removed from your account.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        HoldButton('Hold to delete', () => Navigator.pop(ctx, true)),
      ],
    ));
    if (ok == true) app.deleteWithUndo(id);
  }
}

void undoBar(String text, VoidCallback undo) {
  final m = messengerKey.currentState;
  if (m == null) return;
  m.hideCurrentSnackBar();
  final bar = m.showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 5),
      action: SnackBarAction(label: 'Undo', onPressed: undo)));
  final t = Timer(const Duration(seconds: 5), bar.close);
  bar.closed.then((_) => t.cancel());
}

/// Fills while held (mouse, touch, Space or Enter) and fires when full.
class HoldButton extends StatefulWidget {
  const HoldButton(this.label, this.onDone, {super.key});
  final String label;
  final VoidCallback onDone;
  @override
  State<HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<HoldButton> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))
    ..addStatusListener((s) { if (s == AnimationStatus.completed) widget.onDone(); });
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void hold(bool down) {
    if (c.isCompleted) return;
    down ? c.forward() : c.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final bad = context.pal.bad;
    return Focus(
      onKeyEvent: (_, e) {
        final k = e.logicalKey.keyLabel;
        if (k != ' ' && k != 'Enter') return KeyEventResult.ignored;
        hold(e is! KeyUpEvent);
        return KeyEventResult.handled;
      },
      child: Builder(builder: (context) => GestureDetector(
        onTapDown: (_) => hold(true), onTapUp: (_) => hold(false), onTapCancel: () => hold(false),
        child: AnimatedBuilder(animation: c, builder: (_, __) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: bad, width: Focus.of(context).hasFocus ? 2 : 1),
            gradient: LinearGradient(colors: [bad.withValues(alpha: 0.35), Colors.transparent], stops: [c.value, c.value]),
          ),
          child: Text(widget.label, style: TextStyle(color: bad, fontWeight: FontWeight.w700)),
        )),
      )),
    );
  }
}
