// Read-only network tools: Wi-Fi details, connection check, nearby networks, devices on
// the LAN, speed test and the outage / data-use recorder. Same behaviour as webrtc_server.py.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../core/app_core.dart';
import 'system_stats.dart';

const internetTestIp = '1.1.1.1';

String _hhmm() {
  final n = DateTime.now();
  return '${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}';
}

class FriendlyError implements Exception {
  FriendlyError(this.message);
  final String message;
  @override
  String toString() => message;
}

final Set<String> _busyOps = {};
Future<T> runExclusive<T>(String name, Future<T> Function() fn) async {
  if (_busyOps.contains(name)) throw FriendlyError('That check is already running');
  _busyOps.add(name);
  try {
    return await fn();
  } finally {
    _busyOps.remove(name);
  }
}

double? _number(String? text) {
  final m = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(text ?? '');
  return m == null ? null : double.parse(m.group(0)!);
}

bool _isIpv4(String s) => RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(s);

// ---------- adapters (address, router, DNS) ----------

const _networkScript = r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'SilentlyContinue'
$rows = @(Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } | ForEach-Object {
  @{ alias = [string]$_.InterfaceAlias
     ipv4 = [string]($_.IPv4Address | Select-Object -First 1).IPAddress
     prefix = [int]($_.IPv4Address | Select-Object -First 1).PrefixLength
     gateway = [string]($_.IPv4DefaultGateway | Select-Object -First 1).NextHop
     dns = @($_.DNSServer | Where-Object { $_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses }) } })
