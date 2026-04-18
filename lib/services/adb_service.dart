import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../models/android_file.dart';

class AdbService {
  static const _adbPaths = [
    '/opt/homebrew/bin/adb',
    '/usr/local/bin/adb',
    '/usr/bin/adb',
    '/opt/android-sdk/platform-tools/adb',
    '/usr/local/android-sdk/platform-tools/adb',
  ];

  String? _adbBin;

  Future<String> get adb async {
    if (_adbBin != null) return _adbBin!;

    // Try `which adb` via a login shell so the user's PATH is fully loaded
    for (final shell in ['/bin/zsh', '/bin/bash']) {
      try {
        final which = await Process.run(shell, ['-l', '-c', 'which adb']);
        final path = (which.stdout as String).trim();
        if (path.isNotEmpty && !path.contains('not found')) {
          final test = await Process.run(path, ['version']);
          if (test.exitCode == 0) {
            _adbBin = path;
            return _adbBin!;
          }
        }
      } catch (_) {}
    }

    // Fall back to hard-coded known paths
    for (final candidate in _adbPaths) {
      try {
        final result = await Process.run(candidate, ['version']);
        if (result.exitCode == 0) {
          _adbBin = candidate;
          return _adbBin!;
        }
      } catch (_) {}
    }

    throw Exception(
        'adb not found. Install Android platform-tools:\n'
        '  brew install android-platform-tools\n\n'
        'Then reconnect your Android device.');
  }

