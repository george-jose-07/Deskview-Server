import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import 'about_page.dart';
import 'bento.dart' show Surface;
import 'extras.dart';
import 'home_page.dart';
import 'motion.dart';
import 'network_page.dart';
import 'permission_page.dart';
import 'profile_page.dart';
import 'settings_page.dart';
import 'widgets.dart';

class _Entry {
  const _Entry.item(this.page, this.icon, this.label) : divider = false;
  const _Entry.divider() : page = null, icon = null, label = '', divider = true;
  final NavPage? page;
  final IconData? icon;
  final String label;
  final bool divider;
}

// Profile is not listed here: it opens from the name at the bottom of the side panel.
const _entries = <_Entry>[
  _Entry.item(NavPage.home, Icons.space_dashboard_rounded, 'Home'),
  _Entry.item(NavPage.network, Icons.network_check_rounded, 'Network'),
  _Entry.divider(),
  _Entry.item(NavPage.permission, Icons.verified_user_rounded, 'Device permission'),
  _Entry.divider(),
  _Entry.item(NavPage.settings, Icons.settings_rounded, 'Settings'),
  _Entry.item(NavPage.about, Icons.info_rounded, 'About'),
];

const _digits = [LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5];

const _itemH = 44.0, _itemGap = 4.0, _dividerH = 17.0;
const _wideCard = 236.0, _slimCard = 72.0; // the side panel is inset, so the page gets a 12 px margin around it
const _wideBreak = 980.0; // below this window width the panel is always slim

/// The signed-in app: a side panel on the left and the chosen page next to it.
/// The panel is part of the layout (it does not slide over the page), so nothing moves when the mouse crosses it.
/// On a wide window it shows names; on a narrow one, or when collapsed, only icons.
class AppShell extends StatefulWidget {
  const AppShell(this.app, {super.key});
  final AppState app;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  bool _collapsed = false; // the person's choice, used on wide windows only

  AppState get app => widget.app;

  Widget _page() => switch (app.page) {
    NavPage.home => HomePage(app),
    NavPage.permission => PermissionPage(app),
    NavPage.network => NetworkPage(app),
    NavPage.profile => ProfilePage(app),
    NavPage.settings => SettingsPage(app),
    NavPage.about => AboutPage(app),
  };

  @override
  Widget build(BuildContext context) {
    final nav = [for (final e in _entries) if (!e.divider) e.page!];
    return CallbackShortcuts(
      bindings: {
        for (var i = 0; i < nav.length && i < _digits.length; i++) SingleActivator(_digits[i], control: true): () => app.navigate(nav[i]),
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(builder: (context, box) {
          final canToggle = box.maxWidth >= _wideBreak;
          final slim = !canToggle || _collapsed;
          return Row(children: [
            _Sidebar(app, slim: slim, onToggle: canToggle ? () => setState(() => _collapsed = !_collapsed) : null),
            Expanded(
              child: AnimatedSwitcher(
                duration: motion(360),
                switchInCurve: Curves.easeOutCubic, switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(begin: const Offset(0, 0.025), end: Offset.zero).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(key: ValueKey(app.page), child: RepaintBoundary(child: _page())),
              ),
            ),
          ]);
        }),
      ),
    );
  }
}

class _Sidebar extends StatefulWidget {
  const _Sidebar(this.app, {required this.slim, required this.onToggle});
  final AppState app;
  final bool slim;
  final VoidCallback? onToggle;
  @override
  State<_Sidebar> createState() => _SidebarState();
}

