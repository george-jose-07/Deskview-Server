import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/theme.dart';
import '../services/device_details.dart';
import '../services/firebase_service.dart';
import 'bento.dart';
import 'controls.dart';
import 'page_frame.dart';
import 'widgets.dart';

const appVersion = '1.0.0';

typedef _Rows = List<(String, String)>;

class _Section {
  _Section(this.icon, this.title, this.rows);
  final IconData icon;
  final String title;
  final _Rows rows;
}

/// What this computer is: system, processor, graphics, memory, storage, board and BIOS.
class AboutPage extends StatefulWidget {
  const AboutPage(this.app, {super.key});
  final AppState app;
  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  Map<String, dynamic>? data;
  String? error;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool fresh = false}) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final d = await getDeviceDetails(fresh: fresh);
      if (!mounted) return;
      setState(() {
        data = d;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e.toString();
        loading = false;
      });
    }
  }

  // ---------- turning the details into rows ----------

  String _gb(num v) => v == v.roundToDouble() ? '${v.round()} GB' : '${v.toStringAsFixed(1)} GB';

  void _add(_Rows rows, String label, Object? v) {
    final t = (v ?? '').toString().trim();
    if (t.isNotEmpty) rows.add((label, t));
  }

  String _join(Iterable<Object?> parts, [String sep = ' ']) =>
      parts.where((e) => e != null && e.toString().trim().isNotEmpty).map((e) => e.toString().trim()).join(sep);

  String _cache(num kb) => kb >= 1024 ? '${(kb / 1024).toStringAsFixed(kb % 1024 == 0 ? 0 : 1)} MB' : '$kb KB';

  List<_Section> _sections(Map<String, dynamic> d) {
    final out = <_Section>[];

    final sys = (d['system'] as Map?) ?? {};
    final r = <(String, String)>[];
    _add(r, 'Computer', _join([sys['maker'], sys['model']]));
    _add(r, 'Windows', sys['os']);
    _add(r, 'Version', _join([sys['os_version'], if (sys['os_build'] != null) '(build ${sys['os_build']})']));
    _add(r, 'Type', _join([sys['os_arch'], sys['type']], ' · '));
    _add(r, 'Installed on', sys['installed']);
    out.add(_Section(Icons.laptop_windows_rounded, 'System', r));

    final cpu = d['cpu'] as Map?;
    if (cpu != null) {
      final c = <(String, String)>[];
      _add(c, 'Processor', cpu['name']);
      _add(c, 'Maker', cpu['maker']);
      _add(c, 'Cores', _join(['${cpu['cores']} cores', '${cpu['threads']} threads'], ', '));
      if (cpu['max_mhz'] is num) _add(c, 'Max speed', '${((cpu['max_mhz'] as num) / 1000).toStringAsFixed(2)} GHz');
      _add(c, 'Cache', _join([if (cpu['l2_kb'] is num) 'L2 ${_cache(cpu['l2_kb'] as num)}', if (cpu['l3_kb'] is num) 'L3 ${_cache(cpu['l3_kb'] as num)}'], ', '));
      _add(c, 'Socket', cpu['socket']);
      _add(c, 'Architecture', cpu['arch']);
      if (cpu['virtualization'] is bool) _add(c, 'Virtualization', (cpu['virtualization'] as bool) ? 'Enabled' : 'Disabled');
      out.add(_Section(Icons.memory_rounded, 'Processor', c));
    }

    final gpus = (d['gpus'] as List?) ?? const [];
    for (var i = 0; i < gpus.length; i++) {
      final g = gpus[i] as Map;
      final rows = <(String, String)>[];
      _add(rows, 'Graphics card', g['name']);
      if (g['vram_gb'] is num) {
        _add(rows, 'Video memory', _gb(g['vram_gb'] as num));
      } else if (g['vram_approx'] == true) {
        _add(rows, 'Video memory', '4 GB or more');
      }
      _add(rows, 'Driver', _join([g['driver'], if (g['driver_date'] != null) '(${g['driver_date']})']));
      _add(rows, 'Display', g['resolution']);
      out.add(_Section(Icons.developer_board_rounded, gpus.length > 1 ? 'Graphics ${i + 1}' : 'Graphics', rows));
    }

    final ram = (d['ram'] as Map?) ?? {};
    final sticks = (ram['sticks'] as List?) ?? const [];
    final m = <(String, String)>[];
    if (ram['total_gb'] is num) _add(m, 'Installed', _gb(ram['total_gb'] as num));
    _add(m, 'Type', _join([ram['type'], if (ram['mhz'] != null) '${ram['mhz']} MHz']));
    if (ram['slots'] != null) _add(m, 'Slots', '${sticks.length} of ${ram['slots']} used');
    for (var i = 0; i < sticks.length; i++) {
      final s = sticks[i] as Map;
      _add(m, s['slot']?.toString() ?? 'Module ${i + 1}',
          _join([if (s['gb'] != null) '${s['gb']} GB', s['type'], if (s['mhz'] != null) '${s['mhz']} MHz', s['form'], s['maker'], s['part']]));
    }
    out.add(_Section(Icons.sd_storage_rounded, 'Memory', m));

    final disks = (d['disks'] as List?) ?? const [];
    final s = <(String, String)>[];
    for (final disk in disks.cast<Map>()) {
      _add(s, '${disk['name']}', _join([if (disk['size_gb'] != null) '${disk['size_gb']} GB', disk['kind'], disk['health']], ' · '));
    }
    out.add(_Section(Icons.storage_rounded, 'Storage', s));

    final board = (d['board'] as Map?) ?? {}, bios = (d['bios'] as Map?) ?? {};
    final b = <(String, String)>[];
    _add(b, 'Motherboard', _join([board['maker'], board['product']]));
    _add(b, 'BIOS', _join([bios['maker'], bios['version']]));
    _add(b, 'BIOS date', bios['date']);
    out.add(_Section(Icons.developer_mode_rounded, 'Motherboard and BIOS', b));

    for (final x in (d['net'] as List?) ?? const []) {
      final w = <(String, String)>[];
      _add(w, 'Adapter', x['name']);
      _add(w, 'Status', x['status']);
      _add(w, 'Link speed', x['link']);
      _add(w, 'MAC address', x['mac']);
      _add(w, 'IP address', x['ip']);
      _add(w, 'Driver', x['driver']);
      final wireless = x['type'] == 'Wi-Fi';
      out.add(_Section(wireless ? Icons.wifi_rounded : Icons.settings_ethernet_rounded, '${x['type']}', w));
    }

    final bt = <(String, String)>[];
    for (final x in (d['bt'] as List?) ?? const []) {
      _add(bt, x['adapter'] == true ? 'Adapter' : 'Paired device', _join([x['name'], '(${x['status']})']));
    }
    if (bt.isNotEmpty) out.add(_Section(Icons.bluetooth_rounded, 'Bluetooth', bt));

    return out;
  }

  _Section _appSection() {
    final app = widget.app;
    final r = <(String, String)>[];
    _add(r, 'DeskView version', appVersion);
    _add(r, 'Name on your phone', app.displayName);
    _add(r, 'Device ID', FirebaseService.deviceId);
    _add(r, 'Signed in as', app.user?.email);
    return _Section(Icons.info_rounded, 'DeskView', r);
  }

  String _asText(List<_Section> sections) {
    final b = StringBuffer();
    for (final s in sections) {
      b.writeln(s.title.toUpperCase());
      for (final (label, value) in s.rows) {
        b.writeln('  $label: $value');
      }
      b.writeln();
    }
    return b.toString().trimRight();
  }

  // ---------- screen ----------

  @override
  Widget build(BuildContext context) {
    final d = data;
    final sections = d == null ? const <_Section>[] : [..._sections(d), _appSection()];
    return PageFrame(
      title: 'About',
      subtitle: 'Details of this computer.',
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        DvButton('Rescan', loading ? null : () => _load(fresh: true), size: DvSize.sm, icon: Icons.refresh_rounded),
        const SizedBox(width: 8),
        DvButton('Copy details', d == null ? null : () {
          Clipboard.setData(ClipboardData(text: _asText(sections)));
          widget.app.toast('Details copied', 'good');
        }, kind: 'primary', size: DvSize.sm, icon: Icons.copy_rounded),
      ]),
      child: _body(context, d, sections),
    );
  }

  /// Rough height of a section's rows: one 32 px line each, more for long values that wrap.
  double _rowsHeight(_Section s) {
    var h = 0.0;
    for (final (_, value) in s.rows) {
      h += 32.0 * (value.length / 38).ceil().clamp(1, 4);
    }
    return h;
  }

  Widget _body(BuildContext context, Map<String, dynamic>? d, List<_Section> sections) {
    final p = context.pal;
    if (d == null && loading) {
      return Bento([
        const BentoTile(Tile(child: Skeleton(double.infinity, double.infinity, radius: 12)), w: 12, rows: 1),
        for (var i = 0; i < 4; i++)
          BentoTile(
            Tile(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Skeleton(120, 14),
                const SizedBox(height: 14),
                for (var j = 0; j < 4; j++) Padding(padding: const EdgeInsets.only(bottom: 10), child: Skeleton(220.0 - j * 30, 11)),
              ]),
            ),
            w: 6, m: 6,
          ),
      ]);
    }
    if (d == null) {
      return Bento([
        BentoTile(
          Tile(
            child: EmptyNote('Could not read the details of this computer', error ?? '', icon: Icons.error_outline_rounded,
                action: DvButton('Try again', () => _load(fresh: true), kind: 'primary', size: DvSize.sm)),
          ),
          w: 12,
        ),
      ]);
    }

    final sys = (d['system'] as Map?) ?? {};
    final cpu = d['cpu'] as Map?;
    final gpus = (d['gpus'] as List?) ?? const [];
    final ram = (d['ram'] as Map?) ?? {};
    final shown = [for (final s in sections) if (s.rows.isNotEmpty) s];

    final tiles = <BentoTile>[
      BentoTile(
        Tile(
          child: Row(children: [
            Container(
              width: 64, height: 64,
              decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(18)),
              child: Icon(Icons.laptop_windows_rounded, size: 34, color: p.accent),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_join([sys['maker'], sys['model']]).isEmpty ? 'This computer' : _join([sys['maker'], sys['model']]),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
                const SizedBox(height: 2),
                Text('${sys['os'] ?? 'Windows'}${d['read_at'] != null ? '  ·  read at ${d['read_at']}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 22,
                  child: ClipRect(
                    child: Row(children: [
                      if (cpu != null) Flexible(flex: 3, child: DvChip('${cpu['name']}', kind: 'accent', small: true)),
                      if (ram['total_gb'] is num) ...[const SizedBox(width: 8), DvChip('${_gb(ram['total_gb'] as num)} memory', small: true)],
                      if (gpus.isNotEmpty) ...[const SizedBox(width: 8), Flexible(flex: 3, child: DvChip('${(gpus.first as Map)['name']}', small: true))],
                    ]),
                  ),
                ),
              ]),
            ),
          ]),
        ),
        w: 12, rows: 1,
      ),
    ];
    // Each card is as tall as its rows; the next one goes into the shorter column.
    Widget card(_Section s) => Padding(
          padding: const EdgeInsets.only(top: Dv.gap),
          child: Tile(
            wrap: true, icon: s.icon, title: s.title,
            child: Column(children: [for (final (label, value) in s.rows) InfoRow.text(label, value)]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Bento(tiles),
      LayoutBuilder(builder: (context, box) {
        if (box.maxWidth < 560) return Column(children: [for (final s in shown) card(s)]);
        final cols = [<Widget>[], <Widget>[]];
        final heights = [0.0, 0.0];
        for (final s in shown) {
          final c = heights[0] <= heights[1] ? 0 : 1;
          cols[c].add(card(s));
          heights[c] += _rowsHeight(s) + 70;
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(children: cols[0])),
          const SizedBox(width: Dv.gap),
          Expanded(child: Column(children: cols[1])),
        ]);
      }),
    ]);
  }
}
