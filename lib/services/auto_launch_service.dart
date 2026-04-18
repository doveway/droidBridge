import 'dart:io';
import 'package:path/path.dart' as p;

class AutoLaunchService {
  static const _label = 'uk.co.coderholics.droidbridge.device-watcher';
  static const _appName = 'droidBridge';

  static String get _home => Platform.environment['HOME'] ?? '';
  static String get _plistPath =>
      p.join(_home, 'Library', 'LaunchAgents', '$_label.plist');
  static String get _scriptPath => p.join(
      _home, 'Library', 'Application Support', 'droidBridge', 'droidbridge_watcher.sh');

  Future<bool> isEnabled() async => File(_plistPath).existsSync();

  Future<void> enable() async {
    // Remove old plist/script from previous naming if present.
    const _oldLabel = 'com.droidbridge.app.device-watcher';
    final oldPlist = p.join(_home, 'Library', 'LaunchAgents', '$_oldLabel.plist');
    final oldScript = p.join(_home, 'Library', 'Application Support',
        'droidBridge', 'watch_device.sh');
    if (File(oldPlist).existsSync()) {
      await Process.run('launchctl', ['unload', oldPlist]);
      await File(oldPlist).delete();
    }
    if (File(oldScript).existsSync()) await File(oldScript).delete();

    final adb = await _findAdb();

    // Write watcher script — waits for device, opens app, waits for disconnect,
    // then exits so launchd KeepAlive restarts it cleanly for the next connection.
    final script = '''#!/bin/bash
ADB="$adb"
APP_NAME="$_appName"

"\$ADB" wait-for-device 2>/dev/null || exit 1

if ! pgrep -x "\$APP_NAME" > /dev/null 2>&1; then
  open -a "\$APP_NAME"
fi

# Wait for device to disconnect before exiting, so launchd doesn't tight-loop.
while "\$ADB" devices 2>/dev/null | grep -qE "^[^*].*\\tdevice\$"; do
  sleep 3
done
''';

    final scriptDir = File(_scriptPath).parent;
    if (!scriptDir.existsSync()) scriptDir.createSync(recursive: true);
    await File(_scriptPath).writeAsString(script);
    await Process.run('chmod', ['+x', _scriptPath]);

    final plist = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$_label</string>
  <key>ProgramArguments</key>
  <array>
    <string>$_scriptPath</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>ThrottleInterval</key>
  <integer>2</integer>
</dict>
</plist>''';

    await File(_plistPath).writeAsString(plist);

    // Unload first in case a stale copy is registered.
    await Process.run('launchctl', ['unload', _plistPath]);
    final result = await Process.run('launchctl', ['load', _plistPath]);
    if (result.exitCode != 0) {
      throw Exception('launchctl load failed: ${result.stderr}');
    }
  }

  Future<void> disable() async {
    if (File(_plistPath).existsSync()) {
      await Process.run('launchctl', ['unload', _plistPath]);
      await File(_plistPath).delete();
    }
  }

  static const _adbPaths = [
    '/opt/homebrew/bin/adb',
    '/usr/local/bin/adb',
    '/usr/bin/adb',
  ];

  Future<String> _findAdb() async {
    for (final shell in ['/bin/zsh', '/bin/bash']) {
      try {
        final r = await Process.run(shell, ['-l', '-c', 'which adb']);
        final path = (r.stdout as String).trim();
        if (path.isNotEmpty && !path.contains('not found')) return path;
      } catch (_) {}
    }
    for (final path in _adbPaths) {
      if (File(path).existsSync()) return path;
    }
    throw Exception('adb not found — install android-platform-tools first.');
  }
}
