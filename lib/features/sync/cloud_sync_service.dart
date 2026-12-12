import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import '../../core/io_compat.dart' as io;
import 'package:flutter/foundation.dart';
import '../../core/security/crypto_service.dart';
import '../../core/security/master_password_service.dart';
import '../../core/security/secret_key_service.dart';
import '../../core/services/media_storage_service.dart';
import '../../core/services/settings_service.dart';
import '../../data/database/connection/connection.dart';
import '../../data/database/database.dart';
import '../file_manager/services/gdrive_service.dart';

class CloudSyncService {
  final CryptoService _cryptoService;
  final MasterPasswordService _masterPasswordService;
  final GDriveService _gDriveService;
  final SettingsService _settingsService;
  final AppDatabase? _localDb;
  final MediaStorageService _mediaStorageService;
  final SecretKeyService? _secretKeyService;

  AppDatabase get db {
    final local = _localDb;
    if (local == null) throw Exception("Vault is locked. Cannot sync.");
    return local;
  }

  static const String backupFileName = 'vault_backup.enc';
  static const String secretKeyFileName = 'vault_secret_key.enc';

  CloudSyncService(
    this._cryptoService,
    this._masterPasswordService,
    this._gDriveService,
    this._settingsService,
    this._localDb,
    this._mediaStorageService, [
    this._secretKeyService,
  ]);

  /// Synchronizes local database with Google Drive appDataFolder
  Future<void> sync({
    Future<void> Function()? onBeforeRestore,
    Future<bool> Function()? isDatabaseEmpty,
    bool interactive = true,
  }) async {
    final provider = await _settingsService.getSyncProvider();
    if (provider == 'none' || provider.isEmpty) {
      throw Exception("No sync provider selected.");
    }

    final key = _masterPasswordService.activeKey;
    if (key == null) throw Exception("Vault is locked. Cannot sync to cloud.");

    DateTime localModifiedTime = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      final passwords = await db.select(db.passwords).get();
      for (var p in passwords) {
        if (p.updatedAt.isAfter(localModifiedTime)) {
          localModifiedTime = p.updatedAt;
        }
      }
      final notes = await db.select(db.secureNotes).get();
      for (var n in notes) {
        if (n.updatedAt.isAfter(localModifiedTime)) {
          localModifiedTime = n.updatedAt;
        }
      }
      final cards = await db.select(db.paymentCards).get();
      for (var c in cards) {
        if (c.updatedAt.isAfter(localModifiedTime)) {
          localModifiedTime = c.updatedAt;
        }
      }
    } catch (_) {}

    final lastSyncTime =
        await _settingsService.getLastSyncTime() ??
        DateTime.fromMillisecondsSinceEpoch(0);

    // Fetch remote metadata from Google Drive appDataFolder
    final remoteMetadata = await _gDriveService.getFileMetadata(
      backupFileName,
      'appDataFolder',
      interactive: interactive,
    );

    if (remoteMetadata == null) {
      // Remote doesn't exist yet, initial upload
      await syncToCloud(null, interactive);
    } else {
      final remoteModifiedTime = remoteMetadata['modifiedTime'] as DateTime;
      final isFirstSync = lastSyncTime.millisecondsSinceEpoch == 0;

      bool shouldRestore = false;
      bool shouldBackup = false;

      if (isFirstSync) {
        final dbEmpty =
            isDatabaseEmpty != null ? await isDatabaseEmpty() : true;
        if (dbEmpty) {
          shouldRestore = true;
        } else {
          // Pre-Flight Collision Guard
          throw Exception(
            "Sync conflict: Local data exists and a Google Drive backup was found. Please choose Merge or Overwrite in Settings.",
          );
        }
      } else {
        if (remoteModifiedTime.isAfter(lastSyncTime) &&
            remoteModifiedTime.isAfter(localModifiedTime)) {
          shouldRestore = true;
        } else if (localModifiedTime.isAfter(lastSyncTime) &&
            localModifiedTime.isAfter(remoteModifiedTime)) {
          shouldBackup = true;
        }
      }

      if (shouldRestore) {
        if (isFirstSync) {
          if (onBeforeRestore != null) await onBeforeRestore();
          await restoreFromCloud('gdrive', remoteMetadata['id'] as String?, interactive);
        } else {
          await mergeFromCloud('gdrive', remoteMetadata['id'] as String?, interactive);
          await syncToCloud(null, interactive); // Push merged result back
        }
      } else if (shouldBackup) {
        await syncToCloud(null, interactive);
      } else {
        debugPrint("Vault is already in sync with Google Drive.");
      }
    }