ConvertTo-Json -InputObject @{ rows = $rows } -Depth 5 -Compress
''';

double _netAt = 0;
List<Map<String, dynamic>>? _netRows;

Future<List<Map<String, dynamic>>> networkConfig() async {
  if (_netRows != null && nowSec() - _netAt < 60) return _netRows!;
  var rows = <Map<String, dynamic>>[];
  try {
    final raw = await powerShellJson(_networkScript);
    rows = [for (final r in asList(raw?['rows'])) Map<String, dynamic>.from(r as Map)];
  } catch (_) {}
  _netRows = rows;
  _netAt = nowSec();
  return rows;
}

// ---------- Wi-Fi connection ----------

Future<Map<String, dynamic>> readWifiConnection() async {
  final raw = await runCommand('netsh', ['wlan', 'show', 'interfaces'], timeout: const Duration(seconds: 15));
  final fields = <String, String>{};
  for (final line in const LineSplitter().convert(raw)) {
    final i = line.indexOf(':');
    if (i < 0) continue;
    fields.putIfAbsent(line.substring(0, i).trim(), () => line.substring(i + 1).trim());
  }
  final connected = (fields['SSID'] ?? '').isNotEmpty && (fields['State'] ?? '').toLowerCase() == 'connected';
  final rows = await networkConfig();
  Map<String, dynamic>? row;
  for (final r in rows) {
    if (r['alias'] == fields['Name']) row = r;
  }
  row ??= rows.isNotEmpty ? rows.first : null;
  T? whenConnected<T>(T? v) => connected ? v : null;
  final channel = _number(fields['Channel']);
  return {
    'connected': connected,
    'ssid': whenConnected(fields['SSID']),
    'bssid': whenConnected(fields['AP BSSID'] ?? fields['BSSID']),
    'radio': whenConnected(fields['Radio type']),
    'band': whenConnected(fields['Band']),
    'channel': (connected && channel != null) ? channel.toInt() : null,
    'signal_percent': whenConnected(_number(fields['Signal'])),
    'rssi_dbm': whenConnected(_number(fields['Rssi'])),
    'rx_mbps': whenConnected(_number(fields['Receive rate (Mbps)'])),
    'tx_mbps': whenConnected(_number(fields['Transmit rate (Mbps)'])),
    'auth': whenConnected(fields['Authentication']),
    'cipher': whenConnected(fields['Cipher']),
    'adapter': fields['Description'],
    'local_ip': (row?['ipv4'] as String?)?.isEmpty ?? true ? null : row!['ipv4'],
    'router_ip': (row?['gateway'] as String?)?.isEmpty ?? true ? null : row!['gateway'],
    'dns': row == null ? <String>[] : [for (final v in asList(row['dns'])) if (_isIpv4(v.toString())) v.toString()],
  };
}

// ---------- connection quality (about 10 seconds of test pings + DNS timing) ----------

Future<Map<String, dynamic>> pingStats(String ip, {int count = 8}) async {
  final out = await runCommand('ping', ['-n', '$count', '-w', '1000', ip], timeout: Duration(seconds: count * 2 + 10));
  final times = <int>[];
  for (final line in const LineSplitter().convert(out)) {
    if (!line.toUpperCase().contains('TTL')) continue;
    final m = RegExp(r'[=<]\s*(\d+)\s*ms', caseSensitive: false).firstMatch(line);
    if (m != null) times.add(int.parse(m.group(1)!));
  }
  final received = times.length;
  var jitter = 0.0;
  if (received > 1) {
    var sum = 0;
    for (var i = 1; i < times.length; i++) {
      sum += (times[i - 1] - times[i]).abs();
    }
    jitter = sum / (received - 1);
  }
  return {
    'ip': ip, 'sent': count, 'received': received,
    'loss_pct': ((count - received) / count * 100).round(),
    'avg_ms': received > 0 ? round1(times.reduce((a, b) => a + b) / received) : null,
    'min_ms': received > 0 ? times.reduce(math.min) : null,
    'max_ms': received > 0 ? times.reduce(math.max) : null,
    'jitter_ms': round1(jitter),
  };
}

Future<double> _dnsTimeMs(String server, {String name = 'example.com'}) async {
  final id = math.Random().nextInt(65536);
  final b = BytesBuilder();
  b.add([id >> 8, id & 255, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0]);
  for (final label in name.split('.')) {
    b.addByte(label.length);
    b.add(label.codeUnits);
  }
  b.add([0, 0, 1, 0, 1]); // type A, class IN
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  final done = Completer<double>();
  final sw = Stopwatch()..start();
  socket.listen((e) {
    if (e == RawSocketEvent.read) {
      final d = socket.receive();
      if (d != null && d.data.length >= 12 && ((d.data[0] << 8) | d.data[1]) == id && !done.isCompleted) {
        done.complete(sw.elapsedMicroseconds / 1000);
      }
    }
  });
  socket.send(b.toBytes(), InternetAddress(server), 53);
  try {
    return await done.future.timeout(const Duration(seconds: 2));
  } finally {
    socket.close();
  }
}

Future<Map<String, dynamic>> _dnsCheck(String server) async {
  final times = <double>[];
  for (var i = 0; i < 3; i++) {
    try {
      times.add(await _dnsTimeMs(server));
    } catch (_) {}
  }
  times.sort();
  return {'server': server, 'ms': times.isEmpty ? null : round1(times[times.length ~/ 2])};
}

Map<String, dynamic> _verdict(Map info, Map? router, Map internet, List dns) {
  final messages = <String>[];
  var level = 'good';
  const order = {'good': 0, 'warn': 1, 'bad': 2};
  void note(String lv, String text) {
    messages.add(text);
    if (order[lv]! > order[level]!) level = lv;
  }

  final signal = info['signal_percent'] as double?;
  if (signal != null && signal < 40) {
    note('warn', 'The Wi-Fi signal is weak (${signal.round()}%). Moving closer to the router should help.');
  }
  if (router == null) {
    note('warn', 'No router address was found, so the router could not be tested.');
  } else if (router['received'] == 0) {
    note('bad', 'The router did not answer any test pings. The laptop may be disconnected from the network.');
  } else if ((router['loss_pct'] as int) >= 15 || ((router['avg_ms'] as num?) ?? 0) > 100) {
    note('bad', 'The connection to your router is poor (${router['loss_pct']}% lost, ${router['avg_ms']} ms).');
  } else if ((router['loss_pct'] as int) >= 3 || ((router['avg_ms'] as num?) ?? 0) > 30 || (router['jitter_ms'] as num) > 20) {
    note('warn',
        'The connection to your router is a little unstable (${router['loss_pct']}% lost, ${router['avg_ms']} ms, jitter ${router['jitter_ms']} ms).');
  }
  final routerOk = router != null && (router['received'] as int) > 0;
  if (internet['received'] == 0) {
    note('bad', routerOk
        ? 'The router answers but the internet does not. The problem is beyond your router, probably with your internet provider.'
        : 'The internet test pings did not get through.');
  } else if ((internet['loss_pct'] as int) >= 5 || ((internet['avg_ms'] as num?) ?? 0) > 150) {
    note('warn', 'The internet connection is slow or unstable (${internet['loss_pct']}% lost, ${internet['avg_ms']} ms).');
  }
  if (dns.any((d) => d['ms'] == null || (d['ms'] as num) > 200)) {
    note('warn', 'A DNS server answers slowly or not at all, which makes websites slow to start loading.');
  }
  if (messages.isEmpty) {
    messages.add('Everything looks healthy: the Wi-Fi, the router, the internet and DNS all responded well.');
  }
  return {'level': level, 'messages': messages};
}

bool _qualityBusy = false;

Future<Map<String, dynamic>> checkConnectionQuality() async {
  if (_qualityBusy) throw FriendlyError('A check is already running');
  _qualityBusy = true;
  try {
    final info = await readWifiConnection();
    final routerIp = info['router_ip'] as String?;
    var dnsServers = (info['dns'] as List).cast<String>().take(2).toList();
    if (dnsServers.isEmpty) dnsServers = [internetTestIp];
    final results = await Future.wait<Object?>([
      pingStats(internetTestIp),
      if (routerIp != null) pingStats(routerIp) else Future.value(null),
      for (final s in dnsServers) _dnsCheck(s),
    ]);
    final internet = results[0] as Map<String, dynamic>;
    final router = results[1] as Map<String, dynamic>?;
    final dns = [for (final r in results.skip(2)) r as Map<String, dynamic>];
    return {
      'router': router, 'internet': internet, 'internet_ip': internetTestIp, 'dns': dns,
      'verdict': _verdict(info, router, internet, dns), 'read_at': _hhmm(),
    };
  } finally {
    _qualityBusy = false;
  }
}

// ---------- nearby Wi-Fi networks ----------

(List<Map<String, dynamic>>, List<Map<String, dynamic>>) parseNetworks(String text) {
  final networks = <Map<String, dynamic>>[];
  Map<String, dynamic>? current, ap;
  for (final line in const LineSplitter().convert(text)) {
    final s = line.trim();
    if (s.isEmpty) continue;
    var m = RegExp(r'^SSID\s+\d+\s*:\s*(.*)$').firstMatch(s);
    if (m != null) {
      final name = m.group(1)!.trim();
      current = {'ssid': name.isEmpty ? '(hidden network)' : name, 'auth': null, 'aps': <Map<String, dynamic>>[]};
      networks.add(current);
      ap = null;
      continue;
    }
    if (current == null) continue;
    m = RegExp(r'^BSSID\s+\d+\s*:\s*(.+)$').firstMatch(s);
    if (m != null) {
      ap = {'bssid': m.group(1)!.trim().toLowerCase(), 'signal': null, 'radio': null, 'band': null, 'channel': null};
      (current['aps'] as List).add(ap);
      continue;
    }
    final i = s.indexOf(':');
    if (i < 0) continue;
    final key = s.substring(0, i).trim(), value = s.substring(i + 1).trim();
    if (ap != null) {
      if (key == 'Signal') {
        ap['signal'] = (_number(value) ?? 0).toInt();
      } else if (key == 'Radio type') {
        ap['radio'] = value;
      } else if (key == 'Band') {
        ap['band'] = value;
      } else if (key == 'Channel') {
        final c = (_number(value) ?? 0).toInt();
        ap['channel'] = c == 0 ? null : c;
      }
    } else if (key == 'Authentication') {
      current['auth'] = value;
    }
  }
  final flat = <Map<String, dynamic>>[], result = <Map<String, dynamic>>[];
  for (final n in networks) {
    final aps = n['aps'] as List<Map<String, dynamic>>;
    final good = aps.where((a) => a['signal'] != null).toList();
    for (final a in good) {
      if (a['band'] == null && a['channel'] != null) a['band'] = (a['channel'] as int) <= 14 ? '2.4 GHz' : '5 GHz';
      flat.add({'bssid': a['bssid'], 'band': a['band'], 'channel': a['channel'], 'signal': a['signal']});
    }
    if (good.isEmpty) continue;
    final best = good.reduce((a, b) => (a['signal'] as int) >= (b['signal'] as int) ? a : b);
    result.add({
      'ssid': n['ssid'], 'signal': best['signal'], 'band': best['band'], 'channel': best['channel'],
      'radio': best['radio'], 'auth': n['auth'], 'aps': aps.length,
    });
  }
  result.sort((a, b) => (b['signal'] as int).compareTo(a['signal'] as int));
  return (result, flat);
}

Map<String, dynamic>? channelAdvice(String? band, int? channel, List<Map<String, dynamic>> aps, String ownBssid) {
  if (band == null || channel == null) return null;
  final others = aps.where((a) => a['band'] == band && a['channel'] != null && a['bssid'] != ownBssid).toList();
  final is24 = band.startsWith('2.4');
  List<int> candidates;
  int Function(int) load;
  if (is24) {
    candidates = [1, 6, 11];
    load = (ch) => others.where((a) => ((a['channel'] as int) - ch).abs() <= 4).fold(0, (s, a) => s + (a['signal'] as int));
  } else if (band.startsWith('5')) {
    candidates = [36, 40, 44, 48, 149, 153, 157, 161];
    load = (ch) => others.where((a) => a['channel'] == ch).fold(0, (s, a) => s + (a['signal'] as int));
  } else {
    return null;
  }
  final here = load(channel);
  var best = candidates.first;
  for (final c in candidates) {
    if (load(c) < load(best)) best = c;
  }
  final neighbours = others.where((a) => is24 ? ((a['channel'] as int) - channel).abs() <= 4 : a['channel'] == channel).length;
  String message;
  if (best != channel && load(best) + 40 < here) {
    message = 'Channel $channel is shared with $neighbours other access point(s). Channel $best looks quieter, so it may give a steadier connection.';
  } else if (neighbours == 0) {
    message = 'Channel $channel has no other networks on it right now.';
  } else {
    message = 'Channel $channel is shared with $neighbours other access point(s), but no channel looks clearly better.';
  }
  return {'band': band, 'channel': channel, 'neighbours': neighbours, 'suggested': best, 'message': message};
}

Future<Map<String, dynamic>> scanWifi() async {
  final out = await runCommand('netsh', ['wlan', 'show', 'networks', 'mode=bssid']);
  final (networks, aps) = parseNetworks(out);
  final me = await readWifiConnection();
  for (final n in networks) {
    n['connected'] = (me['ssid'] != null) && n['ssid'] == me['ssid'];
  }
  final advice = channelAdvice(me['band'] as String?, me['channel'] as int?, aps, ((me['bssid'] as String?) ?? '').toLowerCase());
  return {'networks': networks.take(20).toList(), 'total': networks.length, 'advice': advice, 'read_at': _hhmm()};
}

// ---------- devices on the network ----------

Future<void> _pokeAddresses(List<String> addresses) async {
  final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  for (final ip in addresses) {
    try {
      s.send(const [0], InternetAddress(ip), 9);
    } catch (_) {}
  }
  await Future.delayed(const Duration(milliseconds: 100));
  s.close();
}

Future<Map<String, String>> _readArp(String localIp) async {
  final out = await runCommand('arp', ['-a'], timeout: const Duration(seconds: 15));
  final found = <String, String>{};
  var inOurBlock = false;
  for (final line in const LineSplitter().convert(out)) {
    final text = line.trim();
    if (text.toLowerCase().startsWith('interface:')) {
      final parts = text.split(RegExp(r'\s+'));
      inOurBlock = parts.length > 1 && parts[1] == localIp;
      continue;
    }
    if (!inOurBlock) continue;
    final parts = text.split(RegExp(r'\s+'));
    if (parts.length < 2) continue;
    final ip = parts[0], mac = parts[1].toLowerCase().replaceAll('-', ':');
    if (!_isIpv4(ip)) continue;
    if (!RegExp(r'^([0-9a-f]{2}:){5}[0-9a-f]{2}$').hasMatch(mac) || mac == 'ff:ff:ff:ff:ff:ff') continue;
    if (int.parse(ip.split('.')[0]) >= 224) continue; // multicast and broadcast
    found[ip] = mac;
  }
  return found;
}

Future<String?> _hostname(String ip) async {
  try {
    final name = (await InternetAddress(ip).reverse()).host;
    if (_isIpv4(name)) return null;
    return name.split('.').first;
  } catch (_) {
    return null;
  }
}

int _ipToInt(String ip) => ip.split('.').fold(0, (a, b) => (a << 8) | int.parse(b));

Future<Map<String, dynamic>> scanLan() async {
  final me = await readWifiConnection();
  final localIp = me['local_ip'] as String?, gateway = me['router_ip'] as String?;
  if (localIp == null) throw FriendlyError('The laptop is not connected to a network');
  final rows = await networkConfig();
  final row = rows.cast<Map<String, dynamic>?>().firstWhere((r) => r!['ipv4'] == localIp, orElse: () => null);
  var prefix = (row?['prefix'] as int?) ?? 24;
  if (prefix <= 0 || prefix < 24) prefix = 24; // a very large network: scan the part around this laptop
  final mask = prefix == 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
  final net = _ipToInt(localIp) & mask;
  final size = 1 << (32 - prefix);
  String intToIp(int v) => '${(v >> 24) & 255}.${(v >> 16) & 255}.${(v >> 8) & 255}.${v & 255}';
  final hosts = [for (var i = 1; i < size - 1; i++) intToIp(net + i)]..remove(localIp);
  for (var i = 0; i < 2; i++) {
    await _pokeAddresses(hosts);
    await Future.delayed(const Duration(milliseconds: 1200));
  }
  final found = <String, String>{};
  (await _readArp(localIp)).forEach((ip, mac) {
    if ((_ipToInt(ip) & mask) == net) found[ip] = mac;
  });
  final names = <String, String?>{};
  await Future.wait([
    for (final ip in found.keys)
      _hostname(ip).timeout(const Duration(seconds: 6), onTimeout: () => null).then((n) => names[ip] = n),
  ]);
  final devices = <Map<String, dynamic>>[
    for (final e in found.entries)
      {
        'ip': e.key, 'mac': e.value, 'name': names[e.key], 'role': e.key == gateway ? 'router' : null,
        'private_mac': '26ae'.contains(e.value[1]), // a randomised address, as phones use for privacy
      },
    {'ip': localIp, 'mac': null, 'name': Platform.localHostname, 'role': 'this laptop', 'private_mac': false},
  ]..sort((a, b) => _ipToInt(a['ip'] as String).compareTo(_ipToInt(b['ip'] as String)));
  return {
    'devices': devices.take(120).toList(), 'total': devices.length,
    'network': '${intToIp(net)}/$prefix', 'read_at': _hhmm(),
  };
}

// ---------- speed test (Cloudflare) ----------

const _speedHost = 'speed.cloudflare.com';
const _ua = 'Mozilla/5.0 (DeskView speed test)';

Future<Map<String, dynamic>> speedLatency() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8)..userAgent = _ua;
  final times = <double>[];
  try {
    for (var i = 0; i < 7; i++) {
      final sw = Stopwatch()..start();
      final req = await client.getUrl(Uri.https(_speedHost, '/__down', {'bytes': '0'}));
      final resp = await req.close();
      await resp.drain<void>();
      if (resp.statusCode != 200) throw FriendlyError('The speed test server answered ${resp.statusCode}');
      if (i > 0) times.add(sw.elapsedMicroseconds / 1000); // the first request also sets up the connection
    }
  } on SocketException catch (e) {
    throw FriendlyError('Could not reach the speed test server (${e.message})');
  } finally {
    client.close(force: true);
  }
  var jitter = 0.0;
  for (var i = 1; i < times.length; i++) {
    jitter += (times[i - 1] - times[i]).abs();
  }
  jitter /= (times.length - 1);
  final sorted = [...times]..sort();
  return {'latency_ms': sorted[sorted.length ~/ 2].round(), 'jitter_ms': round1(jitter)};
}

Future<Map<String, dynamic>> speedDownload({int seconds = 8, int streams = 4, int capBytes = 150000000}) async {
  final sw = Stopwatch()..start();
  var total = 0;
  Object? problem;
  Future<void> worker() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10)..userAgent = _ua;
    try {
      while (sw.elapsed.inSeconds < seconds && total < capBytes) {
        final req = await client.getUrl(Uri.https(_speedHost, '/__down', {'bytes': '25000000'}));
        final resp = await req.close();
        if (resp.statusCode != 200) throw FriendlyError('The speed test server answered ${resp.statusCode}');
        await for (final chunk in resp) {
          total += chunk.length;
          if (sw.elapsed.inSeconds >= seconds || total >= capBytes) break;
        }
      }
    } catch (e) {
      problem = e;
    } finally {
      client.close(force: true);
    }
  }

  await Future.wait([for (var i = 0; i < streams; i++) worker()]).timeout(Duration(seconds: seconds + 15), onTimeout: () => []);
  if (total == 0) throw FriendlyError('The speed test could not download anything (${problem ?? 'no data arrived'})');
  final elapsed = math.max(0.5, sw.elapsedMicroseconds / 1e6);
  return {'down_mbps': round1(total * 8 / 1e6 / elapsed), 'down_mb': round1(total / 1e6)};
}

Future<Map<String, dynamic>> speedUpload({int seconds = 6, int streams = 3, int capBytes = 60000000}) async {
  final sw = Stopwatch()..start();
  final rnd = math.Random.secure();
  final payload = Uint8List(2000000);
  for (var i = 0; i < payload.length; i++) {
    payload[i] = rnd.nextInt(256); // random data, so compression can't make it look faster
  }
  var total = 0;
  Object? problem;
  Future<void> worker() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20)..userAgent = _ua;
    try {
      while (sw.elapsed.inSeconds < seconds && total < capBytes) {
        final req = await client.postUrl(Uri.https(_speedHost, '/__up'));
        req.headers.contentType = ContentType('application', 'octet-stream');
        req.contentLength = payload.length;
        req.add(payload);
        final resp = await req.close();
        await resp.drain<void>();
        if (resp.statusCode != 200) throw FriendlyError('The speed test server answered ${resp.statusCode}');
        total += payload.length;
      }
    } catch (e) {
      problem = e;
    } finally {
      client.close(force: true);
    }
  }

  await Future.wait([for (var i = 0; i < streams; i++) worker()]).timeout(Duration(seconds: seconds + 25), onTimeout: () => []);
  if (total == 0) throw FriendlyError('The speed test could not upload anything (${problem ?? 'nothing was accepted'})');
  final elapsed = math.max(0.5, sw.elapsedMicroseconds / 1e6);
  return {'up_mbps': round1(total * 8 / 1e6 / elapsed), 'up_mb': round1(total / 1e6)};
}

// ---------- outages and daily data use ----------

class NetworkMonitor {
  static const checkEvery = Duration(seconds: 10);
  static const saveEvery = 300;
  final File _file = File(dataPath('network_history.json'));
  Timer? _timer;
  Map<String, dynamic> _data = {'first_seen': null, 'saved_at': null, 'days': <String, dynamic>{}, 'outages': <dynamic>[]};
  ({int down, int up})? _counters;
  int _fails = 0;
  double? _firstFail;
  bool? online;
  double? since;
  double _lastSave = 0;
  bool _checking = false;

  void start() {
    if (_timer != null) return;
    _load();
    _counters = null;
    _fails = 0;
    _firstFail = null;
    online = null;
    since = null;
    _lastSave = nowSec();
    _timer = Timer.periodic(checkEvery, (_) => _tick());
    _tick();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _save();
  }

  void _load() {
    Map<String, dynamic> d = {};
    try {
      d = jsonDecode(_file.readAsStringSync()) as Map<String, dynamic>;
    } catch (_) {}
    final outages = [for (final o in asList(d['outages'])) Map<String, dynamic>.from(o as Map)];
    final savedAt = (d['saved_at'] as num?)?.toDouble();
    for (final o in outages) {
      if (o['end'] == null) o['end'] = savedAt ?? o['start']; // DeskView was closed during that outage
    }
    _data = {
      'first_seen': (d['first_seen'] as num?)?.toDouble() ?? nowSec(),
      'saved_at': savedAt,
      'days': Map<String, dynamic>.from((d['days'] as Map?) ?? {}),
      'outages': outages,
    };
  }

  void _save() {
    _data['saved_at'] = nowSec();
    final cutoff = DateTime.now().subtract(const Duration(days: 30));
    String key(DateTime t) => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
    final days = _data['days'] as Map<String, dynamic>;
    days.removeWhere((d, _) => d.compareTo(key(cutoff)) < 0);
    final outages = _data['outages'] as List;
    if (outages.length > 200) _data['outages'] = outages.sublist(outages.length - 200);
    try {
      final tmp = File('${_file.path}.tmp');
      tmp.writeAsStringSync(jsonEncode(_data));
      tmp.renameSync(_file.path);
    } catch (_) {}
  }

  Future<void> _tick() async {
    if (_checking) return;
    _checking = true;
    try {
      _countData();
      await _check();
      if (nowSec() - _lastSave > saveEvery) {
        _save();
        _lastSave = nowSec();
      }
    } catch (e) {
      dlog('Network monitor: $e');
    } finally {
      _checking = false;
    }
  }

  void _countData() {
    final c = NetCounters.read();
    final last = _counters;
    _counters = c;
    if (last == null) return;
    final n = DateTime.now();
    final day = '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
    final days = _data['days'] as Map<String, dynamic>;
    final entry = days.putIfAbsent(day, () => {'down': 0, 'up': 0}) as Map<String, dynamic>;
    entry['down'] = (entry['down'] as int) + (c.down - last.down);
    entry['up'] = (entry['up'] as int) + (c.up - last.up);
  }

  Future<bool> _internetOk() async {
    try {
      final s = await Socket.connect(internetTestIp, 53, timeout: const Duration(seconds: 2));
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<String> _cause() async {
    try {
      final info = await readWifiConnection();
      final router = info['router_ip'] as String?;
      if (router != null && ((await pingStats(router, count: 2))['received'] as int) > 0) return 'internet';
      return 'wifi';
    } catch (_) {
      return 'unknown';
    }
  }

  Future<void> _check() async {
    final now = nowSec();
    final outages = _data['outages'] as List;
    if (await _internetOk()) {
      _fails = 0;
      _firstFail = null;
      final wasDown = outages.isNotEmpty && (outages.last as Map)['end'] == null;
      if (wasDown) (outages.last as Map)['end'] = now;
      if (wasDown || online != true) {
        online = true;
        since = now;
      }
      if (wasDown) _save();
      return;
    }
    if (_fails == 0) _firstFail = now;
    _fails++;
    if (_fails >= 2 && online != false) {
      // two misses in a row = an outage
      final cause = await _cause();
      outages.add({'start': _firstFail, 'end': null, 'cause': cause});
      online = false;
      since = _firstFail;
      _save();
    }
  }

  Map<String, dynamic> snapshot() {
    final now = nowSec();
    final days = _data['days'] as Map<String, dynamic>;
    final keys = days.keys.toList()..sort();
    final dayRows = [for (final k in keys) {'date': k, 'down': days[k]['down'] ?? 0, 'up': days[k]['up'] ?? 0}];
    final outages = [for (final o in _data['outages'] as List) Map<String, dynamic>.from(o as Map)];
    final firstSeen = (_data['first_seen'] as num?)?.toDouble() ?? now;
    final windowStart = math.max(now - 86400, firstSeen);
    final window = now - windowStart;
    var downtime = 0.0;
    for (final o in outages) {
      final end = (o['end'] as num?)?.toDouble() ?? now;
      final overlap = math.min(end, now) - math.max((o['start'] as num).toDouble(), windowStart);
      if (overlap > 0) downtime += overlap;
    }
    return {
      'online': online, 'since': since, 'now': now, 'monitoring_since': firstSeen,
      'availability_24h': window >= 300 ? round2(math.max(0.0, 100 - downtime / window * 100)) : null,
      'days': dayRows.length > 14 ? dayRows.sublist(dayRows.length - 14) : dayRows,
      'outages': outages.reversed.take(20).toList(),
    };
  }
}

final NetworkMonitor networkMonitor = NetworkMonitor();
