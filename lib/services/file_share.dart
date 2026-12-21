// Shared folders + file transfer over the "files" data channel.
// The phone can only see the folders listed in shared_folders.json.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../core/app_core.dart';
import 'chan.dart';

const _chunkSize = 16 * 1024;
const _maxUploadBytes = 2 * 1024 * 1024 * 1024;
final File _sharedFile = File(dataPath('shared_folders.json'));
String get _defaultShare => p.join(Platform.environment['USERPROFILE'] ?? baseDir, 'DeskView Share');

void saveSharedFolders(List<String> folders) =>
    _sharedFile.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(folders));

List<String> loadSharedFolders() {
  try {
    return [for (final f in jsonDecode(_sharedFile.readAsStringSync()) as List) if (f is String) f];
  } catch (_) {
    // First run: one folder the phone can use right away
    try {
      Directory(_defaultShare).createSync(recursive: true);
    } catch (_) {}
    final folders = [_defaultShare];
    try {
      saveSharedFolders(folders);
    } catch (_) {}
    return folders;
  }
}

List<String> _split(String v) => v.replaceAll('\\', '/').split('/').where((s) => s.isNotEmpty).toList();

String _real(String path) {
  try {
    return FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound
        ? p.normalize(path)
        : (Directory(path).existsSync() ? Directory(path).resolveSymbolicLinksSync() : File(path).resolveSymbolicLinksSync());
  } catch (_) {
    return p.normalize(path);
  }
}

/// Label -> real folder, for every shared folder that exists.
Map<String, String> shareMap() {
  final map = <String, String>{};
  for (final path in loadSharedFolders()) {
    final real = _real(path);
    if (!Directory(real).existsSync()) continue;
    var label = p.basename(real.replaceAll(RegExp(r'[\\/]+$'), ''));
    label = label.replaceAll(RegExp(r'[\\/:*?"<>|]'), '');
    if (label.isEmpty) label = 'Folder';
    final base = label;
    var n = 2;
    while (map.containsKey(label)) {
      label = '$base (${n++})';
    }
    map[label] = real;
  }
  return map;
}

/// Maps a phone path such as '/Documents/notes/a.txt' to a real path, but only inside a
/// shared folder. Returns null for anything else, '..' tricks included.
String? resolvePath(String virtualPath) {
  final parts = _split(virtualPath);
  if (parts.isEmpty) return null;
  final root = shareMap()[parts.first];
  if (root == null) return null;
  final joined = p.normalize(p.joinAll([root, ...parts.skip(1)]));
  final real = _real(joined);
  if (p.equals(root, real) || p.isWithin(root, real)) return real;
  return null;
}

(List<Map<String, dynamic>>, bool) listDirectory(String virtualPath) {
  if (_split(virtualPath).isEmpty) {
    return ([for (final l in shareMap().keys) {'name': l, 'dir': true, 'size': 0}], false);
  }
  final real = resolvePath(virtualPath);
  if (real == null || !Directory(real).existsSync()) throw 'Folder not found';
  final entries = <Map<String, dynamic>>[];
  for (final e in Directory(real).listSync(followLinks: false)) {
    try {
      final isDir = e is Directory;
      entries.add({'name': p.basename(e.path), 'dir': isDir, 'size': isDir ? 0 : (e as File).lengthSync()});
    } catch (_) {}
  }
  entries.sort((a, b) {
    if (a['dir'] != b['dir']) return (a['dir'] as bool) ? -1 : 1;
    return (a['name'] as String).toLowerCase().compareTo((b['name'] as String).toLowerCase());
  });
  final kept = <Map<String, dynamic>>[];
  var total = 0;
  for (final e in entries) {
    total += jsonEncode(e).length + 2; // one reply has to stay under the data channel's message limit
    if (total > 50000) break;
    kept.add(e);
  }
  return (kept, kept.length < entries.length);
}

String _safeFilename(String name) {
  var n = p.basename(name.replaceAll('\\', '/'));
  n = String.fromCharCodes(n.runes.where((c) => c >= 32 && !'<>:"/\\|?*'.contains(String.fromCharCode(c))));
  n = n.replaceAll(RegExp(r'^[ .]+|[ .]+$'), '');
  return n.isEmpty ? 'upload' : n;
}

/// Never overwrites: report.pdf becomes report (1).pdf if it already exists.
String _uniquePath(String folder, String name) {
  final base = p.basenameWithoutExtension(name), ext = p.extension(name);
  var candidate = p.join(folder, name);
  var n = 1;
  while (File(candidate).existsSync() || Directory(candidate).existsSync()) {
    candidate = p.join(folder, '$base ($n)$ext');
    n++;
  }
  return candidate;
}

const _filesOff = 'Shared folder access is off. Turn it on in DeskView on the laptop.';
const _readOnly = 'Uploads are blocked while View only is on.';

