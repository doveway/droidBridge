import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/android_file.dart';

class TransferProgressCard extends StatelessWidget {
  final TransferJob job;
  final VoidCallback? onCancel;
  final VoidCallback? onDismiss;

  const TransferProgressCard({
    super.key,
    required this.job,
    this.onCancel,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final isMacToAndroid = job.direction == TransferDirection.macToAndroid;
    final dirLabel = isMacToAndroid ? 'Mac → Android' : 'Android → Mac';

    final (statusColor, statusIcon, statusText) = switch (job.status) {
      TransferStatus.done => (
          const Color(0xFF22C55E),
          Icons.check_circle_rounded,
          'Done'
        ),
      TransferStatus.failed => (scheme.error, Icons.error_rounded, 'Failed'),
      TransferStatus.cancelled => (
          Colors.orange,
          Icons.cancel_rounded,
          'Cancelled'
        ),
      _ => (scheme.primary, Icons.sync_rounded, 'Transferring…'),
    };

    return Container(
      margin: const EdgeInsets.only(right: 10, bottom: 4),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withAlpha(60)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header row
          Row(
            children: [
              Icon(statusIcon, size: 14, color: statusColor),
              const SizedBox(width: 5),
              Text(dirLabel,
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: statusColor)),
              const Spacer(),
              if (job.status == TransferStatus.running ||
                  job.status == TransferStatus.pending)
                GestureDetector(
                  onTap: onCancel,
                  child: Icon(Icons.close_rounded,
                      size: 14, color: scheme.onSurface.withAlpha(120)),
                )
              else
                GestureDetector(
                  onTap: onDismiss,
                  child: Icon(Icons.close_rounded,
                      size: 14, color: scheme.onSurface.withAlpha(120)),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // File name
          Text(
            job.fileName,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),

          // Progress bar
          if (job.status == TransferStatus.running ||
              job.status == TransferStatus.pending) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: job.progress > 0 ? job.progress : null,
                minHeight: 4,
                backgroundColor: scheme.surfaceContainerHighest,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              '${(job.progress * 100).toStringAsFixed(0)}%'
              '  •  ${_fmt(job.transferredBytes)} / ${_fmt(job.totalBytes)}',
              style: TextStyle(
                  fontSize: 10, color: scheme.onSurface.withAlpha(120)),
            ),
          ],

          // Status text
          if (job.status != TransferStatus.running &&
              job.status != TransferStatus.pending) ...[
            Text(statusText,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: statusColor)),
            if (job.status == TransferStatus.failed &&
                job.error != null) ...[
              const SizedBox(height: 4),
              Text(job.error!,
                  style: TextStyle(
                      fontSize: 10, color: scheme.error),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 2),
            ],
          ],

          // Destination path (shown on done)
          if (job.status == TransferStatus.done) ...[
            const SizedBox(height: 6),
            GestureDetector(
              onTap: () {
                Clipboard.setData(ClipboardData(text: job.destPath));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text('Path copied to clipboard'),
                    behavior: SnackBarBehavior.floating,
                    width: 220,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                );
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF22C55E).withAlpha(15),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                      color: const Color(0xFF22C55E).withAlpha(40)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.folder_rounded,
                        size: 11, color: const Color(0xFF22C55E)),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        job.destPath,
                        style: const TextStyle(
                            fontSize: 10,
                            fontFamily: 'monospace',
                            color: Color(0xFF22C55E)),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Icon(Icons.copy_rounded,
                        size: 10, color: const Color(0xFF22C55E)),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _fmt(int bytes) {
    if (bytes <= 0) return '?';
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)}GB';
  }
}
