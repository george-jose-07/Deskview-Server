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

const _items = <(NavPage, IconData, String)>[
  (NavPage.home, Icons.space_dashboard_rounded, 'Home'),
  (NavPage.permission, Icons.verified_user_rounded, 'Device permission'),
  (NavPage.network, Icons.network_check_rounded, 'Network'),
  (NavPage.profile, Icons.person_rounded, 'Profile'),
  (NavPage.settings, Icons.settings_rounded, 'Settings'),
  (NavPage.about, Icons.info_rounded, 'About'),
];

/// The signed-in app: a side panel on the left and the chosen page on the right.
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
    return LayoutBuilder(builder: (context, c) {
      final compact = c.maxWidth < 860; // icons only on a narrow window
      return Row(children: [
        _Sidebar(app, compact),
        Expanded(
          child: AnimatedSwitcher(
            duration: motion(180),
            child: KeyedSubtree(key: ValueKey(app.page), child: _page()),
          ),
        ),
      ]);
    });
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar(this.app, this.compact);
  final AppState app;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final u = app.user;
    final name = (u?.name.trim().isNotEmpty ?? false) ? u!.name : (u?.email.split('@').first ?? '');
    final shown = name.length <= 20 ? name : '${name.substring(0, 19)}…';
    final access = app.access;

    return Container(
      width: compact ? 76 : 240,
      padding: EdgeInsets.fromLTRB(compact ? 10 : 14, 16, compact ? 10 : 14, 14),
      decoration: BoxDecoration(color: p.panel, border: Border(right: BorderSide(color: p.line))),
      child: Column(children: [
        // name on the left, app icon in the top right corner
        Row(mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
          if (!compact) Expanded(child: Text('DeskView', style: displayStyle(30, color: p.text))),
          Image.asset('assets/deskview.png', width: 36, height: 36),
        ]),
        const SizedBox(height: 20),
        for (var i = 0; i < _items.length; i++)
          _NavItem(icon: _items[i].$2, label: _items[i].$3, compact: compact, selected: app.page == _items[i].$1, onTap: () => app.navigate(_items[i].$1))
              .enterFromLeft(delay: 80 + 50 * i),
        const Spacer(),
        Tooltip(
          message: access ? 'Remote access is on' : 'Remote access is off',
          child: Row(mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: access ? p.good : p.muted)),
            if (!compact) ...[
              const SizedBox(width: 8),
              Text(access ? 'Remote access on' : 'Remote access off', style: TextStyle(fontSize: 12, color: p.muted)),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        InkWell(
          onTap: () => app.navigate(NavPage.profile),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
              Avatar(name),
              if (!compact) ...[
                const SizedBox(width: 10),
                Expanded(child: Text(shown, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold))),
              ],
            ]),
          ),
        ),
        const SizedBox(height: 8),
        if (compact)
          IconButton(tooltip: 'Quit', onPressed: app.quit, icon: Icon(Icons.power_settings_new_rounded, color: p.muted))
        else
          SizedBox(width: double.infinity, child: DvButton('Quit', app.quit, kind: 'ghost', height: 34)),
      ]),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.icon, required this.label, required this.compact, required this.selected, required this.onTap});
  final IconData icon;
  final String label;
  final bool compact, selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final item = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: motion(180), height: 44,
        padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 12),
        decoration: BoxDecoration(color: selected ? p.accentSoft : Colors.transparent, borderRadius: BorderRadius.circular(10)),
        child: Row(mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
          Icon(icon, size: 22, color: selected ? p.accent : p.muted),
          if (!compact) ...[
            const SizedBox(width: 12),
            Expanded(
              child: Text(label, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: selected ? p.text : p.muted, fontWeight: selected ? FontWeight.bold : FontWeight.w500)),
            ),
          ],
        ]),
      ),
    );
    return Padding(padding: const EdgeInsets.only(bottom: 4), child: compact ? Tooltip(message: label, child: item) : item);
  }
}