/// One controller drives the whole move: the panel's width and the labels' fade come from the same clock,
/// so they can never drift apart. Labels fade out in the first part of a collapse and in during the last
/// part of an expand, so text is never squeezed while the panel is still narrow.
class _SidebarState extends State<_Sidebar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: motion(340), value: widget.slim ? 0 : 1);
  late final Animation<double> _width = CurvedAnimation(parent: _c, curve: Curves.easeInOutCubic);
  late final Animation<double> _labels = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.5, 1, curve: Curves.easeOut),
    reverseCurve: const Interval(0.7, 1, curve: Curves.easeIn),
  );

  @override
  void didUpdateWidget(_Sidebar old) {
    super.didUpdateWidget(old);
    if (old.slim != widget.slim) {
      _c.duration = motion(340);
      widget.slim ? _c.reverse() : _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app, slim = widget.slim, onToggle = widget.onToggle;
    final p = context.pal;
    final u = app.user;
    final name = (u?.name.trim().isNotEmpty ?? false) ? u!.name : (u?.email.split('@').first ?? '');
    final access = app.access;

    // where the sliding highlight sits for the page that is open (none while Profile is open)
    double y = 0;
    double? highlight;
    final rows = <Widget>[];
    for (final e in _entries) {
      if (e.divider) {
        rows.add(Divider(height: _dividerH, thickness: 1, indent: 8, endIndent: 8, color: p.line));
        y += _dividerH;
        continue;
      }
      if (e.page == app.page) highlight = y;
      rows.add(Padding(
        padding: const EdgeInsets.only(bottom: _itemGap),
        child: _NavRow(
          icon: e.icon!, label: e.label, slim: slim, selected: e.page == app.page,
          shortcut: 'Ctrl+${_entries.where((x) => !x.divider).toList().indexOf(e) + 1}',
          onTap: () => app.navigate(e.page!),
        ),
      ));
      y += _itemH + _itemGap;
    }

    final panel = RepaintBoundary(
      child: Surface(
        color: p.panel, radius: 22,
        shadow: Prefs.glass ? const [] : [BoxShadow(color: Color(p.dark ? 0x59000000 : 0x14000000), blurRadius: 24, offset: const Offset(0, 8))],
        child: ClipRRect(
          borderRadius: BorderRadius.circular(21),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
            // short windows scroll instead of overflowing
            child: LayoutBuilder(builder: (context, box) => ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: IntrinsicHeight(
                    child: Column(children: [
                      SizedBox(
                        height: 48,
                        child: _Clip(Row(children: [
                          SizedBox(width: 52, child: Center(child: ValueListenableBuilder<bool>(valueListenable: logoFlying, builder: (_, flying, __) => Opacity(opacity: flying ? 0 : 1, child: const Image(image: AssetImage('assets/deskview.png'), width: 34, height: 34))))),
                          Expanded(child: _Reveal(Text('DeskView', style: displayStyle(30, color: p.text)))),
                        ])),
                      ),
                      const SizedBox(height: 14),
                      Stack(fit: StackFit.passthrough, children: [
                        AnimatedPositioned(
                          duration: motion(460), curve: const Cubic(0.34, 1.3, 0.5, 1),
                          top: highlight ?? 0, left: 0, right: 0, height: _itemH,
                          child: AnimatedOpacity(
                            duration: motion(200), opacity: highlight == null ? 0 : 1,
                            child: Container(
                              decoration: BoxDecoration(
                                color: p.accentSoft, borderRadius: BorderRadius.circular(Dv.radiusInner),
                                border: Border.all(color: p.tint(p.accent, 0.45)),
                              ),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Container(width: 3, height: 20, margin: const EdgeInsets.only(left: 1), decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(2))),
                              ),
                            ),
                          ),
                        ),
                        Column(children: rows),
                      ]),
                      const Spacer(),
                      if (onToggle != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: _itemGap),
                          child: _NavRow(
                            icon: slim ? Icons.keyboard_double_arrow_right_rounded : Icons.keyboard_double_arrow_left_rounded,
                            label: slim ? 'Expand panel' : 'Collapse panel', slim: slim, selected: false, onTap: onToggle!,
                          ),
                        ),
                      _StatusRow(access: access, running: app.runner.running, slim: slim, onTap: () => app.navigate(NavPage.permission)),
                      const SizedBox(height: _itemGap),
                      // your name and picture: opens the profile page
                      _NavRow(
                        leading: Avatar(name, size: 34), icon: Icons.person_rounded,
                        label: name.isEmpty ? 'Profile' : name, sub: u?.email, slim: slim,
                        selected: app.page == NavPage.profile, height: 54, onTap: () => app.navigate(NavPage.profile),
                      ),
                      const SizedBox(height: _itemGap),
                      _NavRow(icon: Icons.power_settings_new_rounded, label: 'Quit DeskView', slim: slim, selected: false, onTap: app.quit),
                    ]),
                  ),
                ),
              ),
            )),
          ),
        ),
      ),
    );

    // only the width is rebuilt on each frame; the panel itself is built once and reused
    return _Expand(
      labels: _labels,
      child: AnimatedBuilder(
        animation: _width,
        child: panel,
        builder: (context, child) => SizedBox(
          width: _slimCard + (_wideCard - _slimCard) * _width.value + 12,
          child: Padding(padding: const EdgeInsets.fromLTRB(12, 12, 0, 12), child: child),
        ),
      ),
    );
  }
}

