import 'dart:io';
import 'dart:convert';
import 'package:uuid/uuid.dart';
import '../domain/trashed_item.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../domain/file_item.dart';
import 'package:flutter/foundation.dart';
import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

Future<void> _compressIsolate(Map<String, dynamic> args) async {
  final List<String> paths = args['paths'];
  final String dest = args['dest'];

  final encoder = ZipFileEncoder();
  encoder.create(dest);

  try {
    for (final path in paths) {
      final entity = FileSystemEntity.isDirectorySync(path)
          ? Directory(path)
          : File(path);
      if (entity is Directory) {
        encoder.addDirectory(entity, includeDirName: true);
      } else if (entity is File) {
        encoder.addFile(entity);
      }
    }
  } finally {
    encoder.close();
  }
}

Future<void> _extractIsolate(Map<String, dynamic> args) async {
  final String zipPath = args['zipPath'];
  final String dest = args['dest'];
  final canonicalDest = p.canonicalize(dest);

  final inputStream = InputFileStream(zipPath);
  try {
    final archive = ZipDecoder().decodeBuffer(inputStream);

    for (final file in archive) {
      final outputPath = p.join(dest, file.name);
      final canonicalOutput = p.canonicalize(outputPath);

      // Guard against Zip Slip / Directory Traversal attacks (CWE-22)
      if (!p.isWithin(canonicalDest, canonicalOutput) &&
          canonicalOutput != canonicalDest) {
        throw FileSystemException(
          "Zip Slip path traversal attempt blocked",
          file.name,
        );
      }

      if (file.isFile) {
        final outFile = File(canonicalOutput);
        outFile.createSync(recursive: true);

        final outputStream = OutputFileStream(canonicalOutput);
        try {
          file.writeContent(outputStream);
        } finally {
          outputStream.close();
        }
      } else {
        Directory(canonicalOutput).createSync(recursive: true);
      }
    }
  } finally {
    inputStream.close();
  }
}

class LocalStorageService {
  final String? customRootDirectory;

  LocalStorageService({this.customRootDirectory});

  Future<bool> requestPermissions() async {
    if (kIsWeb) return true;
    if (Platform.isAndroid) {
      if (await Permission.manageExternalStorage.isGranted) return true;
      final status = await Permission.manageExternalStorage.request();
      if (status.isGranted) return true;

      // Fallback for older Android versions
      final readStatus = await Permission.storage.request();
      if (readStatus.isGranted) return true;

      // Android 13+ granular media permissions fallback
      try {
        final photosStatus = await Permission.photos.request();
        if (photosStatus.isGranted) return true;
      } catch (_) {}

      return false;
    }
    return true; // iOS / macOS / Linux / Windows
  }

  Future<String> getRootDirectory() async {
    if (customRootDirectory != null) {
      return customRootDirectory!;
    }
    if (kIsWeb) return '/';
    if (Platform.isAndroid) {
      const primaryPath = '/storage/emulated/0';
      final primaryDir = Directory(primaryPath);
      try {
        if (await primaryDir.exists()) {
          return primaryPath;
        }
      } catch (_) {}

      try {
        final extDir = await getExternalStorageDirectory();
        if (extDir != null && await extDir.exists()) {
          return extDir.path;
        }
      } catch (_) {}

      final docDir = await getApplicationDocumentsDirectory();
      return docDir.path;
    } else {
      final docDir = await getApplicationDocumentsDirectory();
      return docDir.path;
    }
  }

