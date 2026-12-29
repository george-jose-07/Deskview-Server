// "What hardware is this?" snapshot for the phone's info channel (read-only, fixed script).
import 'dart:async';

import '../core/app_core.dart';
import 'net_tools.dart' show FriendlyError;
import 'system_stats.dart';

const _detailsScript = r'''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
function T($x) { if ($null -eq $x) { return '' }; return (([string]$x -replace '\s+', ' ').Trim()) }
function D($x) { try { return ([datetime]$x).ToString('yyyy-MM-dd') } catch { return '' } }

$cpu = @(Get-CimInstance Win32_Processor | ForEach-Object {
  @{ name = (T $_.Name); maker = (T $_.Manufacturer); cores = [int]$_.NumberOfCores;
     threads = [int]$_.NumberOfLogicalProcessors; max_mhz = [int]$_.MaxClockSpeed;
     l2_kb = [int]$_.L2CacheSize; l3_kb = [int]$_.L3CacheSize; socket = (T $_.SocketDesignation);
     arch = [int]$_.Architecture; virtualization = $_.VirtualizationFirmwareEnabled } })

$gpu = @(Get-CimInstance Win32_VideoController | ForEach-Object {
  @{ name = (T $_.Name); adapter_ram = [double]$_.AdapterRAM; driver = (T $_.DriverVersion);
     driver_date = (D $_.DriverDate); width = [int]$_.CurrentHorizontalResolution;
     height = [int]$_.CurrentVerticalResolution; hz = [int]$_.CurrentRefreshRate } })

$sticks = @(Get-CimInstance Win32_PhysicalMemory | ForEach-Object {
  $mhz = [int]$_.ConfiguredClockSpeed; if ($mhz -le 0) { $mhz = [int]$_.Speed }
  @{ bytes = [double]$_.Capacity; mhz = $mhz; type = [int]$_.SMBIOSMemoryType; form = [int]$_.FormFactor;
     maker = (T $_.Manufacturer); part = (T $_.PartNumber); slot = (T $_.DeviceLocator) } })
$ramArray = Get-CimInstance Win32_PhysicalMemoryArray | Select-Object -First 1
$cs = Get-CimInstance Win32_ComputerSystem
$os = Get-CimInstance Win32_OperatingSystem
$bb = Get-CimInstance Win32_BaseBoard
$bi = Get-CimInstance Win32_BIOS

$disks = @()
try {
  $disks = @(Get-PhysicalDisk -ErrorAction Stop | ForEach-Object {
    @{ name = (T $_.FriendlyName); bytes = [double]$_.Size; kind = (T $_.MediaType); bus = (T $_.BusType);
       health = (T $_.HealthStatus); firmware = (T $_.FirmwareVersion) } })
} catch { }
if ($disks.Count -eq 0) {
  $disks = @(Get-CimInstance Win32_DiskDrive | ForEach-Object {
    @{ name = (T $_.Model); bytes = [double]$_.Size; kind = ''; bus = (T $_.InterfaceType);
       health = ''; firmware = (T $_.FirmwareRevision) } })
}

$net = @(Get-NetAdapter -Physical | Where-Object { $_.PhysicalMediaType -notlike '*BlueTooth*' } | ForEach-Object {
  $ip = (Get-NetIPAddress -InterfaceIndex $_.ifIndex -AddressFamily IPv4 | Select-Object -First 1).IPAddress
  @{ type = $(if ($_.PhysicalMediaType -like '*802.11*') { 'Wi-Fi' } else { 'Ethernet' }); ip = (T $ip); name = (T $_.InterfaceDescription); status = (T $_.Status); mac = (T $_.MacAddress); link = (T $_.LinkSpeed); driver = (T $_.DriverVersion) } })
$bt = @(Get-PnpDevice -Class Bluetooth -PresentOnly | Where-Object { $_.InstanceId -match '^(USB|PCI|BTHENUM\\DEV_|BTHLE\\DEV_)' } | ForEach-Object {
  @{ name = (T $_.FriendlyName); status = (T $_.Status); adapter = [bool]($_.InstanceId -match '^(USB|PCI)') } })
$rpm = @{}
Get-PhysicalDisk | ForEach-Object {
  $v = [uint32]$_.SpindleSpeed
  if ($v -eq 0) { $rpm[(T $_.FriendlyName)] = 'SSD (no RPM)' } elseif ($v -lt 4294967295) { $rpm[(T $_.FriendlyName)] = "$v RPM" } }

$result = @{
  net = $net; bt = $bt; rpm = $rpm
  cpu = $cpu; gpu = $gpu; disks = $disks
  ram = @{ sticks = $sticks; slots = [int]$ramArray.MemoryDevices; total_bytes = [double]$cs.TotalPhysicalMemory }
  system = @{ maker = (T $cs.Manufacturer); model = (T $cs.Model); type = (T $cs.SystemType);
              os = (T $os.Caption); os_version = (T $os.Version); os_build = (T $os.BuildNumber);
              os_arch = (T $os.OSArchitecture); installed = (D $os.InstallDate) }
  board = @{ maker = (T $bb.Manufacturer); product = (T $bb.Product) }
  bios = @{ maker = (T $bi.Manufacturer); version = (T $bi.SMBIOSBIOSVersion); date = (D $bi.ReleaseDate) }
}
ConvertTo-Json -InputObject $result -Depth 6 -Compress
''';