void attachFileChannel(Chan ch, SessionCtx ctx, {required bool Function() viewOnly}) {
  RandomAccessFile? file;
  String? uploadId, tmp, finalPath;
  var size = 0, received = 0, chunks = 0;

  void reply(Map<String, dynamic> data) {
    try {
      ch.sendText(jsonEncode(data));
    } catch (e) {
      dlog('Could not send a file reply: $e');
    }
  }

  void abortUpload() {
    try {
      file?.closeSync();
    } catch (_) {}
    file = null;
    if (tmp != null) {
      try {
        File(tmp!).deleteSync();
      } catch (_) {}
    }
    uploadId = tmp = finalPath = null;
    size = received = chunks = 0;
  }

  Future<void> doList(Object? req, String path) async {
    try {
      final (entries, truncated) = listDirectory(path);
      reply({'op': 'list', 'id': req, 'path': path, 'entries': entries, 'truncated': truncated});
    } catch (e) {
      reply({'op': 'error', 'id': req, 'message': e.toString().isEmpty ? 'Could not open that folder' : e.toString()});
    }
  }

  Future<void> doDownload(Object? req, String path) async {
    final real = resolvePath(path);
    if (real == null || !File(real).existsSync()) {
      reply({'op': 'error', 'id': req, 'message': 'File not found'});
      return;
    }
    try {
      final total = File(real).lengthSync();
      final name = p.basename(real);
      dlog('Phone is downloading: $name (${total ~/ 1024} KB)');
      reply({'op': 'file_start', 'id': req, 'name': name, 'size': total});
      var sent = 0;
      final raf = await File(real).open();
      try {
        while (ch.open && ctx.alive) {
          if (!Prefs.filesAccess) throw _filesOff;
          final block = await raf.read(256 * 1024);
          if (block.isEmpty) break;
          for (var i = 0; i < block.length; i += _chunkSize) {
            while (ch.open && await ch.buffered() > 512 * 1024) {
              await Future.delayed(const Duration(milliseconds: 10)); // wait for the phone to catch up
            }
            if (!ch.open) return;
            final end = i + _chunkSize > block.length ? block.length : i + _chunkSize;
            ch.sendBytes(Uint8List.sublistView(block, i, end));
            sent += end - i;
          }
        }
      } finally {
        await raf.close();
      }
      reply({'op': 'file_end', 'id': req, 'size': sent});
    } catch (e) {
      reply({'op': 'error', 'id': req, 'message': 'Download failed: $e'});
    }
  }

  void startUpload(Map msg) {
    abortUpload();
    final req = msg['id'];
    final folder = resolvePath((msg['path'] ?? '').toString());
    final announced = int.tryParse((msg['size'] ?? '').toString()) ?? -1;
    if (viewOnly()) {
      reply({'op': 'error', 'id': req, 'message': _readOnly});
      return;
    }
    if (folder == null || !Directory(folder).existsSync()) {
      reply({'op': 'error', 'id': req, 'message': 'Open a shared folder first'});
      return;
    }
    if (announced < 0 || announced > _maxUploadBytes) {
      reply({'op': 'error', 'id': req, 'message': 'That file is too large (limit 2 GB)'});
      return;
    }
    final target = _uniquePath(folder, _safeFilename((msg['name'] ?? '').toString()));
    try {
      file = File('$target.part').openSync(mode: FileMode.write);
      uploadId = req?.toString();
      tmp = '$target.part';
      finalPath = target;
      size = announced;
      received = 0;
      chunks = 0;
    } catch (e) {
      reply({'op': 'error', 'id': req, 'message': 'Could not create the file: $e'});
      return;
    }
    dlog('Phone is uploading: ${p.basename(target)} (${announced ~/ 1024} KB)');
  }

  void onChunk(Uint8List data) {
    if (file == null) return;
    if (!Prefs.filesAccess || viewOnly()) {
      // permission was taken away in the middle of an upload
      reply({'op': 'error', 'id': uploadId, 'message': Prefs.filesAccess ? _readOnly : _filesOff});
      abortUpload();
      return;
    }
    received += data.length;
    if (received > size) {
      reply({'op': 'error', 'id': uploadId, 'message': 'More data than announced'});
      abortUpload();
      return;
    }
    try {
      file!.writeFromSync(data);
    } catch (e) {
      reply({'op': 'error', 'id': uploadId, 'message': 'Write failed: $e'});
      abortUpload();
      return;
    }
    chunks++;
    if (chunks % 16 == 0) reply({'op': 'ack', 'id': uploadId, 'received': received}); // tells the phone to keep sending
  }

  void finishUpload(Map msg) {
    if (file == null || uploadId != msg['id']?.toString()) return;
    final req = uploadId, fin = finalPath!, t = tmp!;
    final complete = received == size;
    file!.closeSync();
    file = null;
    if (!complete) {
      reply({'op': 'error', 'id': req, 'message': 'The upload was incomplete'});
      abortUpload();
      return;
    }
    File(t).renameSync(fin);
    uploadId = tmp = finalPath = null;
    size = received = chunks = 0;
    reply({'op': 'upload_done', 'id': req, 'name': p.basename(fin)});
    dlog('Upload finished: ${p.basename(fin)}');
  }

  ch.onBinary = onChunk;
  ch.onText = (text) {
    Map msg;
    try {
      msg = jsonDecode(text) as Map;
    } catch (_) {
      return;
    }
    final op = msg['op'], req = msg['id'];
    if (op != 'hello') dlog('Files request: $op');
    if (op != 'hello' && !Prefs.filesAccess) {
      abortUpload();
      reply({'op': 'error', 'id': req, 'message': _filesOff});
      return;
    }
    switch (op) {
      case 'hello':
        reply({'op': 'hello'}); // lets the phone know the channel is ready
      case 'list':
        unawaited(doList(req, (msg['path'] ?? '/').toString()));
      case 'download':
        unawaited(doDownload(req, (msg['path'] ?? '').toString()));
      case 'upload_start':
        startUpload(msg);
      case 'upload_end':
        finishUpload(msg);
    }
  };
  ch.onClose = abortUpload; // an unfinished upload leaves nothing behind
}
