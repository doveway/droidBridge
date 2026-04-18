import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart';
import 'package:network_info_plus/network_info_plus.dart';

/// Runs an HTTP server so Android can browse/download/upload files via browser.
class WifiServerService {
  HttpServer? _server;
  String? _serveDir;
  int _port = 8765;
  String? _ipAddress;

  /// Called whenever a file is successfully received.
  void Function(String filePath)? onFileReceived;

  String? get serverUrl =>
      _ipAddress != null ? 'http://$_ipAddress:$_port' : null;
  bool get isRunning => _server != null;
  String? get serveDirectory => _serveDir;

  Future<String?> _getLocalIp() async {
    try {
      final info = NetworkInfo();
      return await info.getWifiIP();
    } catch (_) {}
    // Fallback
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback) return addr.address;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> start({String? directory, int port = 8765}) async {
    if (_server != null) await stop();
    _port = port;

    _serveDir = directory ??
        (await getDownloadsDirectory())?.path ??
        (await getApplicationDocumentsDirectory()).path;

    _ipAddress = await _getLocalIp();

    final router = Router();

    // Serve file browser UI + file downloads
    router.get('/', (Request req) => _handleBrowse(req, _serveDir!));
    router.get('/browse', (Request req) => _handleBrowse(req, _serveDir!));
    router.get('/browse/<path|.*>', (Request req, String path) {
      final fullPath = p.join(_serveDir!, path);
      return _handleBrowse(req, fullPath);
    });
    router.get('/download/<path|.*>', (Request req, String path) {
      return _handleDownload(req, path);
    });
    router.post('/upload', _handleUpload);
    router.post('/upload/<dir|.*>', (Request req, String dir) =>
        _handleUploadToDir(req, dir));

    final handler = Pipeline()
        .addMiddleware(logRequests())
        .addHandler(router.call);

    _server = await io.serve(handler, InternetAddress.anyIPv4, _port);
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  Response _handleBrowse(Request req, String dirPath) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) {
      return Response.notFound('Directory not found: $dirPath');
    }

    final entries = dir.listSync()
      ..sort((a, b) {
        if (a is Directory && b is File) return -1;
        if (a is File && b is Directory) return 1;
        return p.basename(a.path).compareTo(p.basename(b.path));
      });

    final rel = p.relative(dirPath, from: _serveDir!);
    final uploadDir = Uri.encodeComponent(rel == '.' ? '' : rel);

    final rows = StringBuffer();
    if (dirPath != _serveDir!) {
      final parentRel = p.relative(p.dirname(dirPath), from: _serveDir!);
      final parentEnc = Uri.encodeComponent(parentRel == '.' ? '' : parentRel);
      rows.write(
          '<tr><td><a href="/browse/$parentEnc">📁 ..</a></td><td></td><td></td></tr>');
    }
    for (final entry in entries) {
      final name = p.basename(entry.path);
      final entryRel = p.relative(entry.path, from: _serveDir!);
      final encRel = Uri.encodeComponent(entryRel);
      if (entry is Directory) {
        rows.write('<tr><td><a href="/browse/$encRel">📁 $name</a></td><td>—</td><td>Folder</td></tr>');
      } else if (entry is File) {
        final size = _formatSize(entry.lengthSync());
        rows.write('<tr><td><a href="/download/$encRel" download>📄 $name</a></td><td>$size</td><td></td></tr>');
      }
    }

