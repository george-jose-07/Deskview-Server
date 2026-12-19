import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/app_core.dart';
import '../core/theme.dart';
import 'about_page.dart';
import 'fx.dart';
import 'home_page.dart';
import 'network_page.dart';
import 'permission_page.dart';
import 'profile_page.dart';
import 'settings_page.dart';
import 'widgets.dart';

// Profile is not listed here: it opens from the name at the bottom of the side panel.
const _items = <(NavPage, IconData, String)>[
  (NavPage.home, Icons.space_dashboard_rounded, 'Home'),
  (NavPage.permission, Icons.verified_user_rounded, 'Device permission'),
  (NavPage.network, Icons.network_check_rounded, 'Network'),
  (NavPage.settings, Icons.settings_rounded, 'Settings'),
  (NavPage.about, Icons.info_rounded, 'About'),
];

const _border = 1.0; // the line on the panel's right edge
const _railWidth = 72.0 + _border; // slim: icons only (the border sits inside the width)
const _openWidth = 240.0 + _border; // while the mouse is over it
const _slot = 48.0; // the icon column. Icons stay exactly where they are while the panel opens and closes.

/// The signed-in app: a slim side panel on the left and the chosen page on the right.
/// The panel opens over the page while the mouse is on it, so the page never has to re-lay itself out.
class AppShell extends StatelessWidget {
  const AppShell(this.app, {super.key});
  final AppState app;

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
    return Stack(children: [
      Positioned.fill(
        left: _railWidth,
        child: AnimatedSwitcher(
          duration: motion(180),
          child: KeyedSubtree(key: ValueKey(app.page), child: _page()),
        ),
      ),
      Positioned(left: 0, top: 0, bottom: 0, child: _Sidebar(app)),
    ]);
  }
}

class _Sidebar extends StatefulWidget {
  const _Sidebar(this.app);
  final AppState app;
  @override
  State<_Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<_Sidebar> {
  bool open = false;

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final p = context.pal;
    final u = app.user;
    final name = (u?.name.trim().isNotEmpty ?? false) ? u!.name : (u?.email.split('@').first ?? '');
    final shown = name.length <= 20 ? name : '${name.substring(0, 19)}…';
    final access = app.access;

    return MouseRegion(
      onEnter: (_) => setState(() => open = true),
      onExit: (_) => setState(() => open = false),
      child: AnimatedContainer(
        duration: motion(200), curve: Curves.easeOutCubic,
        width: open ? _openWidth : _railWidth,
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: p.line)),
          boxShadow: open ? [BoxShadow(color: Color(p.dark ? 0x80000000 : 0x1F000000), blurRadius: 28, offset: const Offset(8, 0))] : const [],
        ),
        // a Material, so hover and press ripples show on top of the panel colour
        child: Material(
          color: p.panel,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
            // short windows scroll instead of overflowing
            child: LayoutBuilder(builder: (context, box) => ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: IntrinsicHeight(
                    child: Column(children: [
                      SizedBox(
                        height: 44,
                        child: Row(children: [
                          const SizedBox(width: _slot, child: Center(child: Image(image: AssetImage('assets/deskview.png'), width: 36, height: 36))),
                          Expanded(child: _Reveal(open, Text('DeskView', style: displayStyle(30, color: p.text)))),
                        ]),
                      ),
                      const SizedBox(height: 16),
                      for (var i = 0; i < _items.length; i++)
                        _RailRow(
                          leading: Icon(_items[i].$2, size: 22, color: app.page == _items[i].$1 ? p.accent : p.muted),
                          label: _items[i].$3, open: open, selected: app.page == _items[i].$1,
                          onTap: () => app.navigate(_items[i].$1),
                        ).enterFromLeft(delay: 80 + 50 * i),
                      const Spacer(),
                      SizedBox(
                        height: 28,
                        child: Row(children: [
                          SizedBox(
                            width: _slot,
                            child: Center(
                              child: AnimatedContainer(
                                duration: motion(240), width: 10, height: 10,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle, color: access ? p.good : p.muted,
                                  boxShadow: access ? [BoxShadow(color: p.good.withValues(alpha: 0.45), blurRadius: 6)] : const [],
                                ),
                              ),
                            ),
                          ),
                          Expanded(child: _Reveal(open, Text(access ? 'Remote access on' : 'Remote access off', style: TextStyle(fontSize: 12, color: p.muted)))),
                        ]),
                      ),
                      const SizedBox(height: 8),
                      // your name and picture: opens the profile page
                      _RailRow(
                        leading: Avatar(name, size: 34),
                        label: shown, open: open, selected: app.page == NavPage.profile, bold: true, height: 50,
                        onTap: () => app.navigate(NavPage.profile),
                      ),
                      const SizedBox(height: 4),
                      _RailRow(
                        leading: Icon(Icons.power_settings_new_rounded, size: 22, color: p.muted),
                        label: 'Quit', open: open, selected: false, onTap: app.quit,
                      ),
                    ]),
                  ),
                ),
              ),
            )),
          ),
        ),
      ),
    );
  }
}

/// Fades its child in while the panel is open. The child sits in whatever width is left of the icon,
/// so while the panel is still sliding it is simply cut off rather than overflowing.
class _Reveal extends StatelessWidget {
  const _Reveal(this.open, this.child);
  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedOpacity(
      duration: motion(open ? 220 : 90), curve: Curves.easeOut,
      opacity: open ? 1 : 0,
      child: Align(
        alignment: Alignment.centerLeft,
        child: DefaultTextStyle.merge(maxLines: 1, softWrap: false, overflow: TextOverflow.clip, child: child),
      ),
    ),
  );
}

/// One row of the side panel: a fixed icon slot, then the name once the panel is open.
class _RailRow extends StatelessWidget {
  const _RailRow({
    required this.leading, required this.label, required this.open, required this.selected, required this.onTap,
    this.bold = false, this.height = 44,
  });
  final Widget leading;
  final String label;
  final bool open, selected, bold;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(
        button: true, selected: selected, label: label, excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          hoverColor: p.hover,
          child: AnimatedContainer(
            duration: motion(180), height: height,
            decoration: BoxDecoration(color: selected ? p.accentSoft : Colors.transparent, borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              SizedBox(width: _slot, child: Center(child: leading)),
              Expanded(
                child: _Reveal(
                  open,
                  Text(label, style: TextStyle(
                    color: selected || bold ? p.text : p.muted,
                    fontWeight: selected || bold ? FontWeight.bold : FontWeight.w500,
                  )),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
