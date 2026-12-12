import 'dart:typed_data';

class FileSystemEntityType {
  static const FileSystemEntityType notFound = FileSystemEntityType._(0);
  static const FileSystemEntityType file = FileSystemEntityType._(1);
  static const FileSystemEntityType directory = FileSystemEntityType._(2);
  static const FileSystemEntityType link = FileSystemEntityType._(3);

  final int type;
  const FileSystemEntityType._(this.type);
}

abstract class FileSystemEntity {
  final String path;
  FileSystemEntity(this.path);

  static Future<FileSystemEntityType> type(String path) async =>
      FileSystemEntityType.notFound;
  Future<int> length() async => 0;
  Future<bool> exists() async => false;
  Future<void> delete() async {}
}

class File extends FileSystemEntity {
  File(super.path);
  Future<Uint8List> readAsBytes() async => Uint8List(0);
  Future<void> writeAsBytes(List<int> bytes) async {}
  Future<File> rename(String newPath) async => this;
  Future<File> copy(String newPath) async => this;
  Future<DateTime> lastModified() async => DateTime.now();
  dynamic openRead() => throw UnimplementedError();
  int lengthSync() => 0;
  bool existsSync() => false;
  void deleteSync() {}
  dynamic openWrite() => throw UnimplementedError();
  Uri get uri => Uri.file(path);
}

class Directory extends FileSystemEntity {
  Directory(super.path);
  Future<Directory> create({bool recursive = false}) async => this;
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) async* {}
  
  static Directory get systemTemp => Directory('');
}

class Platform {
  static bool get isAndroid => false;
  static bool get isIOS => false;
  static bool get isMacOS => false;
  static bool get isWindows => false;
  static bool get isLinux => false;
}