const _memoryTypes = {20: 'DDR', 21: 'DDR2', 24: 'DDR3', 26: 'DDR4', 27: 'LPDDR', 28: 'LPDDR2', 29: 'LPDDR3', 30: 'LPDDR4', 34: 'DDR5', 35: 'LPDDR5'};
const _formFactors = {8: 'DIMM', 12: 'SODIMM'};
const _architectures = {0: 'x86', 5: 'ARM', 9: 'x64', 12: 'ARM64'};

double _d(Object? v) => (v is num) ? v.toDouble() : 0;
int _i(Object? v) => (v is num) ? v.toInt() : 0;
String? _s(Object? v) => (v == null || v.toString().isEmpty) ? null : v.toString();

String _cleanCpuName(String? name) {
  var n = (name ?? '').replaceAll(RegExp(r'\((R|TM|r|tm)\)'), '');
  n = n.replaceAll(RegExp(r'\s*CPU\s*@\s*[\d.]+\s*GHz'), '');
  n = n.replaceAll(RegExp(r'\s+\d+-Core Processor'), '');
  return n.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).join(' ');
}

Future<Map<String, dynamic>> readDeviceDetails() async {
  final raw = await powerShellJson(_detailsScript, timeout: const Duration(seconds: 60));
  if (raw == null) throw FriendlyError('Windows did not return any details');

  final cpus = [for (final c in asList(raw['cpu'])) c as Map];
  Map<String, dynamic>? cpu;
  if (cpus.isNotEmpty) {
    final first = cpus.first;
    var maker = (first['maker'] ?? '').toString();
    maker = {'GenuineIntel': 'Intel', 'AuthenticAMD': 'AMD'}[maker] ?? maker;
    int sum(String k) => cpus.fold(0, (a, c) => a + _i(c[k]));
    cpu = {
      'name': _cleanCpuName(first['name']?.toString()),
      'maker': maker.isEmpty ? null : maker,
      'cores': sum('cores'), 'threads': sum('threads'), 'sockets': cpus.length,
      'max_mhz': _i(first['max_mhz']) == 0 ? null : _i(first['max_mhz']),
      'l2_kb': sum('l2_kb') == 0 ? null : sum('l2_kb'),
      'l3_kb': sum('l3_kb') == 0 ? null : sum('l3_kb'),
      'socket': _s(first['socket']),
      'arch': _architectures[_i(first['arch'])],
      'virtualization': first['virtualization'],
    };
  }

  // the NVIDIA card's memory and driver come from the driver itself (Windows reports at most 4 GB)
  final nv = SystemStats.instance.nvml;
  final nvidiaVram = nv?.memory()?.total;
  final nvidiaDriver = nv?.driverVersion();
  final gpus = <Map<String, dynamic>>[];
  var usedNvidia = false;
  for (final g in asList(raw['gpu']).cast<Map>()) {
    final name = (g['name'] ?? '').toString();
    if (name.isEmpty) continue;
    double? vram;
    var approx = false;
    var driver = _s(g['driver']);
    if (name.toLowerCase().contains('nvidia') && !usedNvidia && nvidiaVram != null) {
      usedNvidia = true;
      vram = nvidiaVram.toDouble();
      driver = nvidiaDriver ?? driver;
    } else {
      final adapter = _d(g['adapter_ram']);
      if (adapter > 0 && adapter < 4290000000) {
        vram = adapter;
      } else {
        approx = adapter >= 4290000000;
      }
    }
    String? resolution;
    if (_i(g['width']) > 0) {
      resolution = '${_i(g['width'])} x ${_i(g['height'])}';
      if (_i(g['hz']) > 0) resolution += ' at ${_i(g['hz'])} Hz';
    }
    gpus.add({
      'name': name,
      'vram_gb': (vram != null && vram > 0) ? round1(vram / 1073741824) : null,
      'vram_approx': approx, 'driver': driver, 'driver_date': _s(g['driver_date']), 'resolution': resolution,
    });
  }

  final ramRaw = (raw['ram'] as Map?) ?? {};
  final sticks = [
    for (final s in asList(ramRaw['sticks']).cast<Map>())
      {
        'slot': _s(s['slot']), 'gb': (_d(s['bytes']) / 1073741824).round(), 'mhz': _i(s['mhz']) == 0 ? null : _i(s['mhz']),
        'type': _memoryTypes[_i(s['type'])], 'form': _formFactors[_i(s['form'])],
        'maker': _s(s['maker']), 'part': _s(s['part']),
      }
  ];
  final speeds = [for (final s in sticks) if (s['mhz'] != null) s['mhz'] as int];
  final ram = {
    'total_gb': round1(_d(ramRaw['total_bytes']) / 1073741824),
    'slots': _i(ramRaw['slots']) == 0 ? null : _i(ramRaw['slots']),
    'type': sticks.map((s) => s['type']).firstWhere((t) => t != null, orElse: () => null),
    'mhz': speeds.isEmpty ? null : speeds.reduce((a, b) => a > b ? a : b),
    'sticks': sticks,
  };

  final disks = <Map<String, dynamic>>[];
  for (final d in asList(raw['disks']).cast<Map>()) {
    final kind = (d['kind'] ?? '').toString(), bus = (d['bus'] ?? '').toString();
    final parts = [if (kind.isNotEmpty && kind.toLowerCase() != 'unspecified') kind, if (bus.isNotEmpty) bus];
    disks.add({
      'name': _s(d['name']) ?? 'Disk', 'rpm': (raw['rpm'] as Map?)?[d['name']], 'size_gb': (_d(d['bytes']) / 1e9).round(),
      'kind': parts.isEmpty ? null : parts.join(' · '), 'health': _s(d['health']), 'firmware': _s(d['firmware']),
    });
  }

  final system = (raw['system'] as Map?) ?? {}, board = (raw['board'] as Map?) ?? {}, bios = (raw['bios'] as Map?) ?? {};
  final n = DateTime.now();
  return {
    'system': {
      for (final k in ['maker', 'model', 'type', 'os', 'os_version', 'os_build', 'os_arch', 'installed']) k: _s(system[k])
    },
    'net': asList(raw['net']), 'bt': asList(raw['bt']),
    'cpu': cpu, 'gpus': gpus, 'ram': ram, 'disks': disks,
    'board': {'maker': _s(board['maker']), 'product': _s(board['product'])},
    'bios': {'maker': _s(bios['maker']), 'version': _s(bios['version']), 'date': _s(bios['date'])},
    'read_at': '${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}',
  };
}

Map<String, dynamic>? _cache;
double _cacheAt = 0;

/// Hardware rarely changes, so a read is reused for 10 minutes.
Future<Map<String, dynamic>> getDeviceDetails({bool fresh = false}) async {
  if (!fresh && _cache != null && nowSec() - _cacheAt < 600) return _cache!;
  final data = await readDeviceDetails();
  _cache = data;
  _cacheAt = nowSec();
  return data;
}
