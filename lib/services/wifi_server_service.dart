import 'dart:async';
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
    final breadcrumb = _buildBreadcrumb(rel);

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
        rows.write(
            '<tr><td><a href="/browse/$encRel">📁 $name</a></td><td>—</td><td>Dir</td></tr>');
      } else if (entry is File) {
        final size = _formatSize(entry.lengthSync());
        final mime = lookupMimeType(entry.path) ?? 'file';
        rows.write(
            '<tr><td><a href="/download/$encRel" download>📄 $name</a></td><td>$size</td><td>$mime</td></tr>');
      }
    }

    final html = '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>droidBridge</title>
  <style>
    body { font-family: -apple-system, sans-serif; max-width: 900px; margin: 0 auto; padding: 16px; background: #f5f5f5; }
    h1 { color: #1a73e8; }
    .breadcrumb { color: #555; margin-bottom: 12px; }
    table { width: 100%; border-collapse: collapse; background: white; border-radius: 8px; overflow: hidden; box-shadow: 0 1px 4px rgba(0,0,0,.1); }
    th { background: #1a73e8; color: white; padding: 10px 14px; text-align: left; }
    td { padding: 10px 14px; border-bottom: 1px solid #eee; }
    tr:last-child td { border-bottom: none; }
    tr:hover td { background: #f0f7ff; }
    a { color: #1a73e8; text-decoration: none; }
    a:hover { text-decoration: underline; }
    .upload { margin: 20px 0; background: white; padding: 16px; border-radius: 8px; box-shadow: 0 1px 4px rgba(0,0,0,.1); }
    input[type=file] { margin: 8px 0; }
    button { background: #1a73e8; color: white; border: none; padding: 8px 20px; border-radius: 4px; cursor: pointer; font-size: 14px; }
    button:hover { background: #1558b0; }
  </style>
</head>
<body>
  <h1>📱 droidBridge</h1>
  <div class="breadcrumb">$breadcrumb</div>
  <div class="upload">
    <strong>Upload files to this folder from your Android:</strong>
    <form action="/upload/${Uri.encodeComponent(rel == '.' ? '' : rel)}" method="post" enctype="multipart/form-data">
      <input type="file" name="files" multiple><br>
      <button type="submit">Upload</button>
    </form>
  </div>
  <table>
    <thead><tr><th>Name</th><th>Size</th><th>Type</th></tr></thead>
    <tbody>$rows</tbody>
  </table>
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

      final bytes = await req.read().toList();
      final body = bytes.expand((b) => b).toList();

      final saved = _parseAndSaveMultipart(body, boundary, destDir);

      return Response.ok(
        '<html><body><p>Uploaded $saved file(s). '
        '<a href="/browse/${Uri.encodeComponent(dir)}">Back</a></p></body></html>',
        headers: {'content-type': 'text/html'},
      );
    } catch (e) {
      return Response.internalServerError(body: 'Upload error: $e');
    }
  }

  String? _extractBoundary(String contentType) {
    final match = RegExp(r'boundary=([^\s;]+)').firstMatch(contentType);
    return match?.group(1);
  }

  int _parseAndSaveMultipart(
      List<int> body, String boundary, String destDir) {
    final sep = '--$boundary'.codeUnits;
    int count = 0;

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
      if (body[pos] == 45 && body[pos + 1] == 45) break; // '--'
      pos += 2; // skip \r\n

      // Read headers
      final headerEnd = findSeq(body, [13, 10, 13, 10], pos);
      if (headerEnd == -1) break;
      final headerStr =
          String.fromCharCodes(body.sublist(pos, headerEnd));

      String? filename;
      for (final line in headerStr.split('\r\n')) {
        final match =
            RegExp(r'filename="([^"]*)"', caseSensitive: false).firstMatch(line);
        if (match != null) filename = match.group(1);
      }

      pos = headerEnd + 4;
      final nextSep = findSeq(body, sep, pos);
      if (nextSep == -1) break;

      final fileData = body.sublist(pos, nextSep - 2); // strip trailing \r\n

      if (filename != null && filename.isNotEmpty && fileData.isNotEmpty) {
        final safeName = p.basename(filename);
        File(p.join(destDir, safeName)).writeAsBytesSync(fileData);
        count++;
      }

      pos = nextSep;
    }
    return count;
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