    final html = '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
<title>droidBridge</title>
<style>
*{box-sizing:border-box;margin:0;padding:0}
body{font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;background:#0d0d14;color:#e8e8f0;min-height:100vh;padding:16px}
a{color:#7c73ff;text-decoration:none}
a:hover{text-decoration:underline}

/* header */
.hdr{display:flex;align-items:center;gap:10px;margin-bottom:20px}
.logo{width:36px;height:36px;border-radius:10px;background:linear-gradient(135deg,#6c63ff,#3ddca0);display:flex;align-items:center;justify-content:center;font-weight:800;font-size:13px;color:#fff}
.hdr h1{font-size:18px;font-weight:700}
.hdr .bc{font-size:12px;color:#888;margin-top:2px}

/* upload card */
.up-card{background:#16161f;border:1px solid #2a2a3a;border-radius:16px;margin-bottom:20px;overflow:hidden}

/* drop zone */
.drop{padding:28px 20px;text-align:center;cursor:pointer;transition:background .2s;position:relative}
.drop:active,.drop.over{background:#1e1e2e}
.drop .icon{font-size:36px;margin-bottom:10px}
.drop .title{font-size:16px;font-weight:600;margin-bottom:4px}
.drop .sub{font-size:13px;color:#888}
.drop input{position:absolute;inset:0;opacity:0;cursor:pointer}

/* divider */
.divider{height:1px;background:#2a2a3a}

/* file list */
.fl{padding:0 12px}
.fi{display:flex;align-items:center;gap:12px;padding:12px 4px;border-bottom:1px solid #1e1e2e}
.fi:last-child{border-bottom:none}
.fi .ic{width:38px;height:38px;border-radius:10px;background:#1e1e2e;display:flex;align-items:center;justify-content:center;font-size:18px;flex-shrink:0}
.fi .meta{flex:1;min-width:0}
.fi .name{font-size:13px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.fi .sz{font-size:11px;color:#888;margin-top:2px}
.fi .right{min-width:80px;text-align:right}
.fi .pct{font-size:11px;color:#888;margin-bottom:4px}
/* progress bar */
.pb{height:4px;background:#2a2a3a;border-radius:2px;overflow:hidden}
.pf{height:100%;width:0;border-radius:2px;background:linear-gradient(90deg,#6c63ff,#3ddca0);transition:width .3s ease}
.pf.done{background:#22c55e}
.pf.err{background:#ef4444}
.fi .st{font-size:11px;margin-top:4px;color:#888}
.fi.done .st{color:#22c55e}
.fi.err .st{color:#ef4444}

/* action bar */
.ab{padding:12px 16px;display:flex;align-items:center;gap:12px}
.ob{flex:1}
.ob .ol{font-size:11px;color:#888;margin-bottom:5px;display:flex;justify-content:space-between}
.ob .pb{height:5px}
.btn{background:linear-gradient(135deg,#6c63ff,#5a52e0);color:#fff;border:none;border-radius:10px;padding:11px 22px;font-size:14px;font-weight:600;cursor:pointer;white-space:nowrap;transition:opacity .2s}
.btn:disabled{opacity:.45;cursor:default}
.btn.done{background:linear-gradient(135deg,#22c55e,#16a34a)}

/* conflict modal */
.overlay{display:none;position:fixed;inset:0;background:rgba(0,0,0,.7);z-index:100;align-items:center;justify-content:center}
.overlay.show{display:flex}
.modal{background:#1a1a2e;border:1px solid #2a2a3a;border-radius:18px;padding:24px;max-width:320px;width:90%;text-align:center}
.modal h3{font-size:16px;font-weight:700;margin-bottom:8px}
.modal p{font-size:13px;color:#aaa;margin-bottom:18px;line-height:1.5}
.modal .mname{color:#e8e8f0;font-weight:600}
.mbtn-row{display:flex;flex-direction:column;gap:8px}
.mbtn{border:none;border-radius:10px;padding:11px;font-size:13px;font-weight:600;cursor:pointer;transition:opacity .2s}
.mbtn:active{opacity:.7}
.mbtn.replace{background:#ef4444;color:#fff}
.mbtn.keepboth{background:linear-gradient(135deg,#6c63ff,#5a52e0);color:#fff}
.mbtn.skip{background:#2a2a3a;color:#aaa}

/* files table */
.tbl-wrap{background:#16161f;border:1px solid #2a2a3a;border-radius:16px;overflow:hidden}
.tbl-wrap h2{padding:14px 16px;font-size:13px;font-weight:600;color:#888;border-bottom:1px solid #2a2a3a}
table{width:100%;border-collapse:collapse}
th{background:#1a1a28;padding:9px 14px;text-align:left;font-size:12px;color:#888;font-weight:500}
td{padding:10px 14px;border-bottom:1px solid #1e1e2e;font-size:13px}
tr:last-child td{border-bottom:none}
tr:hover td{background:#1a1a28}
</style>
</head>
<body>

<div class="hdr">
  <div class="logo">dB</div>
  <div>
    <h1>droidBridge</h1>
    <div class="bc" id="bc"></div>
  </div>
</div>

<!-- Upload card -->
<div class="up-card">
  <div class="drop" id="drop" onclick="document.getElementById('fi').click()">
    <div class="icon">☁️</div>
    <div class="title">Upload to Mac</div>
    <div class="sub">Tap to pick files &nbsp;·&nbsp; all types supported</div>
    <input type="file" id="fi" multiple accept="*/*" onchange="onPick(this.files)" onclick="event.stopPropagation()" style="position:absolute;inset:0;opacity:0;cursor:pointer;width:100%;height:100%">
  </div>

  <div id="fl" class="fl" style="display:none"></div>

  <div id="ab" class="ab" style="display:none">
    <div class="ob">
      <div class="ol">
        <span id="ol-label">Ready</span>
        <span id="ol-pct"></span>
      </div>
      <div class="pb"><div class="pf" id="op"></div></div>
    </div>
    <button class="btn" id="ubtn" onclick="startUpload()">Upload</button>
  </div>
</div>

<!-- Conflict modal -->
<div class="overlay" id="overlay">
  <div class="modal">
    <h3>File already exists</h3>
    <p><span class="mname" id="m-name"></span><br>already exists on Mac. What should we do?</p>
    <div class="mbtn-row">
      <button class="mbtn replace" onclick="resolveConflict('overwrite')">Replace</button>
      <button class="mbtn keepboth" onclick="resolveConflict('keepboth')">Keep Both</button>
      <button class="mbtn skip" onclick="resolveConflict('skip')">Skip</button>
    </div>
  </div>
</div>

<!-- File browser -->
<div class="tbl-wrap">
  <h2>📁 Files on Mac</h2>
  <table>
    <thead><tr><th>Name</th><th>Size</th></tr></thead>
    <tbody>$rows</tbody>
  </table>
</div>

<script>
var UPLOAD_DIR = '$uploadDir';
var files = [];
var allDone = false;

function onPick(picked) {
  files = Array.from(picked);
  document.getElementById('fi').value = '';
  if (!files.length) return;
  allDone = false;
  renderList();
  document.getElementById('fl').style.display = 'block';
  document.getElementById('ab').style.display = 'flex';
  var btn = document.getElementById('ubtn');
  btn.textContent = 'Upload ' + files.length + ' file' + (files.length > 1 ? 's' : '');
  btn.disabled = false;
  btn.className = 'btn';
  document.getElementById('op').style.width = '0';
  document.getElementById('ol-label').textContent = 'Ready';
  document.getElementById('ol-pct').textContent = '';
}

function fileIcon(name) {
  var ext = name.split('.').pop().toLowerCase();
  var map = {
    pdf:'📄', doc:'📝', docx:'📝', xls:'📊', xlsx:'📊', ppt:'📊', pptx:'📊',
    jpg:'🖼️', jpeg:'🖼️', png:'🖼️', gif:'🖼️', webp:'🖼️', heic:'🖼️',
    mp4:'🎬', mov:'🎬', mkv:'🎬', avi:'🎬',
    mp3:'🎵', aac:'🎵', flac:'🎵', wav:'🎵',
    zip:'🗜️', rar:'🗜️', tar:'🗜️', gz:'🗜️',
    apk:'📦', txt:'📃', csv:'📊'
  };
  return map[ext] || '📎';
}

function fmt(b) {
  if (b < 1024) return b + ' B';
  if (b < 1048576) return (b/1024).toFixed(1) + ' KB';
  if (b < 1073741824) return (b/1048576).toFixed(1) + ' MB';
  return (b/1073741824).toFixed(2) + ' GB';
}

function renderList() {
  var fl = document.getElementById('fl');
  fl.innerHTML = '';
  files.forEach(function(f, i) {
    var d = document.createElement('div');
    d.className = 'fi';
    d.id = 'fi-' + i;
    d.innerHTML =
      '<div class="ic">' + fileIcon(f.name) + '</div>' +
      '<div class="meta">' +
        '<div class="name">' + f.name + '</div>' +
        '<div class="sz">' + fmt(f.size) + '</div>' +
      '</div>' +
      '<div class="right">' +
        '<div class="pct" id="pct-' + i + '"></div>' +
        '<div class="pb"><div class="pf" id="pf-' + i + '"></div></div>' +
        '<div class="st" id="st-' + i + '">Waiting</div>' +
      '</div>';
    fl.appendChild(d);
  });
}

var totalBytes = 0;
var doneBytes = 0;

function startUpload() {
  var btn = document.getElementById('ubtn');
  btn.disabled = true;
  totalBytes = files.reduce(function(s, f) { return s + f.size; }, 0);
  doneBytes = 0;
  uploadOne(0);
}

function uploadOne(i) {
  if (i >= files.length) {
    document.getElementById('ubtn').textContent = '✓ Done';
    document.getElementById('ubtn').className = 'btn done';
    document.getElementById('ol-label').textContent = 'All files uploaded!';
    document.getElementById('ol-pct').textContent = '100%';
    document.getElementById('op').style.width = '100%';
    document.getElementById('op').classList.add('done');
    return;
  }

  var f = files[i];
  var fd = new FormData();
  fd.append('files', f, f.name);

  var startTime = Date.now();
  var lastLoaded = 0;

  setSt(i, 'Uploading…', '');

  var xhr = new XMLHttpRequest();

  xhr.upload.addEventListener('progress', function(e) {
    if (!e.lengthComputable) return;
    var pct = Math.round(e.loaded / e.total * 100);
    var elapsed = (Date.now() - startTime) / 1000 || 0.001;
    var speed = e.loaded / elapsed;
    document.getElementById('pf-' + i).style.width = pct + '%';
    document.getElementById('pct-' + i).textContent = pct + '%';
    setSt(i, fmt(speed) + '/s', '');

    var globalDone = doneBytes + e.loaded;
    var globalPct = totalBytes > 0 ? Math.round(globalDone / totalBytes * 100) : 0;
    document.getElementById('op').style.width = globalPct + '%';
    document.getElementById('ol-label').textContent =
      (i + 1) + ' of ' + files.length + ' — ' + f.name;
    document.getElementById('ol-pct').textContent = globalPct + '%';
  });

  xhr.addEventListener('load', function() {
    if (xhr.status === 409) {
      var resp = JSON.parse(xhr.responseText);
      showConflict(resp.conflict, resp.suggested, i, f);
      return;
    }
    doneBytes += f.size;
    if (xhr.status === 200) {
      document.getElementById('pf-' + i).style.width = '100%';
      document.getElementById('pf-' + i).classList.add('done');
      document.getElementById('pct-' + i).textContent = '100%';
      setSt(i, '✓ Uploaded', 'done');
      uploadOne(i + 1);
    } else {
      setSt(i, '✗ Failed', 'err');
      uploadOne(i + 1);
    }
  });

  xhr.addEventListener('error', function() {
    setSt(i, '✗ Network error', 'err');
    uploadOne(i + 1);
  });

  xhr.open('POST', '/upload/' + UPLOAD_DIR);
  xhr.send(fd);
}

function setSt(i, text, cls) {
  var el = document.getElementById('st-' + i);
  var fi = document.getElementById('fi-' + i);
  el.textContent = text;
  fi.className = 'fi' + (cls ? ' ' + cls : '');
}

var _conflictIndex = -1;
var _conflictFile = null;

function showConflict(name, suggested, idx, file) {
  _conflictIndex = idx;
  _conflictFile = file;
  document.getElementById('m-name').textContent = name;
  document.getElementById('overlay').classList.add('show');
  setSt(idx, '⚠ Conflict', '');
}

function resolveConflict(action) {
  document.getElementById('overlay').classList.remove('show');
  var idx = _conflictIndex;
  var f = _conflictFile;
  if (action === 'skip') {
    doneBytes += f.size;
    setSt(idx, '— Skipped', '');
    uploadOne(idx + 1);
    return;
  }
  // Re-upload with chosen action
  var fd = new FormData();
  fd.append('files', f, f.name);
  var startTime = Date.now();
  setSt(idx, 'Uploading…', '');
  var xhr2 = new XMLHttpRequest();
  xhr2.upload.addEventListener('progress', function(e) {
    if (!e.lengthComputable) return;
    var pct = Math.round(e.loaded / e.total * 100);
    var speed = e.loaded / ((Date.now() - startTime) / 1000 || 0.001);
    document.getElementById('pf-' + idx).style.width = pct + '%';
    document.getElementById('pct-' + idx).textContent = pct + '%';
    setSt(idx, fmt(speed) + '/s', '');
  });
  xhr2.addEventListener('load', function() {
    doneBytes += f.size;
    if (xhr2.status === 200) {
      document.getElementById('pf-' + idx).style.width = '100%';
      document.getElementById('pf-' + idx).classList.add('done');
      document.getElementById('pct-' + idx).textContent = '100%';
      setSt(idx, '✓ Uploaded', 'done');
    } else {
      setSt(idx, '✗ Failed', 'err');
    }
    uploadOne(idx + 1);
  });
  xhr2.addEventListener('error', function() {
    setSt(idx, '✗ Network error', 'err');
    uploadOne(idx + 1);
  });
  xhr2.open('POST', '/upload/' + UPLOAD_DIR + '?action=' + action);
  xhr2.send(fd);
}

// drag-and-drop
var drop = document.getElementById('drop');
drop.addEventListener('dragover', function(e) { e.preventDefault(); e.stopPropagation(); drop.classList.add('over'); });
drop.addEventListener('dragleave', function() { drop.classList.remove('over'); });
drop.addEventListener('drop', function(e) {
  e.preventDefault();
  e.stopPropagation();
  drop.classList.remove('over');
  onPick(e.dataTransfer.files);
});
</script>
</body>
</html>''';

    return Response.ok(html, headers: {'content-type': 'text/html'});
  }

  String _buildBreadcrumb(String rel) {
    if (rel == '.') return '<a href="/browse">Home</a>';
    final parts = p.split(rel);
    final buf = StringBuffer('<a href="/browse">Home</a>');
    for (var i = 0; i < parts.length; i++) {
      final subParts = parts.sublist(0, i + 1);
      final subRel = p.joinAll(subParts);
      buf.write(
          ' / <a href="/browse/${Uri.encodeComponent(subRel)}">${parts[i]}</a>');
    }
    return buf.toString();
  }

  Response _handleDownload(Request req, String relPath) {
    final fullPath = p.join(_serveDir!, Uri.decodeComponent(relPath));
    final file = File(fullPath);
    if (!file.existsSync()) return Response.notFound('File not found');

    final mime = lookupMimeType(fullPath) ?? 'application/octet-stream';
    final name = p.basename(fullPath);
    return Response.ok(
      file.openRead(),
      headers: {
        'content-type': mime,
        'content-length': file.lengthSync().toString(),
        'content-disposition': 'attachment; filename="$name"',
      },
    );
  }

  Future<Response> _handleUpload(Request req) =>
      _handleUploadToDir(req, '');

  Future<Response> _handleUploadToDir(Request req, String dir) async {
    try {
      final contentType = req.headers['content-type'] ?? '';
      final boundary = _extractBoundary(contentType);
      if (boundary == null) {
        return Response.badRequest(body: 'No boundary in multipart');
      }

      final destDir = p.join(_serveDir!, Uri.decodeComponent(dir));
      Directory(destDir).createSync(recursive: true);

      final action = req.url.queryParameters['action']; // 'overwrite' | 'keepboth'

      final bytes = await req.read().toList();
      final body = bytes.expand((b) => b).toList();

      final result = _parseAndSaveMultipart(body, boundary, destDir, action: action);

      if (result.conflict != null) {
        final suggested = _nextAvailableName(destDir, result.conflict!);
        return Response(409,
          body: jsonEncode({'conflict': result.conflict, 'suggested': suggested}),
          headers: {'content-type': 'application/json'});
      }

      for (final path in result.saved) {
        onFileReceived?.call(path);
      }

      return Response.ok('{"ok":true}',
          headers: {'content-type': 'application/json'});
    } catch (e) {
      return Response.internalServerError(body: 'Upload error: $e');
    }
  }

  String _nextAvailableName(String dir, String filename) {
    final ext = p.extension(filename);
    final base = p.basenameWithoutExtension(filename);
    var i = 1;
    while (File(p.join(dir, '$base ($i)$ext')).existsSync()) i++;
    return '$base ($i)$ext';
  }

  String? _extractBoundary(String contentType) {
    final match = RegExp(r'boundary="?([^\s;"]+)"?').firstMatch(contentType);
    return match?.group(1);
  }

  _UploadResult _parseAndSaveMultipart(
      List<int> body, String boundary, String destDir, {String? action}) {
    final sep = '--$boundary'.codeUnits;
    final saved = <String>[];

    int findSeq(List<int> data, List<int> seq, int start) {
      outer:
      for (var i = start; i <= data.length - seq.length; i++) {
        for (var j = 0; j < seq.length; j++) {
          if (data[i + j] != seq[j]) continue outer;
        }
        return i;
      }
      return -1;
    }

    var pos = findSeq(body, sep, 0);
    while (pos != -1) {
      pos += sep.length;
      if (pos + 2 > body.length) break;
      if (body[pos] == 45 && body[pos + 1] == 45) break;
      pos += 2;

      final headerEnd = findSeq(body, [13, 10, 13, 10], pos);
      if (headerEnd == -1) break;
      final headerStr = String.fromCharCodes(body.sublist(pos, headerEnd));

      String? filename;
      for (final line in headerStr.split('\r\n')) {
        final m = RegExp(
          r'''filename\*?=(?:UTF-8'')?["']?([^"';\r\n]+)["']?''',
          caseSensitive: false,
        ).firstMatch(line);
        if (m != null) {
          filename = Uri.decodeFull(m.group(1)!.trim());
          break;
        }
      }

      pos = headerEnd + 4;
      final nextSep = findSeq(body, sep, pos);
      if (nextSep == -1) break;

      final fileData = body.sublist(pos, nextSep - 2);

      if (filename != null && filename.isNotEmpty && fileData.isNotEmpty) {
        final safeName = p.basename(filename);
        final destFile = File(p.join(destDir, safeName));

        if (destFile.existsSync() && action == null) {
          return _UploadResult(saved: saved, conflict: safeName);
        }

        final String finalDest;
        if (action == 'keepboth') {
          finalDest = p.join(destDir, _nextAvailableName(destDir, safeName));
        } else {
          finalDest = destFile.path;
          if (destFile.existsSync()) destFile.deleteSync();
        }

        File(finalDest).writeAsBytesSync(fileData);
        saved.add(finalDest);
      }

      pos = nextSep;
    }
    return _UploadResult(saved: saved);
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)}GB';
  }
}

class _UploadResult {
  final List<String> saved;
  final String? conflict;
  const _UploadResult({required this.saved, this.conflict});
}
