import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import '../models/android_file.dart';
import '../services/adb_service.dart';
import '../widgets/file_list_tile.dart';
import '../widgets/transfer_progress_card.dart';

enum _SortBy { date, name, type, size }

// Common Android bookmark paths
const _androidBookmarks = [
  ('Internal Storage', '/storage/emulated/0', Icons.phone_android_rounded),
  ('DCIM / Camera', '/storage/emulated/0/DCIM', Icons.photo_camera_rounded),
  ('Downloads', '/storage/emulated/0/Download', Icons.download_rounded),
  ('Documents', '/storage/emulated/0/Documents', Icons.description_rounded),
  ('Music', '/storage/emulated/0/Music', Icons.music_note_rounded),
  ('Videos', '/storage/emulated/0/Movies', Icons.video_library_rounded),
  ('WhatsApp', '/storage/emulated/0/WhatsApp', Icons.chat_rounded),
  ('Root /', '/', Icons.folder_special_rounded),
];

class UsbTransferScreen extends StatefulWidget {
  const UsbTransferScreen({super.key});

  @override
  State<UsbTransferScreen> createState() => _UsbTransferScreenState();
}

class _UsbTransferScreenState extends State<UsbTransferScreen> {
  final _adb = AdbService();

  List<String> _devices = [];
  String? _selectedDevice;
  String? _deviceName;
  String? _deviceError;

  // Android side
  String _androidPath = '/storage/emulated/0';
  List<AndroidFile> _androidFiles = [];
  bool _loadingAndroid = false;
  String? _androidError;
  final _androidHistory = <String>[];
  final _selectedAndroid = <String>{};

  // Mac side
  String _macPath = '';
  List<FileSystemEntity> _macFiles = [];
  bool _loadingMac = false;
  final _selectedMac = <String>{};

  // Transfers
  final _transfers = <TransferJob>[];
  final _cancelTokens = <String, CancelToken>{};
  bool _showTransfers = false;

  // Tracks paths of files just landed on Android (for highlight)
  final _recentlyTransferred = <String>{};

