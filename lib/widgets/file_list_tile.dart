import 'package:flutter/material.dart';
import '../models/android_file.dart';

class FileListTile extends StatefulWidget {
  final AndroidFile file;
  final bool isSelected;
  final bool isNew;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;

  const FileListTile({
    super.key,
    required this.file,
    this.isSelected = false,
    this.isNew = false,
    this.onTap,
    this.onDoubleTap,
  });

  @override
  State<FileListTile> createState() => _FileListTileState();
}

class _FileListTileState extends State<FileListTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (iconData, iconColor) = _iconFor(widget.file.name, widget.file.isDirectory);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        onDoubleTap: widget.onDoubleTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: widget.isNew
                ? const Color(0xFF22C55E).withAlpha(22)
                : widget.isSelected
                    ? const Color(0xFF6C63FF).withAlpha(30)
                    : _hovered
                        ? scheme.onSurface.withAlpha(10)
                        : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: widget.isNew
                ? Border.all(color: const Color(0xFF22C55E).withAlpha(80), width: 1)
                : widget.isSelected
                    ? Border.all(
                        color: const Color(0xFF6C63FF).withAlpha(60), width: 1)
                    : null,
          ),
          child: Row(
            children: [
              // Icon box
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: iconColor.withAlpha(20),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(iconData, size: 16, color: iconColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.file.name,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: widget.file.isDirectory
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: scheme.onSurface,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (widget.isNew)
                          Container(
                            margin: const EdgeInsets.only(left: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF22C55E),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text('NEW',
                                style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    letterSpacing: 0.5)),
                          ),
                      ],
                    ),
                    if (widget.file.modified.isNotEmpty)
                      Text(
                        widget.file.modified,
                        style: TextStyle(
                            fontSize: 10,
                            color: widget.isNew
                                ? const Color(0xFF22C55E).withAlpha(180)
                                : scheme.onSurface.withAlpha(90)),
                      ),
                  ],
                ),
              ),
              if (!widget.file.isDirectory && widget.file.size > 0)
                Text(
                  widget.file.displaySize,
                  style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurface.withAlpha(90),
                      fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              if (widget.isSelected)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(Icons.check_circle_rounded,
                      size: 14, color: const Color(0xFF6C63FF)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  (IconData, Color) _iconFor(String name, bool isDir) {
    if (isDir) return (Icons.folder_rounded, const Color(0xFFF59E0B));

    final ext = name.contains('.')
        ? name.split('.').last.toLowerCase()
        : '';

    return switch (ext) {
      'jpg' || 'jpeg' || 'png' || 'gif' || 'webp' || 'heic' || 'bmp' =>
        (Icons.image_rounded, const Color(0xFF10B981)),
      'mp4' || 'mkv' || 'avi' || 'mov' || 'webm' =>
        (Icons.video_file_rounded, const Color(0xFFEF4444)),
      'mp3' || 'aac' || 'flac' || 'wav' || 'ogg' =>
        (Icons.audio_file_rounded, const Color(0xFF8B5CF6)),
      'pdf' => (Icons.picture_as_pdf_rounded, const Color(0xFFEF4444)),
      'zip' || 'tar' || 'gz' || '7z' || 'rar' =>
        (Icons.archive_rounded, const Color(0xFF78716C)),
      'apk' => (Icons.android_rounded, const Color(0xFF22C55E)),
      'doc' || 'docx' => (Icons.description_rounded, const Color(0xFF3B82F6)),
      'xls' || 'xlsx' => (Icons.table_chart_rounded, const Color(0xFF22C55E)),
      'ppt' || 'pptx' =>
        (Icons.slideshow_rounded, const Color(0xFFF97316)),
      'txt' || 'md' => (Icons.article_rounded, const Color(0xFF6B7280)),
      _ => (Icons.insert_drive_file_rounded, const Color(0xFF6B7280)),
    };
  }
}
