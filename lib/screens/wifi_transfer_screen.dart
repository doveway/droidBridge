import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/wifi_server_service.dart';

class WifiTransferScreen extends StatefulWidget {
  const WifiTransferScreen({super.key});

  @override
  State<WifiTransferScreen> createState() => _WifiTransferScreenState();
}

class _WifiTransferScreenState extends State<WifiTransferScreen> {
  final _server = WifiServerService();
  bool _starting = false;
  String? _error;
  final List<String> _receivedFiles = [];
  List<String> _recentDirs = [];

  static const _prefsKey = 'wifi_recent_dirs';
  static const _maxRecent = 5;

  @override
  void initState() {
    super.initState();
    _server.onFileReceived = (path) {
      if (mounted) setState(() => _receivedFiles.insert(0, path));
    };
    _loadRecentDirs();
  }

  Future<void> _loadRecentDirs() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _recentDirs = prefs.getStringList(_prefsKey) ?? [];
      });
    }
  }

  Future<void> _saveRecentDir(String dir) async {
    final updated = [dir, ..._recentDirs.where((d) => d != dir)]
        .take(_maxRecent)
        .toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefsKey, updated);
    if (mounted) setState(() => _recentDirs = updated);
  }

  @override
  void dispose() {
    _server.stop();
    super.dispose();
  }

  Future<void> _toggle() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      if (_server.isRunning) {
        await _server.stop();
      } else {
        await _server.start();
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _changeDir() async {
    final dir = await FilePicker.platform
        .getDirectoryPath(dialogTitle: 'Choose folder to share');
    if (dir == null) return;
    await _useDir(dir);
  }

  Future<void> _useDir(String dir) async {
    final wasRunning = _server.isRunning;
    if (wasRunning) await _server.stop();
    await _server.start(directory: dir);
    await _saveRecentDir(dir);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isRunning = _server.isRunning;
    final url = _server.serverUrl;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(40),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: isRunning
                            ? [const Color(0xFF22C55E), const Color(0xFF16A34A)]
                            : [scheme.surfaceContainerHighest,
                                scheme.surfaceContainerHighest],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: isRunning
                          ? [
                              BoxShadow(
                                  color: const Color(0xFF22C55E).withAlpha(100),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4))
                            ]
                          : null,
                    ),
                    child: Icon(Icons.wifi_rounded,
                        color: isRunning
                            ? Colors.white
                            : scheme.onSurface.withAlpha(100),
                        size: 22),
                  ),
                  const SizedBox(width: 14),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('WiFi Transfer',
                          style: TextStyle(
                              fontSize: 20, fontWeight: FontWeight.w700)),
                      Text(
                        isRunning ? 'Server is running' : 'Server is stopped',
                        style: TextStyle(
                            fontSize: 12,
                            color: isRunning
                                ? const Color(0xFF22C55E)
                                : scheme.onSurface.withAlpha(100)),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 32),

              // URL card
              if (isRunning && url != null) ...[
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: const Color(0xFF22C55E).withAlpha(60)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Open on your Android browser',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface.withAlpha(140))),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: scheme.surface,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: SelectableText(
                                url,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  fontFamily: 'monospace',
                                  color: Color(0xFF6C63FF),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _IconAction(
                            icon: Icons.copy_rounded,
                            tooltip: 'Copy',
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: url));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: const Text('URL copied'),
                                  behavior: SnackBarBehavior.floating,
                                  width: 180,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10)),
                                ),
                              );
                            },
                          ),
                          const SizedBox(width: 6),
                          _IconAction(
                            icon: Icons.open_in_browser_rounded,
                            tooltip: 'Open in browser',
                            onTap: () => launchUrl(Uri.parse(url)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Icon(Icons.info_outline_rounded,
                              size: 13, color: scheme.primary),
                          const SizedBox(width: 6),
                          Text(
                            'Mac and Android must be on the same WiFi network',
                            style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurface.withAlpha(120)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Folder card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF6C63FF).withAlpha(25),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.folder_rounded,
                          size: 18, color: Color(0xFF6C63FF)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Shared folder',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.onSurface.withAlpha(120))),
                          Text(
                            _server.serveDirectory ?? 'Not set — choose a folder',
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w500),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: _changeDir,
                      child: const Text('Change'),
                    ),
                  ],
                ),
              ),

              if (_recentDirs.isNotEmpty) ...[
                const SizedBox(height: 10),
                _buildRecentDirs(scheme),
              ],

              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline_rounded,
                          size: 16, color: scheme.onErrorContainer),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_error!,
                            style: TextStyle(
                                fontSize: 12,
                                color: scheme.onErrorContainer)),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 24),

              // Action buttons
              Row(
                children: [
                  FilledButton.icon(
                    onPressed: _starting ? null : _toggle,
                    icon: _starting
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : Icon(isRunning ? Icons.stop_rounded : Icons.play_arrow_rounded,
                            size: 18),
                    label: Text(isRunning ? 'Stop Server' : 'Start Server'),
                    style: FilledButton.styleFrom(
                      backgroundColor:
                          isRunning ? scheme.error : const Color(0xFF6C63FF),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  if (!isRunning) ...[
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: _changeDir,
                      icon: const Icon(Icons.folder_open_rounded, size: 16),
                      label: const Text('Choose Folder'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ],
                ],
              ),

              if (_receivedFiles.isNotEmpty) ...[
                const SizedBox(height: 24),
                _buildReceivedFiles(scheme),
              ],
              const SizedBox(height: 40),
              _buildHowItWorks(scheme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecentDirs(ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Recent folders',
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface.withAlpha(120))),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: _recentDirs.map((dir) {
            final name = dir.split('/').last;
            final isCurrent = dir == _server.serveDirectory;
            return GestureDetector(
              onTap: () => _useDir(dir),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: isCurrent
                      ? const Color(0xFF6C63FF).withAlpha(40)
                      : scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isCurrent
                        ? const Color(0xFF6C63FF).withAlpha(120)
                        : Colors.transparent,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.folder_rounded,
                        size: 13,
                        color: isCurrent
                            ? const Color(0xFF6C63FF)
                            : scheme.onSurface.withAlpha(140)),
                    const SizedBox(width: 5),
                    Text(name,
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: isCurrent
                                ? const Color(0xFF6C63FF)
                                : scheme.onSurface.withAlpha(180))),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildReceivedFiles(ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Received files',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface.withAlpha(160))),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: _receivedFiles.map((path) {
              final name = path.split('/').last;
              return ListTile(
                leading: Icon(Icons.insert_drive_file_rounded,
                    size: 18, color: scheme.primary),
                title: Text(name,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w500)),
                subtitle: Text(path,
                    style: TextStyle(
                        fontSize: 11, color: scheme.onSurface.withAlpha(100)),
                    overflow: TextOverflow.ellipsis),
                trailing: IconButton(
                  icon: const Icon(Icons.folder_open_rounded, size: 16),
                  tooltip: 'Reveal in Finder',
                  onPressed: () => Process.run('open', ['-R', path]),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildHowItWorks(ColorScheme scheme) {
    final steps = [
      (Icons.wifi_rounded, 'Same network',
          'Connect Mac and Android to the same WiFi'),
      (Icons.play_circle_rounded, 'Start server',
          'Click "Start Server" to begin sharing'),
      (Icons.phone_android_rounded, 'Open browser',
          'On Android, open the URL shown above'),
      (Icons.swap_horiz_rounded, 'Transfer',
          'Browse, download, and upload files freely'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('How it works',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface.withAlpha(160))),
        const SizedBox(height: 14),
        Row(
          children: steps.asMap().entries.map((e) {
            final idx = e.key;
            final step = e.value;
            return Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          Icon(step.$1,
                              size: 22, color: scheme.primary),
                          const SizedBox(height: 8),
                          Text(step.$2,
                              style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600),
                              textAlign: TextAlign.center),
                          const SizedBox(height: 4),
                          Text(step.$3,
                              style: TextStyle(
                                  fontSize: 10,
                                  color: scheme.onSurface.withAlpha(120)),
                              textAlign: TextAlign.center),
                        ],
                      ),
                    ),
                  ),
                  if (idx < steps.length - 1)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Icon(Icons.arrow_forward_rounded,
                          size: 14,
                          color: scheme.onSurface.withAlpha(60)),
                    ),
                ],
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _IconAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _IconAction(
      {required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 16, color: scheme.onSurface.withAlpha(160)),
        ),
      ),
    );
  }
}