  Future<List<FileItem>> getDirectoryContents(String path) async {
    final hasPermission = await requestPermissions();
    if (!hasPermission) throw Exception("Storage permission denied");

    if (path == 'recent') {
      return await _getRecentFiles();
    }

    final dir = Directory(path);
    if (!await dir.exists()) throw Exception("Directory does not exist: $path");

    final entities = await dir.list().toList();
    final items = <FileItem>[];

    for (final entity in entities) {
      final stat = await entity.stat();
      final segments = entity.uri.pathSegments
          .where((s) => s.isNotEmpty)
          .toList();
      final name = segments.isNotEmpty ? segments.last : entity.path;

      items.add(
        FileItem(
          id: entity.path,
          name: name,
          isDirectory: entity is Directory,
          size: stat.size,
          modifiedAt: stat.modified,
          systemType: FileSystemType.local,
          path: entity.path,
        ),
      );
    }

    // Sort folders first, then alphabetically
    items.sort((a, b) {
      if (a.isDirectory && !b.isDirectory) return -1;
      if (!a.isDirectory && b.isDirectory) return 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    // If we are at the root, inject the 'Recent' virtual folder at the top
    final root = await getRootDirectory();
    if (path == root) {
      items.insert(
        0,
        FileItem(
          id: 'recent',
          name: 'Recent Files',
          isDirectory: true,
          size: 0,
          systemType: FileSystemType.local,
          path: 'recent',
        ),
      );
    }

    return items;
  }

  Future<List<FileItem>> _getRecentFiles() async {
    final root = await getRootDirectory();
    final commonDirs = [
      'Download',
      'Documents',
      'Pictures',
      'DCIM',
      'Movies',
      'Music',
    ];
    final allFiles = <FileItem>[];

    for (final dirName in commonDirs) {
      final dir = Directory(p.join(root, dirName));
      if (await dir.exists()) {
        try {
          await for (final entity in dir.list(recursive: true)) {
            if (entity is File) {
              final stat = await entity.stat();
              final name = p.basename(entity.path);
              // Skip hidden files
              if (name.startsWith('.')) continue;

              allFiles.add(
                FileItem(
                  id: entity.path,
                  name: name,
                  isDirectory: false,
                  size: stat.size,
                  modifiedAt: stat.modified,
                  systemType: FileSystemType.local,
                  path: entity.path,
                ),
              );
            }
          }
        } catch (_) {
          // Ignore read errors
        }
      }
    }

    allFiles.sort((a, b) {
      final aDate = a.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bDate = b.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bDate.compareTo(aDate); // descending
    });

    return allFiles.take(50).toList();
  }

  Future<Map<String, int>> getStorageSpace() async {
    if (kIsWeb || Platform.isWindows) {
      return {'total': 0, 'used': 0, 'available': 0};
    }
    try {
      final path = Platform.isAndroid ? '/data' : '/';
      final result = await Process.run('df', ['-k', path]);
      final lines = result.stdout.toString().split('\n');
      if (lines.length > 1) {
        // Output on Android/mac is typically: Filesystem 1K-blocks Used Available Use% Mounted on
        final parts = lines[1].trim().split(RegExp(r'\s+'));
        if (parts.length >= 4) {
          final total = int.tryParse(parts[1]) ?? 0;
          final used = int.tryParse(parts[2]) ?? 0;
          final available = int.tryParse(parts[3]) ?? 0;
          // Result in df -k is in kilobytes, multiply by 1024 to get bytes
          return {
            'total': total * 1024,
            'used': used * 1024,
            'available': available * 1024,
          };
        }
      }
    } catch (_) {
      // Ignore
    }
    return {'total': 0, 'used': 0, 'available': 0};
  }

  Future<String> createFolder(String parentPath, String name) async {
    final cleanName = p.basename(name.trim().replaceAll('\\', '/'));
    if (cleanName.isEmpty || cleanName == '.' || cleanName == '..') {
      throw ArgumentError('Invalid folder name: $name');
    }
    final dir = Directory(p.join(parentPath, cleanName));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  Future<void> renameItem(String path, String newName) async {
    final cleanName = p.basename(newName.trim().replaceAll('\\', '/'));
    if (cleanName.isEmpty || cleanName == '.' || cleanName == '..') {
      throw ArgumentError('Invalid item name: $newName');
    }
    final parentPath = p.dirname(path);
    final currentName = p.basename(path);
    
    var entity =
        await FileSystemEntity.type(path) == FileSystemEntityType.directory
        ? Directory(path)
        : File(path);
        
    // Handle case-only renames on case-insensitive file systems (like Android's external storage)
    // by renaming to a temporary file first.
    if (currentName.toLowerCase() == cleanName.toLowerCase() && currentName != cleanName) {
      final tempPath = p.join(parentPath, '${cleanName}_temp_${DateTime.now().millisecondsSinceEpoch}');
      entity = await entity.rename(tempPath);
    }
    
    await entity.rename(p.join(parentPath, cleanName));
  }

  Future<void> moveItems(List<String> paths, String destDir) async {
    final canonicalDest = p.canonicalize(destDir);
    for (final path in paths) {
      final canonicalSource = p.canonicalize(path);
      final isDir =
          await FileSystemEntity.type(path) == FileSystemEntityType.directory;
      if (isDir) {
        if (canonicalDest == canonicalSource ||
            p.isWithin(canonicalSource, canonicalDest)) {
          throw ArgumentError(
            "Cannot move directory '$path' into itself or a subdirectory of itself.",
          );
        }
      }
      final name = p.basename(path);
      final destPath = p.join(destDir, name);
      final entity = isDir ? Directory(path) : File(path);
      try {
        await entity.rename(destPath);
      } catch (_) {
        // Fallback for cross-device moves (EXDEV: Cross-device link)
        if (isDir) {
          await _copyDirectory(Directory(path), Directory(destPath));
          await entity.delete(recursive: true);
        } else {
          await File(path).copy(destPath);
          await entity.delete();
        }
      }
    }
  }

  Future<void> _copyDirectory(Directory source, Directory destination) async {
    await destination.create(recursive: true);
    await for (final entity in source.list(recursive: false)) {
      if (entity is Directory) {
        final newDirectory = Directory(
          p.join(destination.path, p.basename(entity.path)),
        );
        await _copyDirectory(entity, newDirectory);
      } else if (entity is File) {
        await entity.copy(p.join(destination.path, p.basename(entity.path)));
      }
    }
  }

  Future<void> copyItems(List<String> paths, String destDir) async {
    final canonicalDest = p.canonicalize(destDir);
    for (final path in paths) {
      final canonicalSource = p.canonicalize(path);
      final type = await FileSystemEntity.type(path);

      if (type == FileSystemEntityType.directory) {
        if (canonicalDest == canonicalSource ||
            p.isWithin(canonicalSource, canonicalDest)) {
          throw ArgumentError(
            "Cannot copy directory '$path' into itself or a subdirectory of itself.",
          );
        }
        final name = p.basename(path);
        final destPath = p.join(destDir, name);
        await _copyDirectory(Directory(path), Directory(destPath));
      } else if (type == FileSystemEntityType.file) {
        final name = p.basename(path);
        final destPath = p.join(destDir, name);
        await File(path).copy(destPath);
      }
    }
  }

  Future<Directory> get _trashDirectory async {
    final root = await getRootDirectory();
    final dir = Directory('$root/.OneTrash');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> get _metadataFile async {
    final dir = await _trashDirectory;
    final file = File('${dir.path}/metadata.json');
    if (!await file.exists()) {
      await file.writeAsString('{}');
    }
    return file;
  }

  Future<Map<String, dynamic>> _readMetadata() async {
    try {
      final file = await _metadataFile;
      final content = await file.readAsString();
      if (content.isEmpty) return {};
      final decoded = jsonDecode(content);
      if (decoded is! Map<String, dynamic>) {
        // Corrupted metadata (non-Map root) — reset to empty to prevent TypeError crash
        debugPrint('Trash metadata corrupted (non-Map root), resetting.');
        await file.writeAsString('{}');
        return {};
      }
      return decoded;
    } catch (e) {
      return {};
    }
  }

  Future<void> _writeMetadata(Map<String, dynamic> metadata) async {
    final file = await _metadataFile;
    await file.writeAsString(jsonEncode(metadata));
  }

  Future<void> trashItems(List<String> paths) async {
    final dir = await _trashDirectory;
    final metadata = await _readMetadata();
    final uuid = const Uuid();

    for (final path in paths) {
      final entity = FileSystemEntity.isDirectorySync(path)
          ? Directory(path)
          : File(path);
      if (await entity.exists()) {
        final ext = entity is File ? p.extension(path) : '';
        final id = uuid.v4();
        final newName = '$id$ext';
        final newPath = p.join(dir.path, newName);

        try {
          await entity.rename(newPath);
          metadata[newName] = {
            'originalPath': path,
            'trashedAt': DateTime.now().toIso8601String(),
          };
        } catch (e) {
          if (entity is File) {
            final bytes = await (entity).readAsBytes();
            final destFile = File(newPath);
            await destFile.writeAsBytes(bytes, flush: true);
            await entity.delete();
            metadata[newName] = {
              'originalPath': path,
              'trashedAt': DateTime.now().toIso8601String(),
            };
          } else if (entity is Directory) {
            try {
              await _copyDirectory(entity, Directory(newPath));
              await entity.delete(recursive: true);
              metadata[newName] = {
                'originalPath': path,
                'trashedAt': DateTime.now().toIso8601String(),
              };
            } catch (dirErr) {
              debugPrint('Failed to copy directory to trash: $dirErr');
              continue;
            }
          }
        }
      }
    }
    await _writeMetadata(metadata);
  }

  Future<List<TrashedItem>> getTrashedItems() async {
    final dir = await _trashDirectory;
    final metadata = await _readMetadata();
    final entities = await dir.list().toList();

    final items = <TrashedItem>[];
    for (final entity in entities) {
      final name = p.basename(entity.path);
      if (name == 'metadata.json') continue;

      final stat = await entity.stat();
      final meta = metadata[name];
      if (meta != null) {
        final originalPath = meta['originalPath']?.toString() ?? name;
        final fileItem = FileItem(
          id: entity.path,
          name: p.basename(originalPath),
          isDirectory: entity is Directory,
          size: stat.size,
          modifiedAt: stat.modified,
          systemType: FileSystemType.local,
          path: entity.path,
        );
        items.add(
          TrashedItem(
            fileItem: fileItem,
            originalPath: originalPath,
            trashedAt: DateTime.tryParse(meta['trashedAt']?.toString() ?? '') ??
                stat.modified,
          ),
        );
      } else {
        // Orphan file in .Trash without metadata entry
        final fileItem = FileItem(
          id: entity.path,
          name: name,
          isDirectory: entity is Directory,
          size: stat.size,
          modifiedAt: stat.modified,
          systemType: FileSystemType.local,
          path: entity.path,
        );
        items.add(
          TrashedItem(
            fileItem: fileItem,
            originalPath: p.join(await getRootDirectory(), name),
            trashedAt: stat.modified,
          ),
        );
      }
    }
    items.sort((a, b) => b.trashedAt.compareTo(a.trashedAt));
    return items;
  }

  Future<void> restoreItem(String trashPath) async {
    final name = p.basename(trashPath);
    final metadata = await _readMetadata();

    final originalPath =
        (metadata.containsKey(name) && metadata[name]['originalPath'] != null)
            ? (metadata[name]['originalPath'] as String)
            : p.join(await getRootDirectory(), name);

    final entity = FileSystemEntity.isDirectorySync(trashPath)
        ? Directory(trashPath)
        : File(trashPath);

    if (!await entity.exists()) return;

    final parentDir = Directory(p.dirname(originalPath));
    if (!await parentDir.exists()) {
      await parentDir.create(recursive: true);
    }

    String finalRestorePath = originalPath;
    if (await FileSystemEntity.type(originalPath) !=
        FileSystemEntityType.notFound) {
      final ext = p.extension(originalPath);
      final base = p.basenameWithoutExtension(originalPath);
      finalRestorePath = p.join(
        p.dirname(originalPath),
        '${base}_restored_${DateTime.now().millisecondsSinceEpoch}$ext',
      );
    }

    try {
      await entity.rename(finalRestorePath);
    } catch (e) {
      if (entity is File) {
        final bytes = await (entity).readAsBytes();
        final destFile = File(finalRestorePath);
        await destFile.writeAsBytes(bytes, flush: true);
        await entity.delete();
      } else if (entity is Directory) {
        await _copyDirectory(entity, Directory(finalRestorePath));
        await entity.delete(recursive: true);
      }
    }
    if (metadata.containsKey(name)) {
      metadata.remove(name);
      await _writeMetadata(metadata);
    }
  }

  Future<void> permanentlyDelete(String trashPath) async {
    final name = p.basename(trashPath);
    final entity = FileSystemEntity.isDirectorySync(trashPath)
        ? Directory(trashPath)
        : File(trashPath);
    if (await entity.exists()) {
      await entity.delete(recursive: true);
    }

    final metadata = await _readMetadata();
    if (metadata.containsKey(name)) {
      metadata.remove(name);
      await _writeMetadata(metadata);
    }
  }

  Future<void> emptyTrash() async {
    final dir = await _trashDirectory;
    if (await dir.exists()) {
      final entities = await dir.list().toList();
      for (final entity in entities) {
        await entity.delete(recursive: true);
      }
    }
    final metadataFile = File('${dir.path}/metadata.json');
    await metadataFile.writeAsString('{}');
  }

  Future<void> compressItems(
    List<String> paths,
    String destinationZipPath,
  ) async {
    await compute(_compressIsolate, {
      'paths': paths,
      'dest': destinationZipPath,
    });
  }

  Future<void> extractArchive(String zipPath, String destinationDirPath) async {
    await compute(_extractIsolate, {
      'zipPath': zipPath,
      'dest': destinationDirPath,
    });
  }

  Future<List<String>> shareItems(List<String> paths) async {
    // For local files, we just return the absolute paths.
    // The UI will use share_plus to actually open the OS share sheet.
    return paths;
  }
}
