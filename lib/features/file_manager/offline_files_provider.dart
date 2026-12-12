import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import '../../data/database/database.dart';
import 'domain/file_item.dart';
import 'file_manager_provider.dart';
import '../../core/providers.dart';

final offlineFilesProvider =
    StateNotifierProvider<
      OfflineFilesNotifier,
      AsyncValue<Map<String, OfflineFile>>
    >((ref) {
      final db = ref.watch(databaseProvider);
      return OfflineFilesNotifier(db, ref);
    });

class OfflineFilesNotifier
    extends StateNotifier<AsyncValue<Map<String, OfflineFile>>> {
  final AppDatabase? _db;
  final Ref _ref;

  OfflineFilesNotifier(this._db, this._ref)
    : super(const AsyncValue.loading()) {
    _loadOfflineFiles();
  }

  Future<void> _loadOfflineFiles() async {
    final db = _db;
    if (db == null) {
      state = const AsyncValue.data({});
      return;
    }
    try {
      final files = await db.select(db.offlineFiles).get();
      final validFiles = <OfflineFile>[];
      for (final f in files) {
        if (File(f.localPath).existsSync()) {
          validFiles.add(f);
        } else {
          // Auto-prune dangling record where local file was deleted
          try {
            await (db.delete(db.offlineFiles)
                  ..where((tbl) => tbl.id.equals(f.id)))
                .go();
          } catch (_) {}
        }
      }
      final map = {for (var f in validFiles) f.id: f};
      state = AsyncValue.data(map);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> makeOffline(FileItem item) async {
    final db = _db;
    if (db == null) throw Exception("Vault is locked");

    if (item.isDirectory) {
      throw Exception("Cannot make directory offline currently");
    }

    final key = _ref.read(masterPasswordServiceProvider).activeKey;
    if (key == null) throw Exception("Vault is locked");

    // Download to temp file first
    final tempDir = await getTemporaryDirectory();
    final tempPath = '${tempDir.path}/temp_${item.id}_${item.name}';

    final notifier = _ref.read(fileManagerProvider.notifier);
    await notifier.downloadFileToDevice(item, tempPath);

    final tempFile = File(tempPath);
    if (!await tempFile.exists()) {
      throw Exception("Failed to download file");
    }

    // Encrypt to app docs dir as .enc
    final docsDir = await getApplicationDocumentsDirectory();
    final offlineDir = Directory('${docsDir.path}/offline_files');
    if (!await offlineDir.exists()) {
      await offlineDir.create(recursive: true);
    }

    final sanitizedId = item.id.replaceAll(RegExp(r'[/\\:?*"<>|]'), '_');
    final sanitizedName = p
        .basename(item.name.replaceAll('\\', '/'))
        .replaceAll(RegExp(r'[/\\:?*"<>|]'), '_');
    final localEncPath = '${offlineDir.path}/${sanitizedId}_$sanitizedName.enc';
    final encFile = File(localEncPath);

    final crypto = _ref.read(cryptoServiceProvider);
    try {
      await crypto.encryptFileStream(tempFile, encFile, key);
    } catch (_) {
      if (await encFile.exists()) {
        try {
          await encFile.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      if (await tempFile.exists()) {
        try {
          await tempFile.delete();
        } catch (_) {}
      }
    }

    final offlineFile = OfflineFile(
      id: item.id,
      systemType: item.systemType.name,
      localPath: localEncPath,
      name: item.name,
      createdAt: DateTime.now(),
    );

    await db.into(db.offlineFiles).insertOnConflictUpdate(offlineFile);
    await _loadOfflineFiles(); // refresh
    _ref.read(fileManagerProvider.notifier).refresh();
  }

  /// Decrypts an offline .enc file to a temp file for viewing
  Future<String> prepareOfflineFileForOpening(String localPath) async {
    final file = File(localPath);
    if (!file.path.endsWith('.enc')) {
      return localPath;
    }

    if (!await file.exists()) {
      throw FileSystemException("Offline file not found", file.path);
    }

    final key = _ref.read(masterPasswordServiceProvider).activeKey;
    if (key == null) throw Exception("Vault is locked");

    final tempDir = await getTemporaryDirectory();
    final decryptedFilesDir = Directory(p.join(tempDir.path, 'OneDecryptedFiles'));
    if (!await decryptedFilesDir.exists()) {
      await decryptedFilesDir.create(recursive: true);
    }
    final cleanName = p.basenameWithoutExtension(file.path);
    var targetDecryptedFile = File(p.join(decryptedFilesDir.path, cleanName));
    if (await targetDecryptedFile.exists()) {
      try {
        await targetDecryptedFile.delete();
      } catch (_) {
        // If locked by another viewer, generate a timestamped target
        final ext = p.extension(cleanName);
        final base = p.basenameWithoutExtension(cleanName);
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        targetDecryptedFile = File(
          p.join(decryptedFilesDir.path, '${base}_$timestamp$ext'),
        );
      }
    }

    final crypto = _ref.read(cryptoServiceProvider);
    try {
      await crypto.decryptFileStream(file, targetDecryptedFile, key);
    } catch (_) {
      if (await targetDecryptedFile.exists()) {
        try {
          await targetDecryptedFile.delete();
        } catch (_) {}
      }
      rethrow;
    }
    return targetDecryptedFile.path;
  }

  /// Purges decrypted plaintext offline files from cache upon vault lock or wipe
  static Future<void> clearDecryptedTempFiles() async {
    try {
      final tempDir = await getTemporaryDirectory();
      final decryptedFilesDir =
          Directory(p.join(tempDir.path, 'OneDecryptedFiles'));
      if (await decryptedFilesDir.exists()) {
        await decryptedFilesDir.delete(recursive: true);
      }
    } catch (_) {
      // Ignore errors if directory is absent
    }
  }

  Future<void> removeOffline(FileItem item) async {
    final db = _db;
    if (db == null) throw Exception("Vault is locked");

    final currentState = state.valueOrNull;
    if (currentState == null || !currentState.containsKey(item.id)) return;

    final offlineFile = currentState[item.id]!;

    // Delete local file
    final file = File(offlineFile.localPath);
    if (await file.exists()) {
      await file.delete();
    }

    // Delete from DB
    await (db.delete(
      db.offlineFiles,
    )..where((tbl) => tbl.id.equals(item.id))).go();
    await _loadOfflineFiles(); // refresh
    _ref.read(fileManagerProvider.notifier).refresh();
  }

  void clearOnLock() {
    clearDecryptedTempFiles();
    state = const AsyncValue.data({});
  }

  /// Deletes all local offline .enc files and resets state (used during vault wipe)
  Future<void> clearAllOfflineFiles() async {
    try {
      await clearDecryptedTempFiles();
      final docsDir = await getApplicationDocumentsDirectory();
      final offlineDir = Directory('${docsDir.path}/offline_files');
      if (await offlineDir.exists()) {
        await offlineDir.delete(recursive: true);
      }
    } catch (_) {
      // Ignore errors on wipe
    }
    state = const AsyncValue.data({});
  }
}
