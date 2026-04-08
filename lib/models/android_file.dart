class AndroidFile {
  final String name;
  final String path;
  final bool isDirectory;
  final int size; // bytes, -1 if unknown
  final String permissions;
  final String modified;

  const AndroidFile({
    required this.name,
    required this.path,
    required this.isDirectory,
    this.size = -1,
    this.permissions = '',
    this.modified = '',
  });

  String get displaySize {
    if (isDirectory) return '';
    if (size < 0) return '?';
    if (size < 1024) return '${size}B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)}KB';
    if (size < 1024 * 1024 * 1024) {
      return '${(size / (1024 * 1024)).toStringAsFixed(1)}MB';
    }
    return '${(size / (1024 * 1024 * 1024)).toStringAsFixed(2)}GB';
  }
}

class TransferJob {
  final String id;
  final String sourcePath;
  final String destPath;
  final String fileName;
  final TransferDirection direction;
  TransferStatus status;
  double progress; // 0.0 to 1.0
  String? error;
  int totalBytes;
  int transferredBytes;

  TransferJob({
    required this.id,
    required this.sourcePath,
    required this.destPath,
    required this.fileName,
    required this.direction,
    this.status = TransferStatus.pending,
    this.progress = 0.0,
    this.error,
    this.totalBytes = 0,
    this.transferredBytes = 0,
  });
}

enum TransferDirection { macToAndroid, androidToMac }

enum TransferStatus { pending, running, done, failed, cancelled }
