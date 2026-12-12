enum FileSystemType { local, gdrive, onedrive }

class FileItem {
  final String id;
  final String name;
  final bool isDirectory;
  final int size;
  final DateTime? modifiedAt;
  final FileSystemType systemType;
  final String? path; // specific to local
  final bool isAvailableOffline;
  final String? localOfflinePath;

  FileItem({
    required this.id,
    required this.name,
    required this.isDirectory,
    required this.size,
    this.modifiedAt,
    required this.systemType,
    this.path,
    this.isAvailableOffline = false,
    this.localOfflinePath,
  });

  FileItem copyWith({bool? isAvailableOffline, String? localOfflinePath}) {
    return FileItem(
      id: id,
      name: name,
      isDirectory: isDirectory,
      size: size,
      modifiedAt: modifiedAt,
      systemType: systemType,
      path: path,
      isAvailableOffline: isAvailableOffline ?? this.isAvailableOffline,
      localOfflinePath: localOfflinePath ?? this.localOfflinePath,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FileItem &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          systemType == other.systemType;

  @override
  int get hashCode => Object.hash(id, systemType);
}
