// Shows a Windows notification (the pop-up in the corner of the screen).
//
// It uses the same PowerShell route as the rest of DeskView, so there is nothing extra to install.
// The first time, DeskView registers its own name and icon for notifications under the current
// user, so they read "DeskView" instead of "Windows PowerShell".
import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/app_core.dart';

const _appId = 'DeskView.Monitor';

String _xml(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

const _script = r'''
$ErrorActionPreference = 'Stop'
try {
  $id = '__ID__'
  $key = "HKCU:\Software\Classes\AppUserModelId\$id"
  if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
  New-ItemProperty -Path $key -Name DisplayName -Value 'DeskView' -PropertyType String -Force | Out-Null
  $icon = '__ICON__'
  if ($icon -ne '') { New-ItemProperty -Path $key -Name IconUri -Value $icon -PropertyType String -Force | Out-Null }
  [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
  [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
  $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
  $xml.LoadXml('<toast><visual><binding template="ToastGeneric"><text>__TITLE__</text><text>__BODY__</text></binding></visual></toast>')
  $toast = New-Object Windows.UI.Notifications.ToastNotification $xml
  [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($id).Show($toast)
  'shown'
} catch {
  'failed: ' + $_.Exception.Message
}
''';

/// Returns true when Windows accepted the notification. Windows can still hide it
/// (for example while Focus assist or Do not disturb is on).
Future<bool> showToast(String title, String body) async {
  try {
    final icon = File(p.join(baseDir, 'data', 'flutter_assets', 'assets', 'deskview.png'));
    final script = _script
        .replaceAll('__ID__', _appId)
        .replaceAll('__ICON__', icon.existsSync() ? icon.path.replaceAll("'", "''") : '')
        .replaceAll('__TITLE__', _xml(title))
        .replaceAll('__BODY__', _xml(body));
    final out = await runPowerShell(script, timeout: const Duration(seconds: 20));
    final ok = out.contains('shown');
    if (!ok) dlog('Could not show a notification: ${out.trim().isEmpty ? 'no answer from Windows' : out.trim()}');
    return ok;
  } catch (e) {
    dlog('Could not show a notification: $e');
    return false;
  }
}
