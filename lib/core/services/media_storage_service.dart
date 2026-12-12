import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:path/path.dart' as p;
import '../security/crypto_service.dart';

class MediaStorageService {
  static const String _mediaFolderName = 'Media';
  final Uuid _uuid = const Uuid();
  final CryptoService? _cryptoService;

  MediaStorageService([this._cryptoService]);

  Future<Directory> getMediaDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    final mediaDir = Directory(p.join(appDir.path, _mediaFolderName));
    if (!await mediaDir.exists()) {
      await mediaDir.create(recursive: true);
    }
    return mediaDir;
  }

  /// Copies a file to the local media directory, encrypting with AES-256-GCM (.enc).
  /// Requires active vault key to prevent unencrypted plaintext media storage.
  Future<String> saveMediaFile(
    File originalFile, {
    SecretKey? key,
    void Function(int bytesProcessed, int totalBytes)? onProgress,
  }) async {
    final crypto = _cryptoService;
    if (key == null || crypto == null) {
      throw StateError("Vault is locked. Cannot encrypt media file.");
    }

    // Guard: reject zero-byte files before wasting encryption CPU
    final fileSize = await originalFile.length();
    if (fileSize == 0) {
      throw FileSystemException(
        'Cannot save an empty media file (0 bytes).',
        originalFile.path,
      );
    }

    final mediaDir = await getMediaDirectory();
    final extension = p.extension(originalFile.path);
    final fileName = '${_uuid.v4()}$extension.enc';
    final savedPath = p.join(mediaDir.path, fileName);
    final targetFile = File(savedPath);

    try {
      await crypto.encryptFileStream(
        originalFile,
        targetFile,
        key,
        onProgress: onProgress,
      );
    } catch (_) {
      if (await targetFile.exists()) {
        try {
          await targetFile.delete();
        } catch (_) {}
      }
      rethrow;
    }
    return savedPath;
  }

  /// Resolves an embed media path (file://, media://, or filename) to a File instance.
  /// If the direct path does not exist locally (e.g. synced across platforms), resolves
  /// against the current platform's local Media directory.
  Future<File> resolveMediaFile(String rawPath) async {
    String cleanPath = rawPath.replaceFirst('file://', '');
    if (cleanPath.startsWith('media://')) {
      cleanPath = cleanPath.substring('media://'.length);
    }
    final directFile = File(cleanPath);
    if (await directFile.exists()) {
      return directFile;
    }

    final mediaDir = await getMediaDirectory();
    final baseName = p.basename(cleanPath);
    return File(p.join(mediaDir.path, baseName));
  }

  /// Decrypts a media file into a temporary file if encrypted, or returns the original file.
  Future<File> getDecryptedFile(File file, {SecretKey? key}) async {
    if (!file.path.endsWith('.enc')) {
      return file;
    }
    final crypto = _cryptoService;
    if (key == null || crypto == null) {
      throw StateError("Vault is locked. Cannot decrypt media file.");
    }
    final tempDir = await getTemporaryDirectory();
    final decryptedDir = Directory(p.join(tempDir.path, 'OneDecryptedMedia'));
    if (!await decryptedDir.exists()) {
      await decryptedDir.create(recursive: true);
    }
    final decryptedName = p.basenameWithoutExtension(file.path);
    final decryptedFile = File(p.join(decryptedDir.path, decryptedName));
    if (await decryptedFile.exists() && (await decryptedFile.length()) > 0) {
      return decryptedFile;
    }
    if (!await file.exists()) {
      throw FileSystemException("Media file not found", file.path);
    }
    try {
      await crypto.decryptFileStream(file, decryptedFile, key);
    } catch (e) {
      if (await decryptedFile.exists()) {
        try {
          await decryptedFile.delete();
        } catch (_) {}
      }
      rethrow;
    }
    return decryptedFile;
  }

  /// Purges any decrypted media files in the temporary directory (called on vault lock and reset).
  Future<void> clearDecryptedTempMedia() async {
    try {
      final tempDir = await getTemporaryDirectory();
      final decryptedDir = Directory(p.join(tempDir.path, 'OneDecryptedMedia'));
      if (await decryptedDir.exists()) {
        await decryptedDir.delete(recursive: true);
      }
    } catch (_) {
      // Ignore errors on wipe
    }
  }

  /// Recursively deletes all files in the Media directory (used during factory reset/vault wipe).
  Future<void> clearAllMedia() async {
    try {
      final mediaDir = await getMediaDirectory();
      if (await mediaDir.exists()) {
        await mediaDir.delete(recursive: true);
      }
    } catch (_) {
      // Ignore errors on wipe
    }
  }
}