/// Hands the labels' fade animation down to every row of the side panel.
class _Expand extends InheritedWidget {
  const _Expand({required this.labels, required super.child});
  final Animation<double> labels;
  static Animation<double> of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_Expand>()!.labels;
  @override
  bool updateShouldNotify(_Expand old) => labels != old.labels;
}

/// Lays a row out at full width and cuts it off at the real width, so a row never overflows
/// while the side panel is still sliding between its slim and wide sizes.
class _Clip extends StatelessWidget {
  const _Clip(this.child);
  final Widget child;
  @override
  Widget build(BuildContext context) => ClipRect(
    child: OverflowBox(alignment: Alignment.centerLeft, minWidth: 0, maxWidth: _wideCard, child: child),
  );
}

/// Fades its child in (and eases it a few pixels in from the left) with the side panel's label animation.
/// The child sits in whatever width is left of the icon, so while the panel is still moving it is simply
/// cut off rather than overflowing.
class _Reveal extends StatelessWidget {
  const _Reveal(this.child);
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final a = _Expand.of(context);
    return ClipRect(
      child: FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(-0.06, 0), end: Offset.zero).animate(a),
          child: Align(
            alignment: Alignment.centerLeft,
            child: DefaultTextStyle.merge(maxLines: 1, softWrap: false, overflow: TextOverflow.clip, child: child),
          ),
        ),
      ),
    );
  }
}

/// One row of the side panel: a fixed icon slot, then the name once the panel is wide.
class _NavRow extends StatelessWidget {
  const _NavRow({
    this.icon, this.leading, required this.label, this.sub, required this.slim, required this.selected, required this.onTap,
    this.height = _itemH, this.shortcut,
  });
  final IconData? icon;
  final Widget? leading;
  final String label;
  final String? sub, shortcut;
  final bool slim, selected;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final color = selected ? p.accent : p.muted;
    final row = Semantics(
      button: true, selected: selected, label: label, excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Dv.radiusInner),
          hoverColor: p.hover.withValues(alpha: 0.7),
          child: SizedBox(
            height: height,
            child: _Clip(Row(children: [
              SizedBox(
                width: 52,
                child: Center(
                  child: leading ??
                      TweenAnimationBuilder<Color?>(
                        tween: ColorTween(end: color), duration: motion(220),
                        builder: (_, c, __) => AnimatedScale(
                          scale: selected ? 1.15 : 1, duration: motion(300), curve: Curves.easeOutBack,
                          child: AnimatedSwitcher(
                            duration: motion(260),
                            transitionBuilder: (w, a) => RotationTransition(turns: Tween<double>(begin: 0.75, end: 1).animate(a), child: FadeTransition(opacity: a, child: w)),
                            child: Icon(icon, key: ValueKey(icon), size: 22, color: c),
                          ),
                        ),
                      ),
                ),
              ),
              Expanded(
                child: _Reveal(Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label, style: TextStyle(color: selected || leading != null ? p.text : p.muted, fontWeight: selected || leading != null ? FontWeight.w700 : FontWeight.w500)),
                    if (sub != null) Text(sub!, style: TextStyle(fontSize: 11, color: p.muted)),
                  ]),
                ),
              ),
            ])),
          ),
        ),
      ),
    );
    return slim || shortcut != null ? Tooltip(message: slim ? label : '$label ($shortcut)', child: row) : row;
  }
}

/// Remote access at a glance: a beacon that pulses while access is on. Click it to open Device permission.
class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.access, required this.running, required this.slim, required this.onTap});
  final bool access, running, slim;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final label = access ? 'Remote access on' : 'Remote access off';
    return Tooltip(
      message: label,
      child: Semantics(
        button: true, label: label, excludeSemantics: true,
        child: AnimatedContainer(
          duration: motion(260),
          height: 52,
          decoration: BoxDecoration(color: p.tint(access ? p.good : p.muted, 0.1), borderRadius: BorderRadius.circular(Dv.radiusInner)),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(Dv.radiusInner),
              child: _Clip(Row(children: [
                SizedBox(width: 52, child: Center(child: Beacon(active: access && running, color: access ? p.good : p.muted, size: 9))),
                Expanded(
                  child: _Reveal(Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                      Text(running ? 'Server running' : 'Server stopped', style: TextStyle(fontSize: 11, color: p.muted)),
                    ]),
                  ),
                ),
              ])),
            ),
          ),
        ),
      ),
    );
  }
}