  // Sort & search
  _SortBy _macSort = _SortBy.date;
  _SortBy _androidSort = _SortBy.date;
  final _macSearchCtrl = TextEditingController();
  final _androidSearchCtrl = TextEditingController();

  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _macPath = Platform.environment['HOME'] ?? '/Users';
    _loadMacFiles(_macPath);
    _refreshDevices();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) => _refreshDevices());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _macSearchCtrl.dispose();
    _androidSearchCtrl.dispose();
    super.dispose();
  }

  // ── Sorted + filtered views ────────────────────────────────────────────────

  List<FileSystemEntity> get _visibleMacFiles {
    final q = _macSearchCtrl.text.toLowerCase();
    var list = _macFiles
        .where((e) =>
            q.isEmpty || p.basename(e.path).toLowerCase().contains(q))
        .toList();
    list.sort((a, b) {
      final aDir = a is Directory;
      final bDir = b is Directory;
      if (aDir != bDir) return aDir ? -1 : 1;
      switch (_macSort) {
        case _SortBy.date:
          return b.statSync().modified.compareTo(a.statSync().modified);
        case _SortBy.name:
          return p.basename(a.path).toLowerCase()
              .compareTo(p.basename(b.path).toLowerCase());
        case _SortBy.type:
          return p.extension(a.path).toLowerCase()
              .compareTo(p.extension(b.path).toLowerCase());
        case _SortBy.size:
          final as_ = a is File ? a.lengthSync() : -1;
          final bs_ = b is File ? b.lengthSync() : -1;
          return bs_.compareTo(as_);
      }
    });
    return list;
  }

  List<AndroidFile> get _visibleAndroidFiles {
    final q = _androidSearchCtrl.text.toLowerCase();
    var list = _androidFiles
        .where((f) => q.isEmpty || f.name.toLowerCase().contains(q))
        .toList();
    list.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      switch (_androidSort) {
        case _SortBy.date:
          return b.modified.compareTo(a.modified);
        case _SortBy.name:
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case _SortBy.type:
          final ae = a.name.contains('.') ? a.name.split('.').last : '';
          final be = b.name.contains('.') ? b.name.split('.').last : '';
          return ae.compareTo(be);
        case _SortBy.size:
          return b.size.compareTo(a.size);
      }
    });
    return list;
  }

  Future<void> _refreshDevices() async {
    try {
      final devices = await _adb.listDevices();
      if (!mounted) return;
      setState(() {
        _deviceError = null;
        _devices = devices;
        if (_selectedDevice != null && !devices.contains(_selectedDevice)) {
          _selectedDevice = null;
          _deviceName = null;
          _androidFiles = [];
        }
        if (_selectedDevice == null && devices.isNotEmpty) {
          _selectDevice(devices.first);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _deviceError = e.toString());
    }
  }

  Future<void> _selectDevice(String serial) async {
    setState(() => _selectedDevice = serial);
    final name = await _adb.getDeviceName(serial);
    if (!mounted) return;
    setState(() => _deviceName = name);
    _navigateAndroid('/storage/emulated/0');
  }

  Future<void> _navigateAndroid(String path) async {
    if (_selectedDevice == null) return;
    setState(() {
      _loadingAndroid = true;
      _androidError = null;
      _selectedAndroid.clear();
    });
    try {
      final files = await _adb.listFiles(_selectedDevice!, path);
      if (!mounted) return;
      setState(() {
        _androidPath = path;
        _androidFiles = files;
        _loadingAndroid = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _androidError = e.toString();
        _loadingAndroid = false;
      });
    }
  }

  Future<void> _loadMacFiles(String path) async {
    setState(() => _loadingMac = true);
    try {
      final entries = Directory(path).listSync();
      if (!mounted) return;
      setState(() {
        _macPath = path;
        _macFiles = entries
            .where((e) => !p.basename(e.path).startsWith('.'))
            .toList();
        _loadingMac = false;
        _selectedMac.clear();
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMac = false);
    }
  }

  static const _androidDownloads = '/storage/emulated/0/Download';

  // Push to the currently open Android folder
  void _pushSelected() {
    if (_selectedDevice == null || _selectedMac.isEmpty) return;
    for (final src in List.of(_selectedMac)) {
      _enqueueTransfer(src, '$_androidPath/${p.basename(src)}',
          TransferDirection.macToAndroid);
    }
    setState(() => _selectedMac.clear());
  }

  // Push directly to Android Downloads regardless of current folder
  void _pushToDownloads() {
    if (_selectedDevice == null || _selectedMac.isEmpty) return;
    for (final src in List.of(_selectedMac)) {
      _enqueueTransfer(src, '$_androidDownloads/${p.basename(src)}',
          TransferDirection.macToAndroid);
    }
    setState(() => _selectedMac.clear());
  }

  void _pullSelected() {
    if (_selectedDevice == null || _selectedAndroid.isEmpty) return;
    for (final src in List.of(_selectedAndroid)) {
      _enqueueTransfer(src, '$_macPath/${p.basename(src)}',
          TransferDirection.androidToMac);
    }
    setState(() => _selectedAndroid.clear());
  }

  void _enqueueTransfer(
      String src, String dest, TransferDirection dir) {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final job = TransferJob(
      id: id,
      sourcePath: src,
      destPath: dest,
      fileName: p.basename(src),
      direction: dir,
      status: TransferStatus.running,
    );
    final token = CancelToken();
    _cancelTokens[id] = token;
    setState(() {
      _transfers.insert(0, job);
      _showTransfers = true;
    });

    if (dir == TransferDirection.macToAndroid) {
      _runPush(job, src, dest, token);
    } else {
      _runPull(job, src, dest, token);
    }
  }

  Future<void> _runPush(
      TransferJob job, String src, String dest, CancelToken token) async {
    try {
      final total = File(src).lengthSync();
      setState(() => job.totalBytes = total);
      await _adb.pushFile(_selectedDevice!, src, dest,
          onProgress: (s, t) {
            if (!mounted) return;
            setState(() {
              job.transferredBytes = s;
              job.totalBytes = t > 0 ? t : total;
              job.progress = job.totalBytes > 0 ? s / job.totalBytes : 0;
            });
          },
          cancel: token);
      if (!mounted) return;
      setState(() {
        job.status =
            token.isCancelled ? TransferStatus.cancelled : TransferStatus.done;
        job.progress = 1.0;
      });
      if (!token.isCancelled) {
        // Navigate Android panel to wherever the file landed
        final destDir = dest.substring(0, dest.lastIndexOf('/'));
        await _navigateAndroid(destDir);

        // Highlight the new file immediately
        setState(() => _recentlyTransferred.add(dest));

        // Second refresh after 1.5 s — catches Samsung's delayed media scan
        Future.delayed(const Duration(milliseconds: 1500), () async {
          if (mounted) await _navigateAndroid(destDir);
        });

        // Remove highlight after 5 s
        Future.delayed(const Duration(seconds: 5), () {
          if (mounted) setState(() => _recentlyTransferred.remove(dest));
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        job.status = TransferStatus.failed;
        job.error = e.toString();
      });
    }
  }

  Future<void> _runPull(
      TransferJob job, String src, String dest, CancelToken token) async {
    try {
      await _adb.pullFile(_selectedDevice!, src, dest,
          onProgress: (r, t) {
            if (!mounted) return;
            setState(() {
              job.transferredBytes = r;
              job.totalBytes = t;
              job.progress = t > 0 ? r / t : 0;
            });
          },
          cancel: token);
      if (!mounted) return;
      setState(() {
        job.status =
            token.isCancelled ? TransferStatus.cancelled : TransferStatus.done;
        job.progress = 1.0;
      });
      if (!token.isCancelled) _loadMacFiles(_macPath);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        job.status = TransferStatus.failed;
        job.error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        _buildDeviceBar(scheme),
        Expanded(
          child: Row(
            children: [
              // Mac panel
              Expanded(child: _buildMacPanel(scheme)),
              _buildMiddleBar(scheme),
              // Android panel
              Expanded(child: _buildAndroidPanel(scheme)),
            ],
          ),
        ),
        if (_showTransfers) _buildTransferDock(scheme),
      ],
    );
  }

  Widget _buildDeviceBar(ColorScheme scheme) {
    final hasDevice = _selectedDevice != null;
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border:
            Border(bottom: BorderSide(color: scheme.outlineVariant.withAlpha(60))),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: hasDevice
                  ? const Color(0xFF22C55E)
                  : _deviceError != null
                      ? scheme.error
                      : scheme.outlineVariant,
              boxShadow: hasDevice
                  ? [BoxShadow(color: const Color(0xFF22C55E).withAlpha(120), blurRadius: 6)]
                  : null,
            ),
          ),
          const SizedBox(width: 10),
          if (_deviceError != null)
            Expanded(
              child: Text(_deviceError!,
                  style: TextStyle(
                      color: scheme.error, fontSize: 12)),
            )
          else if (_devices.isEmpty)
            Text('No device connected — plug in via USB and enable USB Debugging',
                style: TextStyle(
                    fontSize: 12, color: scheme.onSurface.withAlpha(120)))
          else
            Row(
              children: [
                Text('Connected: ',
                    style: TextStyle(
                        fontSize: 12, color: scheme.onSurface.withAlpha(120))),
                DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedDevice,
                    isDense: true,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface),
                    items: _devices
                        .map((d) => DropdownMenuItem(
                              value: d,
                              child: Text(_deviceName ?? d),
                            ))
                        .toList(),
                    onChanged: (d) {
                      if (d != null) _selectDevice(d);
                    },
                  ),
                ),
              ],
            ),
          const Spacer(),
          if (_transfers.isNotEmpty)
            TextButton.icon(
              icon: Icon(Icons.swap_vert_rounded, size: 15, color: scheme.primary),
              label: Text(
                '${_transfers.where((j) => j.status == TransferStatus.running).length} active',
                style: TextStyle(fontSize: 12, color: scheme.primary),
              ),
              onPressed: () => setState(() => _showTransfers = !_showTransfers),
            ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, size: 16),
            onPressed: _refreshDevices,
            tooltip: 'Refresh',
            style: IconButton.styleFrom(
                foregroundColor: scheme.onSurface.withAlpha(120)),
          ),
        ],
      ),
    );
  }

  Widget _buildMacPanel(ColorScheme scheme) {
    return Container(
      color: scheme.surface,
      child: Column(
        children: [
          _PanelHeader(
            icon: Icons.laptop_mac_rounded,
            label: 'Mac',
            path: _macPath,
            accentColor: const Color(0xFF6C63FF),
            onUp: () {
              final parent = p.dirname(_macPath);
              if (parent != _macPath) _loadMacFiles(parent);
            },
            onBrowse: () async {
              final dir = await FilePicker.platform.getDirectoryPath();
              if (dir != null) _loadMacFiles(dir);
            },
            selectedCount: _selectedMac.length,
            onClearSelection: () => setState(() => _selectedMac.clear()),
            sortBy: _macSort,
            onSortChanged: (s) => setState(() => _macSort = s),
            searchController: _macSearchCtrl,
            onSearchChanged: () => setState(() {}),
          ),
          Expanded(
            child: _loadingMac
                ? _buildLoader(scheme)
                : _visibleMacFiles.isEmpty
                    ? _buildEmpty(
                        _macSearchCtrl.text.isNotEmpty
                            ? 'No matches'
                            : 'Empty folder',
                        scheme)
                    : ListView.builder(
                        itemCount: _visibleMacFiles.length,
                        itemBuilder: (ctx, i) {
                          final entry = _visibleMacFiles[i];
                          final name = p.basename(entry.path);
                          final isDir = entry is Directory;
                          final file = AndroidFile(
                            name: name,
                            path: entry.path,
                            isDirectory: isDir,
                            size: isDir ? -1 : (entry as File).lengthSync(),
                          );
                          return FileListTile(
                            file: file,
                            isSelected: _selectedMac.contains(entry.path),
                            onTap: () => setState(() {
                              if (_selectedMac.contains(entry.path)) {
                                _selectedMac.remove(entry.path);
                              } else {
                                _selectedMac.add(entry.path);
                              }
                            }),
                            onDoubleTap: () {
                              if (isDir) _loadMacFiles(entry.path);
                            },
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildAndroidPanel(ColorScheme scheme) {
    return Container(
      color: scheme.surface,
      child: Column(
        children: [
          _PanelHeader(
            icon: Icons.phone_android_rounded,
            label: _deviceName ?? 'Android',
            path: _androidPath,
            accentColor: const Color(0xFF22C55E),
            onUp: () {
              final parent = p.dirname(_androidPath);
              if (parent != _androidPath) {
                _androidHistory.add(_androidPath);
                _navigateAndroid(parent);
              }
            },
            onBrowse: null,
            selectedCount: _selectedAndroid.length,
            onClearSelection: () => setState(() => _selectedAndroid.clear()),
            sortBy: _androidSort,
            onSortChanged: (s) => setState(() => _androidSort = s),
            searchController: _androidSearchCtrl,
            onSearchChanged: () => setState(() {}),
            extraActions: [
              _BookmarkMenu(
                onSelect: (path) {
                  _androidHistory.add(_androidPath);
                  _navigateAndroid(path);
                },
              ),
            ],
          ),
          Expanded(
            child: _selectedDevice == null
                ? _buildNoDevice(scheme)
                : _loadingAndroid
                    ? _buildLoader(scheme)
                    : _androidError != null
                        ? _buildError(_androidError!, scheme)
                        : _visibleAndroidFiles.isEmpty
                            ? _buildEmpty(
                                _androidSearchCtrl.text.isNotEmpty
                                    ? 'No matches'
                                    : 'Empty or no permission',
                                scheme)
                            : ListView.builder(
                                itemCount: _visibleAndroidFiles.length,
                                itemBuilder: (ctx, i) {
                                  final file = _visibleAndroidFiles[i];
                                  final isNew = _recentlyTransferred
                                      .contains(file.path);
                                  return FileListTile(
                                    file: file,
                                    isSelected:
                                        _selectedAndroid.contains(file.path),
                                    isNew: isNew,
                                    onTap: () => setState(() {
                                      if (_selectedAndroid.contains(file.path)) {
                                        _selectedAndroid.remove(file.path);
                                      } else {
                                        _selectedAndroid.add(file.path);
                                      }
                                    }),
                                    onDoubleTap: () {
                                      if (file.isDirectory) {
                                        _androidHistory.add(_androidPath);
                                        _navigateAndroid(file.path);
                                      }
                                    },
                                  );
                                },
                              ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiddleBar(ColorScheme scheme) {
    final canPush = _selectedDevice != null && _selectedMac.isNotEmpty;
    final canPull = _selectedDevice != null && _selectedAndroid.isNotEmpty;

    return Container(
      width: 72,
      color: scheme.surfaceContainerLow,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Send to Downloads (default)
          _TransferButton(
            icon: Icons.download_rounded,
            label: 'Send to Downloads',
            enabled: canPush,
            color: const Color(0xFF6C63FF),
            onTap: _pushToDownloads,
          ),
          const SizedBox(height: 6),
          // Divider with label
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Expanded(child: Divider(color: scheme.outlineVariant.withAlpha(80), height: 1)),
              ],
            ),
          ),
          const SizedBox(height: 6),
          // Send to current Android folder
          _TransferButton(
            icon: Icons.chevron_right_rounded,
            label: 'Send to current folder',
            enabled: canPush,
            color: const Color(0xFF6C63FF).withAlpha(180),
            onTap: _pushSelected,
          ),
          const SizedBox(height: 20),
          // Pull from Android to Mac
          _TransferButton(
            icon: Icons.chevron_left_rounded,
            label: 'Copy to Mac',
            enabled: canPull,
            color: const Color(0xFF22C55E),
            onTap: _pullSelected,
          ),
        ],
      ),
    );
  }

  Widget _buildTransferDock(ColorScheme scheme) {
    final running =
        _transfers.where((j) => j.status == TransferStatus.running).length;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      height: 200,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(top: BorderSide(color: scheme.outlineVariant.withAlpha(60))),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Icon(Icons.swap_vert_rounded,
                    size: 15, color: scheme.onSurface.withAlpha(160)),
                const SizedBox(width: 6),
                Text(
                  running > 0 ? 'Transferring ($running)' : 'Transfers',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface.withAlpha(160)),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() =>
                      _transfers.removeWhere(
                          (j) => j.status != TransferStatus.running)),
                  child: Text('Clear done',
                      style: TextStyle(fontSize: 11, color: scheme.primary)),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded,
                      size: 15, color: scheme.onSurface.withAlpha(120)),
                  onPressed: () =>
                      setState(() => _showTransfers = false),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: _transfers.length,
              itemBuilder: (ctx, i) => SizedBox(
                width: 260,
                child: TransferProgressCard(
                  job: _transfers[i],
                  onCancel: () => _cancelTokens[_transfers[i].id]?.cancel(),
                  onDismiss: () =>
                      setState(() => _transfers.removeAt(i)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoDevice(ColorScheme scheme) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.phone_android_rounded,
                size: 48, color: scheme.outlineVariant),
            const SizedBox(height: 12),
            Text('No device connected',
                style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface.withAlpha(160))),
            const SizedBox(height: 6),
            Text('Plug in via USB and enable USB Debugging',
                style: TextStyle(
                    fontSize: 12, color: scheme.onSurface.withAlpha(100))),
          ],
        ),
      );

  Widget _buildLoader(ColorScheme scheme) => Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
              strokeWidth: 2, color: scheme.primary),
        ),
      );

  Widget _buildEmpty(String msg, ColorScheme scheme) => Center(
        child: Text(msg,
            style: TextStyle(
                fontSize: 12, color: scheme.onSurface.withAlpha(100))),
      );

  Widget _buildError(String msg, ColorScheme scheme) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(msg,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: scheme.error)),
        ),
      );
}