  /// Returns list of connected device serials.
  Future<List<String>> listDevices() async {
    final bin = await adb;
    final result = await Process.run(bin, ['devices']);
    final lines = (result.stdout as String).split('\n');
    final devices = <String>[];
    for (final line in lines.skip(1)) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.length >= 2 && parts[1] == 'device') {
        devices.add(parts[0]);
      }
    }
    return devices;
  }

  /// Lists files in [remotePath] on [device].
  Future<List<AndroidFile>> listFiles(String device, String remotePath) async {
    final bin = await adb;
    final result = await Process.run(
      bin,
      ['-s', device, 'shell', 'ls', '-la', remotePath],
    );
    final stdout = result.stdout as String;
    final lines = stdout.split('\n');
    final files = <AndroidFile>[];

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty ||
          trimmed.startsWith('total') ||
          trimmed.startsWith('//')) continue;

      final parts = trimmed.split(RegExp(r'\s+'));
      if (parts.length < 8) continue;

      final perms = parts[0];
      final isDir = perms.startsWith('d');
      final isLink = perms.startsWith('l');
      final sizeStr = parts[4];
      final size = int.tryParse(sizeStr) ?? -1;

      String name = parts.sublist(7).join(' ');
      if (isLink && name.contains(' -> ')) {
        name = name.split(' -> ').first;
      }

      if (name == '.' || name == '..') continue;

      final fullPath = remotePath.endsWith('/')
          ? '$remotePath$name'
          : '$remotePath/$name';

      files.add(AndroidFile(
        name: name,
        path: fullPath,
        isDirectory: isDir || isLink,
        size: size,
        permissions: perms,
        modified: parts.sublist(5, 7).join(' '),
      ));
    }

    files.sort((a, b) {
      if (a.isDirectory && !b.isDirectory) return -1;
      if (!a.isDirectory && b.isDirectory) return 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return files;
  }

  /// Push a local file to Android.
  Future<void> pushFile(
    String device,
    String localPath,
    String remotePath, {
    void Function(int sent, int total)? onProgress,
    CancelToken? cancel,
  }) async {
    final bin = await adb;
    final totalBytes = File(localPath).lengthSync();

    final process = await Process.start(
      bin,
      ['-s', device, 'push', localPath, remotePath],
    );

    if (cancel != null) {
      cancel._onCancel = () => process.kill();
    }

    final timer = Timer.periodic(const Duration(milliseconds: 300), (_) async {
      if (onProgress == null) return;
      try {
        final r = await Process.run(
          bin,
          ['-s', device, 'shell', 'stat', '-c', '%s', remotePath],
        );
        final sent = int.tryParse((r.stdout as String).trim()) ?? 0;
        onProgress(sent, totalBytes);
      } catch (_) {}
    });

    final exitCode = await process.exitCode;
    timer.cancel();

    if (exitCode != 0) {
      final err =
          await process.stderr.transform(const SystemEncoding().decoder).join();
      throw Exception('adb push failed: $err');
    }
    onProgress?.call(totalBytes, totalBytes);

    // Register the file in Android's MediaStore so it appears in
    // Downloads, Recent Files, and all category views.
    await _registerInMediaStore(device, remotePath);
  }

  /// Registers a pushed file in Android's MediaStore so it appears in
  /// Samsung My Files → Recent files, Downloads, Images, Documents, etc.
  Future<void> _registerInMediaStore(String device, String filePath) async {
    final bin = await adb;
    final fileName = filePath.split('/').last;
    final mimeType = _mimeFromPath(fileName);
    final parentDir = filePath.substring(0, filePath.lastIndexOf('/'));

    // Touch the file so its mtime is now (adb push preserves Mac timestamps).
    try {
      await Process.run(bin, ['-s', device, 'shell', 'touch', filePath]);
    } catch (_) {}

    // Get current Unix timestamp and file size from the device.
    String nowSec = '';
    String fileSize = '0';
    try {
      final r = await Process.run(bin, ['-s', device, 'shell', 'date', '+%s']);
      nowSec = (r.stdout as String).trim();
    } catch (_) {}
    try {
      final r = await Process.run(
          bin, ['-s', device, 'shell', 'stat', '-c', '%s', filePath]);
      fileSize = (r.stdout as String).trim();
    } catch (_) {}

    // Delete any stale MediaStore entry across all collections.
    // Android only sets date_added = now when creating a NEW entry;
    // rescanning an existing entry never updates date_added.
    for (final uri in [
      'content://media/external/file',
      _collectionUri(mimeType),
    ]) {
      try {
        await Process.run(bin, [
          '-s', device, 'shell',
          'content', 'delete',
          '--uri', uri,
          '--where', "_data='$filePath'",
        ]);
      } catch (_) {}
    }

    // Derive relative_path (e.g. "Download/") for Android 10+ MediaStore.
    const _base = '/storage/emulated/0/';
    String relativePath = 'Download/';
    if (filePath.startsWith(_base)) {
      final rest = filePath.substring(_base.length);
      final lastSlash = rest.lastIndexOf('/');
      if (lastSlash != -1) relativePath = rest.substring(0, lastSlash + 1);
    }

    // Direct MediaStore insert with date_added = now.
    // This mirrors what Android apps do via MediaScannerConnection.scanFile()
    // / ContentValues — the most reliable way to appear at top of Recent.
    if (nowSec.isNotEmpty) {
      final collectionUri = _collectionUri(mimeType);
      final isDownload = collectionUri.contains('downloads');
      try {
        await Process.run(bin, [
          '-s', device, 'shell',
          'content', 'insert',
          '--uri', collectionUri,
          '--bind', '_display_name:s:$fileName',
          '--bind', '_data:s:$filePath',
          '--bind', 'relative_path:s:$relativePath',
          '--bind', 'mime_type:s:$mimeType',
          '--bind', 'date_added:i:$nowSec',
          '--bind', 'date_modified:i:$nowSec',
          '--bind', '_size:i:$fileSize',
          '--bind', 'is_pending:i:0',
          if (isDownload) ...['--bind', 'is_download:i:1'],
        ]);
      } catch (_) {}

      // If insert failed (entry already existed), update timestamps directly so
      // the file rises to the top of Recent Files.
      try {
        await Process.run(bin, [
          '-s', device, 'shell',
          'content', 'update',
          '--uri', 'content://media/external/file',
          '--where', "_data='$filePath'",
          '--bind', 'date_added:i:$nowSec',
          '--bind', 'date_modified:i:$nowSec',
        ]);
      } catch (_) {}
    }

    // cmd media scan as backup — creates a fresh entry (with date_added = now)
    // if the direct insert above was blocked by scoped storage restrictions.
    try {
      await Process.run(bin, [
        '-s', device, 'shell', 'cmd', 'media', 'scan', filePath,
      ]);
    } catch (_) {}

    // Scan parent directory so the folder view also refreshes.
    try {
      await Process.run(bin, [
        '-s', device, 'shell', 'cmd', 'media', 'scan', parentDir,
      ]);
    } catch (_) {}

    // Legacy broadcast — Android < 10 fallback.
    try {
      await Process.run(bin, [
        '-s', device, 'shell',
        'am', 'broadcast',
        '-a', 'android.intent.action.MEDIA_SCANNER_SCAN_FILE',
        '-d', 'file://$filePath',
      ]);
    } catch (_) {}

    // Second scan after delay — Samsung's media provider can be slow to commit.
    await Future.delayed(const Duration(milliseconds: 1000));
    try {
      await Process.run(bin, [
        '-s', device, 'shell', 'cmd', 'media', 'scan', filePath,
      ]);
    } catch (_) {}
  }

  /// Returns the MediaStore collection URI for a given MIME type.
  String _collectionUri(String mimeType) {
    if (mimeType.startsWith('image/')) {
      return 'content://media/external/images/media';
    }
    if (mimeType.startsWith('video/')) {
      return 'content://media/external/video/media';
    }
    if (mimeType.startsWith('audio/')) {
      return 'content://media/external/audio/media';
    }
    return 'content://media/external/downloads';
  }

  String _mimeFromPath(String fileName) {
    final ext = fileName.contains('.')
        ? fileName.split('.').last.toLowerCase()
        : '';
    return switch (ext) {
      'pdf'  => 'application/pdf',
      'doc'  => 'application/msword',
      'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'xls'  => 'application/vnd.ms-excel',
      'xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'ppt'  => 'application/vnd.ms-powerpoint',
      'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      'txt'  => 'text/plain',
      'jpg' || 'jpeg' => 'image/jpeg',
      'png'  => 'image/png',
      'gif'  => 'image/gif',
      'webp' => 'image/webp',
      'heic' => 'image/heic',
      'mp4'  => 'video/mp4',
      'mkv'  => 'video/x-matroska',
      'mov'  => 'video/quicktime',
      'avi'  => 'video/x-msvideo',
      'mp3'  => 'audio/mpeg',
      'aac'  => 'audio/aac',
      'flac' => 'audio/flac',
      'wav'  => 'audio/wav',
      'zip'  => 'application/zip',
      'apk'  => 'application/vnd.android.package-archive',
      _      => 'application/octet-stream',
    };
  }

  /// Pull a file from Android to local.
  Future<void> pullFile(
    String device,
    String remotePath,
    String localPath, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancel,
  }) async {
    final bin = await adb;

    int totalBytes = 0;
    try {
      final r = await Process.run(
        bin,
        ['-s', device, 'shell', 'stat', '-c', '%s', remotePath],
      );
      totalBytes = int.tryParse((r.stdout as String).trim()) ?? 0;
    } catch (_) {}

    final process = await Process.start(
      bin,
      ['-s', device, 'pull', remotePath, localPath],
    );

    if (cancel != null) {
      cancel._onCancel = () => process.kill();
    }

    final timer = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (onProgress == null) return;
      try {
        final received = File(localPath).lengthSync();
        onProgress(received, totalBytes);
      } catch (_) {}
    });

    final exitCode = await process.exitCode;
    timer.cancel();

    if (exitCode != 0) {
      final err =
          await process.stderr.transform(const SystemEncoding().decoder).join();
      throw Exception('adb pull failed: $err');
    }
    onProgress?.call(totalBytes, totalBytes);
  }

  /// Create directory on Android.
  Future<void> mkdir(String device, String remotePath) async {
    final bin = await adb;
    await Process.run(bin, ['-s', device, 'shell', 'mkdir', '-p', remotePath]);
  }

  /// Delete file/dir on Android.
  Future<void> delete(String device, String remotePath,
      {bool recursive = false}) async {
    final bin = await adb;
    final args = recursive
        ? ['-s', device, 'shell', 'rm', '-rf', remotePath]
        : ['-s', device, 'shell', 'rm', remotePath];
    await Process.run(bin, args);
  }

  /// Get device model name.
  Future<String> getDeviceName(String device) async {
    final bin = await adb;
    final r = await Process.run(
      bin,
      ['-s', device, 'shell', 'getprop', 'ro.product.model'],
    );
    final name = (r.stdout as String).trim();
    return name.isNotEmpty ? name : device;
  }

  /// Push an entire directory recursively.
  Future<void> pushDirectory(
    String device,
    String localDir,
    String remoteDir, {
    void Function(String currentFile, int fileIndex, int totalFiles)? onFile,
    CancelToken? cancel,
  }) async {
    final dir = Directory(localDir);
    final entries = dir.listSync(recursive: true).whereType<File>().toList();
    final total = entries.length;

    await mkdir(device, remoteDir);

    for (var i = 0; i < entries.length; i++) {
      if (cancel?.isCancelled == true) break;
      final file = entries[i];
      final rel = p.relative(file.path, from: localDir);
      final remotePath = '$remoteDir/$rel';
      final remoteParent = p.dirname(remotePath);
      await mkdir(device, remoteParent);
      onFile?.call(file.path, i + 1, total);
      await pushFile(device, file.path, remotePath, cancel: cancel);
    }
  }
}

class CancelToken {
  bool isCancelled = false;
  void Function()? _onCancel;

  void cancel() {
    isCancelled = true;
    _onCancel?.call();
  }
}