    await _settingsService.setLastSyncTime(DateTime.now().toUtc());
  }

  Future<void> forceBackup({bool interactive = true}) async {
    await syncToCloud(null, interactive);
    await _settingsService.setLastSyncTime(DateTime.now().toUtc());
  }

  Future<void> forceRestore({
    Future<void> Function()? onBeforeRestore,
    bool interactive = true,
  }) async {
    final remoteMetadata = await _gDriveService.getFileMetadata(
      backupFileName,
      'appDataFolder',
      interactive: interactive,
    );

    if (remoteMetadata == null) {
      throw Exception("No backup found on Google Drive.");
    }

    if (onBeforeRestore != null) {
      await onBeforeRestore();
    }
    await restoreFromCloud('gdrive', remoteMetadata['id'] as String?, interactive);
    await _settingsService.setLastSyncTime(DateTime.now().toUtc());
  }

  Future<void> syncToCloud([String? provider, bool interactive = false]) async {
    final key = _masterPasswordService.activeKey;
    if (key == null) throw Exception("Vault is locked. Cannot sync to cloud.");

    final saltBase64 = await _masterPasswordService.getSaltBase64();
    final verificationEncrypted =
        await _masterPasswordService.getVerificationEncrypted();
    if (saltBase64 == null || verificationEncrypted == null) {
      throw Exception("Master password not properly configured.");
    }

    // Flush WAL checkpoint to ensure disk file is up to date
    try {
      await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE);');
    } catch (_) {}

    // Fetch all records from database
    final passwords = await db.select(db.passwords).get();
    final notes = await db.select(db.secureNotes).get();
    final cards = await db.select(db.paymentCards).get();

    final backupData = {
      'format': 'json_v1',
      'passwords': passwords.map((p) => p.toJson()).toList(),
      'notes': notes.map((n) => n.toJson()).toList(),
      'cards': cards.map((c) => c.toJson()).toList(),
    };

    final dbBytes = utf8.encode(jsonEncode(backupData));
    final encryptedBytes = await _cryptoService.encryptBytes(dbBytes, key);

    // Create JSON header
    final metadata = {
      'salt': saltBase64,
      'verification': verificationEncrypted,
    };
    final jsonStr = jsonEncode(metadata);
    final jsonBytes = utf8.encode(jsonStr);

    // 4-byte big endian length prefix
    final lengthBytes = ByteData(4);
    lengthBytes.setUint32(0, jsonBytes.length, Endian.big);

    final finalBytes = Uint8List.fromList([
      ...lengthBytes.buffer.asUint8List(),
      ...jsonBytes,
      ...encryptedBytes,
    ]);

    await _gDriveService.uploadFileAsBytes(
      finalBytes,
      backupFileName,
      'appDataFolder',
      overwrite: true,
      interactive: interactive,
    );

    // Ensure cloud secret key envelope exists in appDataFolder
    try {
      final secretMeta = await _gDriveService.getFileMetadata(
        secretKeyFileName,
        'appDataFolder',
        interactive: false,
      );
      if (secretMeta == null) {
        final bioPwd =
            await _masterPasswordService.retrievePasswordForBiometrics();
        if (bioPwd != null && bioPwd.isNotEmpty) {
          await uploadSecretKeyEnvelope(bioPwd, interactive: false);
        }
      }
    } catch (e) {
      debugPrint("Cloud secret key envelope check: $e");
    }

    await _syncMediaToCloud('gdrive');
    await _settingsService.setLastSyncTime(DateTime.now().toUtc());
  }

  Future<void> mergeFromCloud([
    String? provider,
    String? backupFileId,
    bool interactive = false,
  ]) async {
    final key = _masterPasswordService.activeKey;
    if (key == null) {
      throw Exception("Vault is locked. Cannot merge from cloud.");
    }

    String fileId = backupFileId ?? '';
    if (fileId.isEmpty) {
      final meta = await _gDriveService.getFileMetadata(
        backupFileName,
        'appDataFolder',
        interactive: interactive,
      );
      if (meta == null) throw Exception("Remote backup not found.");
      fileId = meta['id'] as String;
    }

    final allBytes = await _gDriveService.downloadFileAsBytes(
      fileId,
      interactive: interactive,
    );

    List<int> encryptedDbBytes = allBytes;
    if (allBytes.length > 4) {
      final byteData = ByteData.sublistView(
        Uint8List.fromList(allBytes.sublist(0, 4)),
      );
      final jsonLen = byteData.getUint32(0, Endian.big);

      if (jsonLen > 0 && jsonLen < 10000 && allBytes.length > 4 + jsonLen) {
        encryptedDbBytes = allBytes.sublist(4 + jsonLen);
      }
    }

    final decryptedBytes = await _cryptoService.decryptBytes(
      encryptedDbBytes,
      key,
    );
    final dynamic decodedBackup =
        jsonDecode(utf8.decode(decryptedBytes));
    if (decodedBackup is! Map<String, dynamic>) {
      throw const FormatException("Invalid backup JSON payload root");
    }
    final backupData = decodedBackup;

    if (backupData['format'] != 'json_v1') {
      throw Exception("Unsupported backup format.");
    }

    // In-memory parsing with legacy schema fallback
    final remotePasswords = ((backupData['passwords'] as List?) ?? [])
        .whereType<Map>()
        .map((p) {
          final map = Map<String, dynamic>.from(p);
          map['isDeleted'] ??= false;
          return Password.fromJson(map);
        })
        .toList();
    final remoteNotes = ((backupData['notes'] as List?) ?? [])
        .whereType<Map>()
        .map((n) {
          final map = Map<String, dynamic>.from(n);
          map['isDeleted'] ??= false;
          return SecureNote.fromJson(map);
        })
        .toList();
    final remoteCards = ((backupData['cards'] as List?) ?? [])
        .whereType<Map>()
        .map((c) {
          final map = Map<String, dynamic>.from(c);
          map['isDeleted'] ??= false;
          return PaymentCard.fromJson(map);
        })
        .toList();

    // Strict Tombstone Last-Write-Wins (LWW) based on updatedAt with deterministic tie-breaking
    await db.transaction(() async {
      // Passwords
      final localPasswords = await db.select(db.passwords).get();
      final localPasswordMap = {for (var item in localPasswords) item.id: item};

      for (final remote in remotePasswords) {
        final local = localPasswordMap[remote.id];
        if (local == null) {
          await db.into(db.passwords).insertOnConflictUpdate(remote);
          localPasswordMap[remote.id] = remote;
        } else if (remote.updatedAt.isAfter(local.updatedAt)) {
          await db.update(db.passwords).replace(remote);
          localPasswordMap[remote.id] = remote;
        } else if (remote.updatedAt.isAtSameMomentAs(local.updatedAt)) {
          if (remote.isDeleted && !local.isDeleted) {
            await db.update(db.passwords).replace(remote);
            localPasswordMap[remote.id] = remote;
          }
        }
      }

      // Notes
      final localNotes = await db.select(db.secureNotes).get();
      final localNoteMap = {for (var item in localNotes) item.id: item};

      for (final remote in remoteNotes) {
        final local = localNoteMap[remote.id];
        if (local == null) {
          await db.into(db.secureNotes).insertOnConflictUpdate(remote);
          localNoteMap[remote.id] = remote;
        } else if (remote.updatedAt.isAfter(local.updatedAt)) {
          await db.update(db.secureNotes).replace(remote);
          localNoteMap[remote.id] = remote;
        } else if (remote.updatedAt.isAtSameMomentAs(local.updatedAt)) {
          if (remote.isDeleted && !local.isDeleted) {
            await db.update(db.secureNotes).replace(remote);
            localNoteMap[remote.id] = remote;
          }
        }
      }

      // Cards
      final localCards = await db.select(db.paymentCards).get();
      final localCardMap = {for (var item in localCards) item.id: item};

      for (final remote in remoteCards) {
        final local = localCardMap[remote.id];
        if (local == null) {
          await db.into(db.paymentCards).insertOnConflictUpdate(remote);
          localCardMap[remote.id] = remote;
        } else if (remote.updatedAt.isAfter(local.updatedAt)) {
          await db.update(db.paymentCards).replace(remote);
          localCardMap[remote.id] = remote;
        } else if (remote.updatedAt.isAtSameMomentAs(local.updatedAt)) {
          if (remote.isDeleted && !local.isDeleted) {
            await db.update(db.paymentCards).replace(remote);
            localCardMap[remote.id] = remote;
          }
        }
      }
    });

    await _syncMediaFromCloud('gdrive');
  }

  Future<void> restoreFromCloud([
    String? provider,
    String? backupFileId,
    bool interactive = false,
  ]) async {
    final key = _masterPasswordService.activeKey;
    if (key == null) {
      throw Exception("Vault is locked. Cannot restore from cloud.");
    }

    String fileId = backupFileId ?? '';
    if (fileId.isEmpty) {
      final meta = await _gDriveService.getFileMetadata(
        backupFileName,
        'appDataFolder',
        interactive: interactive,
      );
      if (meta == null) throw Exception("Remote backup not found.");
      fileId = meta['id'] as String;
    }

    final allBytes = await _gDriveService.downloadFileAsBytes(
      fileId,
      interactive: interactive,
    );

    List<int> encryptedDbBytes = allBytes;
    if (allBytes.length > 4) {
      final byteData = ByteData.sublistView(
        Uint8List.fromList(allBytes.sublist(0, 4)),
      );
      final jsonLen = byteData.getUint32(0, Endian.big);

      if (jsonLen > 0 && jsonLen < 10000 && allBytes.length > 4 + jsonLen) {
        encryptedDbBytes = allBytes.sublist(4 + jsonLen);
      }
    }

    final decryptedBytes = await _cryptoService.decryptBytes(
      encryptedDbBytes,
      key,
    );
    final dynamic decodedBackup =
        jsonDecode(utf8.decode(decryptedBytes));
    if (decodedBackup is! Map<String, dynamic>) {
      throw const FormatException("Invalid backup JSON payload root");
    }
    final backupData = decodedBackup;

    if (backupData['format'] != 'json_v1') {
      throw Exception("Unsupported backup format.");
    }

    // In-memory validation
    final passwords = ((backupData['passwords'] as List?) ?? [])
        .whereType<Map>()
        .map((p) {
          final map = Map<String, dynamic>.from(p);
          map['isDeleted'] ??= false;
          return Password.fromJson(map);
        })
        .toList();

    final notes = ((backupData['notes'] as List?) ?? [])
        .whereType<Map>()
        .map((n) {
          final map = Map<String, dynamic>.from(n);
          map['isDeleted'] ??= false;
          return SecureNote.fromJson(map);
        })
        .toList();

    final cards = ((backupData['cards'] as List?) ?? [])
        .whereType<Map>()
        .map((c) {
          final map = Map<String, dynamic>.from(c);
          map['isDeleted'] ??= false;
          return PaymentCard.fromJson(map);
        })
        .toList();

    // Transactional database write
    await db.transaction(() async {
      await db.delete(db.passwords).go();
      await db.delete(db.secureNotes).go();
      await db.delete(db.paymentCards).go();

      for (var p in passwords) {
        await db.into(db.passwords).insertOnConflictUpdate(p);
      }
      for (var n in notes) {
        await db.into(db.secureNotes).insertOnConflictUpdate(n);
      }
      for (var c in cards) {
        await db.into(db.paymentCards).insertOnConflictUpdate(c);
      }
    });

    await _syncMediaFromCloud('gdrive');
  }

  Future<String> _getOrCreateRemoteMediaFolder(String provider) async {
    const parentId = 'appDataFolder';
    final items = await _gDriveService.getDirectoryContents(
      parentId,
      interactive: false,
      spaces: 'appDataFolder',
    );
    for (final item in items) {
      if (item.name == 'Media' && item.isDirectory) {
        return item.id;
      }
    }
    return await _gDriveService.createFolder(
      parentId,
      'Media',
      interactive: false,
    );
  }

  Future<void> _syncMediaToCloud(String provider) async {
    try {
      final key = _masterPasswordService.activeKey;
      if (key == null) return;

      final mediaDir = await _mediaStorageService.getMediaDirectory();
      final localFiles = mediaDir.listSync().whereType<io.File>().toList();
      if (localFiles.isEmpty) return;

      final remoteFolderId = await _getOrCreateRemoteMediaFolder(provider);
      final remoteFiles = await _gDriveService.getDirectoryContents(
        remoteFolderId,
        interactive: false,
        spaces: 'appDataFolder',
      );

      final remoteFileNames = remoteFiles.map((f) => f.name).toSet();

      for (final localFile in localFiles) {
        final fileName =
            localFile.uri.pathSegments.where((s) => s.isNotEmpty).last;
        // Files in Media/ are already encrypted (.enc) — upload directly without double-encrypting
        if (!remoteFileNames.contains(fileName)) {
          await _gDriveService.uploadFile(
            localFile,
            remoteFolderId,
            interactive: false,
          );
        }
      }
    } catch (e) {
      debugPrint("Failed to sync media to Google Drive: $e");
    }
  }

  Future<void> _syncMediaFromCloud(String provider) async {
    try {
      final key = _masterPasswordService.activeKey;
      if (key == null) return;

      final mediaDir = await _mediaStorageService.getMediaDirectory();
      final localFileNames = mediaDir
          .listSync()
          .whereType<io.File>()
          .map((f) => f.uri.pathSegments.where((s) => s.isNotEmpty).last)
          .toSet();

      final remoteFolderId = await _getOrCreateRemoteMediaFolder(provider);
      final remoteFiles = await _gDriveService.getDirectoryContents(
        remoteFolderId,
        interactive: false,
        spaces: 'appDataFolder',
      );

      for (final remoteFile in remoteFiles) {
        if (!remoteFile.isDirectory && !localFileNames.contains(remoteFile.name)) {
          final targetLocalPath = '${mediaDir.path}/${remoteFile.name}';
          // Download directly — files are already encrypted .enc files, no decrypt step needed
          await _gDriveService.downloadFile(
            remoteFile.id,
            targetLocalPath,
            interactive: false,
          );
        }
      }
    } catch (e) {
      debugPrint("Failed to sync media from Google Drive: $e");
    }
  }

  /// Encrypts and uploads the Secret Key envelope to Google Drive appDataFolder:
  /// [12-byte Nonce] || [32-byte Salt] || [Ciphertext] || [16-byte MAC Tag]
  Future<void> uploadSecretKeyEnvelope(
    String masterPassphrase, {
    bool interactive = false,
  }) async {
    final secretKeyService = _secretKeyService;
    if (secretKeyService == null) return;

    final secretKey = await secretKeyService.getSecretKey();
    if (secretKey == null || secretKey.isEmpty) return;

    final envelopeBytes = await secretKeyService.encryptSecretKeyForCloud(
      masterPassphrase,
      secretKey,
    );

    await _gDriveService.uploadFileAsBytes(
      envelopeBytes,
      secretKeyFileName,
      'appDataFolder',
      overwrite: true,
      interactive: interactive,
    );
  }

  /// Restores vault on a fresh device from Google Drive backup bytes.
  /// Unpacks the metadata header (salt + verification), verifies passphrase & secret key,
  /// initializes an encrypted AppDatabase(hexKey: hexKey), inserts records transactionally,
  /// updates secure storage & active session keys, and kicks off background media sync.
  Future<AppDatabase> restoreInitialVaultFromCloud({
    required String masterPassphrase,
    required String secretKey,
    required Uint8List backupBytes,
    AppDatabase? existingDbToClose,
    AppDatabase Function(String hexKey)? dbFactory,
  }) async {
    if (backupBytes.length <= 4) {
      throw const FormatException("Invalid backup file: size too small.");
    }

    final byteData = ByteData.sublistView(backupBytes, 0, 4);
    final jsonLen = byteData.getUint32(0, Endian.big);
    if (jsonLen == 0 || jsonLen > 100000 || backupBytes.length < 4 + jsonLen) {
      throw const FormatException("Corrupt backup file header.");
    }

    final headerBytes = backupBytes.sublist(4, 4 + jsonLen);
    final dynamic decodedHeader =
        jsonDecode(utf8.decode(headerBytes));
    if (decodedHeader is! Map<String, dynamic>) {
      throw const FormatException("Corrupt backup file header.");
    }
    final metadata = decodedHeader;
    final saltBase64 = metadata['salt'] as String?;
    final verificationEncrypted = metadata['verification'] as String?;

    if (saltBase64 == null || verificationEncrypted == null) {
      throw const FormatException(
        "Missing salt or verification token in cloud backup.",
      );
    }

    final salt = base64Decode(saltBase64);
    final secretService = _secretKeyService;
    final normalizedSecretKey = secretService != null
        ? secretService.encodeToCrockford(
            secretService.decodeFromCrockford(secretKey),
          )
        : secretKey.trim();

    // Derive Vault Key using Argon2id(masterPassphrase + secretKey, salt)
    final combined = '$masterPassphrase$normalizedSecretKey';
    final derivedKey = await _cryptoService.deriveKey(combined, salt);

    // Verify key validity against verification token
    String? verification;
    try {
      verification = await _cryptoService.decryptData(
        verificationEncrypted,
        derivedKey,
      );
    } catch (_) {
      throw const FormatException("Passphrase or Secret Key is incorrect.");
    }
    if (verification != 'VAULT_VALID') {
      throw const FormatException("Passphrase or Secret Key is incorrect.");
    }

    // Decrypt and validate database records 100% in memory FIRST before touching active database
    final encryptedDbBytes = backupBytes.sublist(4 + jsonLen);
    final decryptedBytes =
        await _cryptoService.decryptBytes(encryptedDbBytes, derivedKey);
    final dynamic decodedBackup =
        jsonDecode(utf8.decode(decryptedBytes));
    if (decodedBackup is! Map<String, dynamic>) {
      throw const FormatException("Invalid backup JSON payload root");
    }
    final backupData = decodedBackup;

    if (backupData['format'] != 'json_v1') {
      throw FormatException(
        "Unsupported backup format: ${backupData['format']}",
      );
    }

    final passwords = ((backupData['passwords'] as List?) ?? [])
        .whereType<Map>()
        .map((p) {
          final map = Map<String, dynamic>.from(p);
          map['isDeleted'] ??= false;
          return Password.fromJson(map);
        })
        .toList();

    final notes = ((backupData['notes'] as List?) ?? [])
        .whereType<Map>()
        .map((n) {
          final map = Map<String, dynamic>.from(n);
          map['isDeleted'] ??= false;
          return SecureNote.fromJson(map);
        })
        .toList();

    final cards = ((backupData['cards'] as List?) ?? [])
        .whereType<Map>()
        .map((c) {
          final map = Map<String, dynamic>.from(c);
          map['isDeleted'] ??= false;
          return PaymentCard.fromJson(map);
        })
        .toList();

    // Verification and parsing succeeded; now safe to close existing DB and purge old DB files
    if (existingDbToClose != null) {
      try {
        await existingDbToClose.close();
      } catch (_) {}
    }

    if (dbFactory == null) {
      await deleteDatabaseFiles();
    }

    final keyBytes = await derivedKey.extractBytes();
    final hexKey =
        keyBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

    final restoredDb = dbFactory != null
        ? dbFactory(hexKey)
        : AppDatabase(hexKey: hexKey);

    // Transactional database insertion
    await restoredDb.transaction(() async {
      await restoredDb.delete(restoredDb.passwords).go();
      await restoredDb.delete(restoredDb.secureNotes).go();
      await restoredDb.delete(restoredDb.paymentCards).go();

      for (final p in passwords) {
        await restoredDb.into(restoredDb.passwords).insertOnConflictUpdate(p);
      }
      for (final n in notes) {
        await restoredDb.into(restoredDb.secureNotes).insertOnConflictUpdate(n);
      }
      for (final c in cards) {
        await restoredDb.into(restoredDb.paymentCards).insertOnConflictUpdate(c);
      }
    });

    // Update secure storage and active session
    await _masterPasswordService.updateSaltAndVerification(
      saltBase64,
      verificationEncrypted,
    );
    await _masterPasswordService.updateSessionKey(derivedKey, hexKey);
    if (secretService != null) {
      await secretService.saveSecretKey(normalizedSecretKey);
    }

    await _settingsService.setSyncProvider('gdrive');
    await _settingsService.setLastSyncTime(DateTime.now().toUtc());

    // Sync media files in background
    try {
      await _syncMediaFromCloud('gdrive');
    } catch (e) {
      debugPrint("Initial media sync deferred: $e");
    }

    return restoredDb;
  }

  /// Attempts to recover database records that were encrypted with a previous master passphrase.
  /// 1. Searches cloud revisions of vault_backup.enc (and optional provided backup bytes) for candidate salts.
  /// 2. Derives candidate keys using Argon2id(oldPassphrase + secretKey, candidateSalt).
  /// 3. Tests candidate key against encrypted records in local database and cloud revisions.
  /// 4. Re-encrypts all records with the current active vault key.
  /// 5. Backs up the re-encrypted database to Google Drive.
  /// Returns the number of recovered records.
  Future<int> recoverRecordsWithPreviousPassphrase({
    required String oldPassphrase,
    Uint8List? backupFileBytes,
    String? manualSaltBase64,
  }) async {
    final activeKey = _masterPasswordService.activeKey;
    if (activeKey == null) {
      throw StateError("Vault is locked. Unlock with your current Master Passphrase first.");
    }

    final candidateSecretKeys = <String>{};
    final localSecretKey = await _secretKeyService?.getSecretKey();
    if (localSecretKey != null && localSecretKey.isNotEmpty) {
      candidateSecretKeys.add(localSecretKey);
    }

    // Also try fetching and decrypting the cloud Secret Key envelope (and its revisions)
    // using oldPassphrase, in case the local Secret Key differs from the cloud backup's key.
    if (_secretKeyService != null) {
      try {
        final skMeta = await _gDriveService.getFileMetadata(
          secretKeyFileName,
          'appDataFolder',
          interactive: false,
        );
        if (skMeta != null && skMeta['id'] is String) {
          final skFileId = skMeta['id'] as String;
          try {
            final latestEnvelope = await _gDriveService.downloadFileAsBytes(
              skFileId,
              interactive: false,
            );
            final decryptedSk = await _secretKeyService.decryptSecretKeyFromCloud(
              oldPassphrase,
              latestEnvelope,
            );
            if (decryptedSk.isNotEmpty) {
              candidateSecretKeys.add(decryptedSk);
            }
          } catch (_) {}

          try {
            final skRevisions = await _gDriveService.getFileRevisions(
              skFileId,
              interactive: false,
            );
            for (final rev in skRevisions) {
              if (rev.id == null) continue;
              try {
                final revEnvelope = await _gDriveService.downloadRevisionAsBytes(
                  skFileId,
                  rev.id!,
                  interactive: false,
                );
                final decryptedSk = await _secretKeyService.decryptSecretKeyFromCloud(
                  oldPassphrase,
                  revEnvelope,
                );
                if (decryptedSk.isNotEmpty) {
                  candidateSecretKeys.add(decryptedSk);
                }
              } catch (_) {}
            }
          } catch (_) {}
        }
      } catch (e) {
        debugPrint("Could not inspect cloud secret key envelope: $e");
      }
    }

    if (candidateSecretKeys.isEmpty) {
      throw StateError("Secret Key missing on this device and could not be recovered from cloud.");
    }

    final candidateSalts = <String>{};

    if (manualSaltBase64 != null && manualSaltBase64.isNotEmpty) {
      candidateSalts.add(manualSaltBase64.trim());
    }

    // 1. Extract salt from backupFileBytes if provided
    if (backupFileBytes != null && backupFileBytes.isNotEmpty) {
      if (backupFileBytes.length >= 37 &&
          backupFileBytes[0] == 0x4F &&
          backupFileBytes[1] == 0x4E &&
          backupFileBytes[2] == 0x45 &&
          backupFileBytes[3] == 0x56) {
        // ONEV format: salt is at offset 5..37
        candidateSalts.add(base64Encode(backupFileBytes.sublist(5, 37)));
      } else if (backupFileBytes.length > 4) {
        // Cloud backup format with 4-byte header
        final byteData = ByteData.sublistView(
          Uint8List.fromList(backupFileBytes.sublist(0, 4)),
        );
        final jsonLen = byteData.getUint32(0, Endian.big);
        if (jsonLen > 0 && jsonLen < 10000 && backupFileBytes.length >= 4 + jsonLen) {
          try {
            final jsonStr = utf8.decode(backupFileBytes.sublist(4, 4 + jsonLen));
            final meta = jsonDecode(jsonStr) as Map<String, dynamic>;
            if (meta['salt'] is String) {
              candidateSalts.add(meta['salt'] as String);
            }
          } catch (_) {}
        }
      }
    }

    // 2. Fetch candidate salts and backup bytes from Google Drive revisions
    final List<Uint8List> revisionPayloads = [];
    try {
      final meta = await _gDriveService.getFileMetadata(
        backupFileName,
        'appDataFolder',
        interactive: false,
      );
      if (meta != null && meta['id'] is String) {
        final fileId = meta['id'] as String;
        final revisions = await _gDriveService.getFileRevisions(fileId, interactive: false);
        for (final rev in revisions) {
          if (rev.id == null) continue;
          try {
            final revBytes = await _gDriveService.downloadRevisionAsBytes(
              fileId,
              rev.id!,
              interactive: false,
            );
            if (revBytes.length > 4) {
              final byteData = ByteData.sublistView(
                Uint8List.fromList(revBytes.sublist(0, 4)),
              );
              final jsonLen = byteData.getUint32(0, Endian.big);
              if (jsonLen > 0 && jsonLen < 10000 && revBytes.length >= 4 + jsonLen) {
                final jsonStr = utf8.decode(revBytes.sublist(4, 4 + jsonLen));
                final parsed = jsonDecode(jsonStr) as Map<String, dynamic>;
                if (parsed['salt'] is String) {
                  candidateSalts.add(parsed['salt'] as String);
                }
              }
            }
            revisionPayloads.add(revBytes);
          } catch (e) {
            debugPrint("Could not download revision ${rev.id}: $e");
          }
        }
      }
    } catch (e) {
      debugPrint("Could not inspect cloud revisions: $e");
    }

    // 3. Also test current salt if present
    final currentSalt = await _masterPasswordService.getSaltBase64();
    if (currentSalt != null && currentSalt.isNotEmpty) {
      candidateSalts.add(currentSalt);
    }

    if (candidateSalts.isEmpty) {
      throw StateError("No historical salts found in cloud revisions or local storage.");
    }

    // 4. Test candidate salts against database records or revisions
    SecretKey? matchedKey;

    for (final saltBase64 in candidateSalts) {
      final salt = base64Decode(saltBase64);
      for (final secretKey in candidateSecretKeys) {
        try {
          final combined = '$oldPassphrase$secretKey';
          final testKey = await _cryptoService.deriveKey(combined, salt);

          // Test decrypting local database records
          final passwords = await db.select(db.passwords).get();
          bool keyMatches = false;
          for (final p in passwords) {
            try {
              await _cryptoService.decryptData(p.encryptedTitle, testKey);
              keyMatches = true;
              break;
            } catch (_) {}
          }

          if (!keyMatches) {
            final notes = await db.select(db.secureNotes).get();
            for (final n in notes) {
              try {
                await _cryptoService.decryptData(n.encryptedTitle, testKey);
                keyMatches = true;
                break;
              } catch (_) {}
            }
          }

          if (!keyMatches) {
            final cards = await db.select(db.paymentCards).get();
            for (final c in cards) {
              try {
                await _cryptoService.decryptData(c.encryptedTitle, testKey);
                keyMatches = true;
                break;
              } catch (_) {}
            }
          }

          // Also test decrypting revision payloads if local db had no match
          if (!keyMatches) {
            for (final revBytes in revisionPayloads) {
              try {
                List<int> encryptedPayload = revBytes;
                if (revBytes.length > 4) {
                  final byteData = ByteData.sublistView(
                    Uint8List.fromList(revBytes.sublist(0, 4)),
                  );
                  final jsonLen = byteData.getUint32(0, Endian.big);
                  if (jsonLen > 0 && jsonLen < 10000 && revBytes.length >= 4 + jsonLen) {
                    encryptedPayload = revBytes.sublist(4 + jsonLen);
                  }
                }
                final decryptedBytes = await _cryptoService.decryptBytes(encryptedPayload, testKey);
                final dynamic decoded = jsonDecode(utf8.decode(decryptedBytes));
                if (decoded is Map<String, dynamic> && decoded['format'] == 'json_v1') {
                  keyMatches = true;
                  break;
                }
              } catch (_) {}
            }
          }

          if (keyMatches) {
            matchedKey = testKey;
            break;
          }
        } catch (_) {}
      }
      if (matchedKey != null) break;
    }

    if (matchedKey == null) {
      throw const FormatException(
        "Passphrase did not match any previous vault encryption key. Please verify your previous Master Passphrase.",
      );
    }
    final recoveryKey = matchedKey;

    // 5. Re-encrypt all records in database
    int totalRecovered = await _masterPasswordService.reencryptDatabaseRecords(
      db: db,
      fromKey: recoveryKey,
      toKey: activeKey,
    );

    // If local database had 0 recovered records, try restoring from revision payloads
    if (totalRecovered == 0 && revisionPayloads.isNotEmpty) {
      for (final revBytes in revisionPayloads) {
        try {
          List<int> encryptedPayload = revBytes;
          if (revBytes.length > 4) {
            final byteData = ByteData.sublistView(
              Uint8List.fromList(revBytes.sublist(0, 4)),
            );
            final jsonLen = byteData.getUint32(0, Endian.big);
            if (jsonLen > 0 && jsonLen < 10000 && revBytes.length >= 4 + jsonLen) {
              encryptedPayload = revBytes.sublist(4 + jsonLen);
            }
          }
          final decryptedBytes = await _cryptoService.decryptBytes(encryptedPayload, recoveryKey);
          final dynamic decoded = jsonDecode(utf8.decode(decryptedBytes));
          if (decoded is Map<String, dynamic> && decoded['format'] == 'json_v1') {
            final rawPasswords = (decoded['passwords'] as List?) ?? [];
            final rawNotes = (decoded['notes'] as List?) ?? [];
            final rawCards = (decoded['cards'] as List?) ?? [];

            await db.transaction(() async {
              for (final p in rawPasswords) {
                if (p is! Map) continue;
                final map = Map<String, dynamic>.from(p);
                try {
                  final title = await _cryptoService.decryptData(map['encryptedTitle'] as String, recoveryKey);
                  final username = map['encryptedUsername'] != null
                      ? await _cryptoService.decryptData(map['encryptedUsername'] as String, recoveryKey)
                      : null;
                  final password = map['encryptedPassword'] != null
                      ? await _cryptoService.decryptData(map['encryptedPassword'] as String, recoveryKey)
                      : null;
                  final url = map['encryptedUrl'] != null
                      ? await _cryptoService.decryptData(map['encryptedUrl'] as String, recoveryKey)
                      : null;
                  final notes = map['encryptedNotes'] != null
                      ? await _cryptoService.decryptData(map['encryptedNotes'] as String, recoveryKey)
                      : null;

                  final newEncTitle = await _cryptoService.encryptData(title, activeKey);
                  final newEncUser = username != null ? await _cryptoService.encryptData(username, activeKey) : null;
                  final newEncPass = password != null ? await _cryptoService.encryptData(password, activeKey) : null;
                  final newEncUrl = url != null ? await _cryptoService.encryptData(url, activeKey) : null;
                  final newEncNotes = notes != null ? await _cryptoService.encryptData(notes, activeKey) : null;

                  await db.into(db.passwords).insertOnConflictUpdate(
                    Password(
                      id: map['id'] as String,
                      type: map['type'] as String? ?? 'login',
                      encryptedTitle: newEncTitle,
                      encryptedUsername: newEncUser,
                      encryptedPassword: newEncPass,
                      encryptedUrl: newEncUrl,
                      encryptedNotes: newEncNotes,
                      createdAt: DateTime.tryParse(map['createdAt'] as String? ?? '') ?? DateTime.now(),
                      updatedAt: DateTime.tryParse(map['updatedAt'] as String? ?? '') ?? DateTime.now(),
                      isDeleted: map['isDeleted'] as bool? ?? false,
                    ),
                  );
                  totalRecovered++;
                } catch (_) {}
              }

              for (final n in rawNotes) {
                if (n is! Map) continue;
                final map = Map<String, dynamic>.from(n);
                try {
                  final title = await _cryptoService.decryptData(map['encryptedTitle'] as String, recoveryKey);
                  final content = await _cryptoService.decryptData(map['encryptedContent'] as String, recoveryKey);

                  final newEncTitle = await _cryptoService.encryptData(title, activeKey);
                  final newEncContent = await _cryptoService.encryptData(content, activeKey);

                  await db.into(db.secureNotes).insertOnConflictUpdate(
                    SecureNote(
                      id: map['id'] as String,
                      encryptedTitle: newEncTitle,
                      encryptedContent: newEncContent,
                      createdAt: DateTime.tryParse(map['createdAt'] as String? ?? '') ?? DateTime.now(),
                      updatedAt: DateTime.tryParse(map['updatedAt'] as String? ?? '') ?? DateTime.now(),
                      isDeleted: map['isDeleted'] as bool? ?? false,
                    ),
                  );
                  totalRecovered++;
                } catch (_) {}
              }

              for (final c in rawCards) {
                if (c is! Map) continue;
                final map = Map<String, dynamic>.from(c);
                try {
                  final title = await _cryptoService.decryptData(map['encryptedTitle'] as String, recoveryKey);
                  final holder = await _cryptoService.decryptData(map['encryptedCardholderName'] as String, recoveryKey);
                  final number = await _cryptoService.decryptData(map['encryptedCardNumber'] as String, recoveryKey);
                  final expiry = await _cryptoService.decryptData(map['encryptedExpiryDate'] as String, recoveryKey);
                  final cvv = await _cryptoService.decryptData(map['encryptedCvv'] as String, recoveryKey);
                  final pin = map['encryptedPin'] != null
                      ? await _cryptoService.decryptData(map['encryptedPin'] as String, recoveryKey)
                      : null;
                  final notes = map['encryptedNotes'] != null
                      ? await _cryptoService.decryptData(map['encryptedNotes'] as String, recoveryKey)
                      : null;

                  final newEncTitle = await _cryptoService.encryptData(title, activeKey);
                  final newEncHolder = await _cryptoService.encryptData(holder, activeKey);
                  final newEncNumber = await _cryptoService.encryptData(number, activeKey);
                  final newEncExpiry = await _cryptoService.encryptData(expiry, activeKey);
                  final newEncCvv = await _cryptoService.encryptData(cvv, activeKey);
                  final newEncPin = pin != null ? await _cryptoService.encryptData(pin, activeKey) : null;
                  final newEncNotes = notes != null ? await _cryptoService.encryptData(notes, activeKey) : null;

                  await db.into(db.paymentCards).insertOnConflictUpdate(
                    PaymentCard(
                      id: map['id'] as String,
                      encryptedTitle: newEncTitle,
                      encryptedCardholderName: newEncHolder,
                      encryptedCardNumber: newEncNumber,
                      encryptedExpiryDate: newEncExpiry,
                      encryptedCvv: newEncCvv,
                      encryptedPin: newEncPin,
                      encryptedNotes: newEncNotes,
                      createdAt: DateTime.tryParse(map['createdAt'] as String? ?? '') ?? DateTime.now(),
                      updatedAt: DateTime.tryParse(map['updatedAt'] as String? ?? '') ?? DateTime.now(),
                      isDeleted: map['isDeleted'] as bool? ?? false,
                    ),
                  );
                  totalRecovered++;
                } catch (_) {}
              }
            });
            break;
          }
        } catch (_) {}
      }
    }

    // 6. Automatically backup the freshly recovered and re-encrypted vault to Google Drive
    try {
      await syncToCloud(null, true);
    } catch (e) {
      debugPrint("Post-recovery syncToCloud failed: $e");
    }

    return totalRecovered;
  }
}