// ── Sub-widgets ──────────────────────────────────────────────────────────────

class _PanelHeader extends StatelessWidget {
  final IconData icon;
  final String label;
  final String path;
  final Color accentColor;
  final VoidCallback onUp;
  final VoidCallback? onBrowse;
  final int selectedCount;
  final VoidCallback onClearSelection;
  final List<Widget> extraActions;
  final _SortBy sortBy;
  final ValueChanged<_SortBy> onSortChanged;
  final TextEditingController searchController;
  final VoidCallback onSearchChanged;

  const _PanelHeader({
    required this.icon,
    required this.label,
    required this.path,
    required this.accentColor,
    required this.onUp,
    required this.onBrowse,
    required this.selectedCount,
    required this.onClearSelection,
    required this.sortBy,
    required this.onSortChanged,
    required this.searchController,
    required this.onSearchChanged,
    this.extraActions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 0),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: scheme.outlineVariant.withAlpha(50)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: accentColor.withAlpha(25),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(icon, size: 14, color: accentColor),
              ),
              const SizedBox(width: 8),
              Text(label,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 13)),
              const Spacer(),
              ...extraActions,
              IconButton(
                icon: const Icon(Icons.arrow_upward_rounded, size: 15),
                onPressed: onUp,
                tooltip: 'Up',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                style: IconButton.styleFrom(
                    foregroundColor: scheme.onSurface.withAlpha(140)),
              ),
              if (onBrowse != null)
                IconButton(
                  icon: const Icon(Icons.folder_open_rounded, size: 15),
                  onPressed: onBrowse,
                  tooltip: 'Open folder',
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 30, minHeight: 30),
                  style: IconButton.styleFrom(
                      foregroundColor: scheme.onSurface.withAlpha(140)),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    path,
                    style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurface.withAlpha(100),
                        fontFamily: 'monospace'),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (selectedCount > 0)
                  GestureDetector(
                    onTap: onClearSelection,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: accentColor.withAlpha(25),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text('$selectedCount selected  ×',
                          style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: accentColor)),
                    ),
                  ),
              ],
            ),
          ),
          // Filter bar
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 28,
                    child: TextField(
                      controller: searchController,
                      onChanged: (_) => onSearchChanged(),
                      style: const TextStyle(fontSize: 12),
                      decoration: InputDecoration(
                        hintText: 'Filter…',
                        hintStyle: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurface.withAlpha(70)),
                        prefixIcon: Icon(Icons.search_rounded,
                            size: 13,
                            color: scheme.onSurface.withAlpha(80)),
                        prefixIconConstraints:
                            const BoxConstraints(minWidth: 28),
                        isDense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 5),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(7),
                          borderSide: BorderSide(
                              color: scheme.outlineVariant.withAlpha(80)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(7),
                          borderSide: BorderSide(
                              color: scheme.outlineVariant.withAlpha(80)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(7),
                          borderSide:
                              BorderSide(color: accentColor.withAlpha(180)),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                PopupMenuButton<_SortBy>(
                  initialValue: sortBy,
                  tooltip: 'Sort by',
                  onSelected: onSortChanged,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                  itemBuilder: (_) => [
                    _sortItem(_SortBy.date, 'Date', Icons.access_time_rounded,
                        sortBy),
                    _sortItem(_SortBy.name, 'Name',
                        Icons.sort_by_alpha_rounded, sortBy),
                    _sortItem(_SortBy.type, 'Type',
                        Icons.category_rounded, sortBy),
                    _sortItem(_SortBy.size, 'Size',
                        Icons.data_usage_rounded, sortBy),
                  ],
                  child: Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      border: Border.all(
                          color: scheme.outlineVariant.withAlpha(80)),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.swap_vert_rounded,
                            size: 12, color: accentColor),
                        const SizedBox(width: 4),
                        Text(
                          _sortLabel(sortBy),
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: accentColor),
                        ),
                        Icon(Icons.arrow_drop_down_rounded,
                            size: 14, color: accentColor),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _sortLabel(_SortBy s) => switch (s) {
      _SortBy.date => 'Date',
      _SortBy.name => 'Name',
      _SortBy.type => 'Type',
      _SortBy.size => 'Size',
    };

PopupMenuItem<_SortBy> _sortItem(
    _SortBy value, String label, IconData icon, _SortBy current) {
  return PopupMenuItem(
    value: value,
    child: Row(
      children: [
        Icon(icon, size: 15,
            color: value == current
                ? const Color(0xFF6C63FF)
                : Colors.grey),
        const SizedBox(width: 10),
        Text(label,
            style: TextStyle(
                fontSize: 13,
                fontWeight: value == current
                    ? FontWeight.w600
                    : FontWeight.normal)),
        if (value == current) ...[
          const Spacer(),
          const Icon(Icons.check_rounded,
              size: 13, color: Color(0xFF6C63FF)),
        ],
      ],
    ),
  );
}

class _TransferButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool enabled;
  final Color color;
  final VoidCallback onTap;

  const _TransferButton({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // Short label shown under the button
    final shortLabel = label.contains('Downloads')
        ? 'Downloads'
        : label.contains('current')
            ? 'Here'
            : 'Mac';

    return Tooltip(
      message: label,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: enabled ? color : color.withAlpha(35),
                borderRadius: BorderRadius.circular(11),
                boxShadow: enabled
                    ? [
                        BoxShadow(
                            color: color.withAlpha(70),
                            blurRadius: 8,
                            offset: const Offset(0, 3))
                      ]
                    : null,
              ),
              child: Icon(icon,
                  color: enabled ? Colors.white : color.withAlpha(70),
                  size: 20),
            ),
            const SizedBox(height: 4),
            Text(
              shortLabel,
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                color: enabled
                    ? color
                    : Theme.of(context).colorScheme.onSurface.withAlpha(60),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BookmarkMenu extends StatelessWidget {
  final void Function(String path) onSelect;

  const _BookmarkMenu({required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      tooltip: 'Quick navigation',
      icon: Icon(Icons.bookmarks_rounded,
          size: 15, color: scheme.onSurface.withAlpha(140)),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 220),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onSelected: onSelect,
      itemBuilder: (_) => _androidBookmarks
          .map((b) => PopupMenuItem<String>(
                value: b.$2,
                child: Row(
                  children: [
                    Icon(b.$3, size: 16, color: scheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(b.$1,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w500)),
                          Text(b.$2,
                              style: TextStyle(
                                  fontSize: 10,
                                  color: scheme.onSurface.withAlpha(100),
                                  fontFamily: 'monospace'),
                              overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                  ],
                ),
              ))
          .toList(),
    );
  }
}
