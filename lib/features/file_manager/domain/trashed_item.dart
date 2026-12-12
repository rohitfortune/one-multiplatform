import 'file_item.dart';

class TrashedItem {
  final FileItem fileItem; // The actual file in the .Trash directory
  final String originalPath; // The path where it originally resided
  final DateTime trashedAt;

  TrashedItem({
    required this.fileItem,
    required this.originalPath,
    required this.trashedAt,
  });

  Map<String, dynamic> toJson() {
    return {
      'trashPath': fileItem.path,
      'originalPath': originalPath,
      'trashedAt': trashedAt.toIso8601String(),
    };
  }

  factory TrashedItem.fromJson(Map<String, dynamic> json, FileItem fileItem) {
    return TrashedItem(
      fileItem: fileItem,
      originalPath: json['originalPath']?.toString() ?? fileItem.path ?? '',
      trashedAt: DateTime.tryParse(json['trashedAt']?.toString() ?? '') ?? DateTime.now(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrashedItem &&
          runtimeType == other.runtimeType &&
          fileItem == other.fileItem &&
          originalPath == other.originalPath;

  @override
  int get hashCode => Object.hash(fileItem, originalPath);
}
