import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import '../../core/security/crypto_service.dart';
import '../../core/security/master_password_service.dart';
import '../../core/security/secret_key_service.dart';
import '../../data/database/database.dart';
import '../../data/database/connection/connection.dart';

class VaultBackupService {
  final CryptoService _cryptoService;
  final MasterPasswordService _masterPasswordService;
  final SecretKeyService _secretKeyService;

  static const List<int> _magicHeader = [0x4F, 0x4E, 0x45, 0x56]; // 'ONEV'
  static const int _formatVersion = 1;

  VaultBackupService(
    this._cryptoService,
    this._masterPasswordService,
    this._secretKeyService,
  );

  /// Exports local vault to a .onevault backup byte array.
  /// Prepend standardized container header:
  /// [4-byte Magic 'ONEV'] + [1-byte Version (1)] + [32-byte Salt] + [Ciphertext]
  /// Strictly excludes the Secret Key (2FA decoupled).
  Future<Uint8List> exportBackupBytes(AppDatabase db) async {
    final key = _masterPasswordService.activeKey;
    if (key == null) {
      throw StateError("Vault is locked. Cannot export backup.");
    }

    final saltBase64 = await _masterPasswordService.getSaltBase64();
    if (saltBase64 == null) {
      throw StateError("Vault salt missing. Cannot export backup.");
    }
    final saltBytes = base64Decode(saltBase64);

    // Flush WAL checkpoint to ensure database state is completely synchronized
    try {
      await db.customStatement('PRAGMA wal_checkpoint(TRUNCATE);');
    } catch (_) {}

    final passwords = await db.select(db.passwords).get();
    final notes = await db.select(db.secureNotes).get();
    final cards = await db.select(db.paymentCards).get();

    final payloadMap = {
      'version': 1,
      'createdAt': DateTime.now().toIso8601String(),
      'passwords': passwords.map((p) => p.toJson()).toList(),
      'notes': notes.map((n) => n.toJson()).toList(),
      'cards': cards.map((c) => c.toJson()).toList(),
    };

    final payloadJson = jsonEncode(payloadMap);
    final payloadBytes = utf8.encode(payloadJson);

    // Encrypt payload using active Vault Key
    final encryptedBytes = await _cryptoService.encryptBytes(payloadBytes, key);
    return Uint8List.fromList([
      ..._magicHeader,
      _formatVersion,
      ...saltBytes,
      ...encryptedBytes,
    ]);
  }

  DateTime _parseDateTime(dynamic v) {
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
    if (v is String) return DateTime.tryParse(v) ?? DateTime.now();
    return DateTime.now();
  }

  /// Restores vault from .onevault backup bytes, deriving the Argon2id key,
  /// closing any active database, purging old database files, creating a freshly keyed
  /// AppDatabase, and transactionally writing decrypted records.
  Future<AppDatabase> restoreInitialVaultFromBackup({
    required Uint8List backupBytes,
    required String passphrase,
    required String secretKey,
    AppDatabase? existingDbToClose,
    AppDatabase Function(String hexKey)? dbFactory,
  }) async {
    final normalizedSecretKey = _secretKeyService.encodeToCrockford(
      _secretKeyService.decodeFromCrockford(secretKey),
    );

    List<int> salt;
    List<int> ciphertextBytes;
    String saltBase64;

    final hasMagic = backupBytes.length >= 37 &&
        backupBytes[0] == _magicHeader[0] &&
        backupBytes[1] == _magicHeader[1] &&
        backupBytes[2] == _magicHeader[2] &&
        backupBytes[3] == _magicHeader[3];

    if (hasMagic) {
      salt = backupBytes.sublist(5, 37);
      saltBase64 = base64Encode(salt);
      ciphertextBytes = backupBytes.sublist(37);
    } else {
      final storedSalt = await _masterPasswordService.getSaltBase64();
      if (storedSalt == null) {
        throw StateError(
          "Backup file lacks required salt header and no local salt exists.",
        );
      }
      salt = base64Decode(storedSalt);
      saltBase64 = storedSalt;
      ciphertextBytes = backupBytes;
    }

    final combined = '$passphrase$normalizedSecretKey';
    final derivedKey = await _cryptoService.deriveKey(combined, salt);

    List<int> decryptedBytes;
    try {
      decryptedBytes =
          await _cryptoService.decryptBytes(ciphertextBytes, derivedKey);
    } catch (_) {
      throw const FormatException("Passphrase or Secret Key is incorrect.");
    }
    final payloadJson = utf8.decode(decryptedBytes);
    final dynamic decoded = jsonDecode(payloadJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException("Invalid backup JSON payload root");
    }
    final payloadMap = decoded;

    final rawPasswords = (payloadMap['passwords'] as List?) ?? [];
    final rawNotes = (payloadMap['notes'] as List?) ?? [];
    final rawCards = (payloadMap['cards'] as List?) ?? [];

    final passwordCompanions = <PasswordsCompanion>[];
    for (final item in rawPasswords) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final id = map['id']?.toString();
      final title = map['encryptedTitle']?.toString();
      if (id == null || title == null) continue;
      passwordCompanions.add(
        PasswordsCompanion(
          id: Value(id),
          type: Value(map['type'] as String? ?? 'login'),
          encryptedTitle: Value(title),
          encryptedUsername: Value(map['encryptedUsername'] as String?),
          encryptedPassword: Value(map['encryptedPassword'] as String?),
          encryptedUrl: Value(map['encryptedUrl'] as String?),
          encryptedNotes: Value(map['encryptedNotes'] as String?),
          createdAt: Value(_parseDateTime(map['createdAt'])),
          updatedAt: Value(_parseDateTime(map['updatedAt'])),
          isDeleted: Value(map['isDeleted'] as bool? ?? false),
        ),
      );
    }

    final noteCompanions = <SecureNotesCompanion>[];
    for (final item in rawNotes) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final id = map['id']?.toString();
      final title = map['encryptedTitle']?.toString();
      final content = map['encryptedContent']?.toString() ?? '';
      if (id == null || title == null) continue;
      noteCompanions.add(
        SecureNotesCompanion(
          id: Value(id),
          encryptedTitle: Value(title),
          encryptedContent: Value(content),
          createdAt: Value(_parseDateTime(map['createdAt'])),
          updatedAt: Value(_parseDateTime(map['updatedAt'])),
          isDeleted: Value(map['isDeleted'] as bool? ?? false),
        ),
      );
    }

    final cardCompanions = <PaymentCardsCompanion>[];
    for (final item in rawCards) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final id = map['id']?.toString();
      final title = map['encryptedTitle']?.toString();
      if (id == null || title == null) continue;
      cardCompanions.add(
        PaymentCardsCompanion(
          id: Value(id),
          encryptedTitle: Value(title),
          encryptedCardholderName: Value(map['encryptedCardholderName']?.toString() ?? ''),
          encryptedCardNumber: Value(map['encryptedCardNumber']?.toString() ?? ''),
          encryptedExpiryDate: Value(map['encryptedExpiryDate']?.toString() ?? ''),
          encryptedCvv: Value(map['encryptedCvv']?.toString() ?? ''),
          encryptedPin: Value(map['encryptedPin'] as String?),
          encryptedNotes: Value(map['encryptedNotes'] as String?),
          createdAt: Value(_parseDateTime(map['createdAt'])),
          updatedAt: Value(_parseDateTime(map['updatedAt'])),
          isDeleted: Value(map['isDeleted'] as bool? ?? false),
        ),
      );
    }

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
    final newDb = dbFactory != null
        ? dbFactory(hexKey)
        : AppDatabase(hexKey: hexKey);

    await newDb.transaction(() async {
      await newDb.delete(newDb.passwords).go();
      await newDb.delete(newDb.secureNotes).go();
      await newDb.delete(newDb.paymentCards).go();

      for (final p in passwordCompanions) {
        await newDb.into(newDb.passwords).insertOnConflictUpdate(p);
      }
      for (final n in noteCompanions) {
        await newDb.into(newDb.secureNotes).insertOnConflictUpdate(n);
      }
      for (final c in cardCompanions) {
        await newDb.into(newDb.paymentCards).insertOnConflictUpdate(c);
      }
    });

    final verificationEncrypted = await _cryptoService.encryptData(
      'VAULT_VALID',
      derivedKey,
    );
    await _masterPasswordService.updateSaltAndVerification(
      saltBase64,
      verificationEncrypted,
    );
    await _masterPasswordService.updateSessionKey(derivedKey);
    await _secretKeyService.saveSecretKey(normalizedSecretKey);

    return newDb;
  }

  /// Restores vault from .onevault backup bytes using provided passphrase and secretKey.
  /// Validates decrypted contents completely in-memory before writing to local DB.
  Future<void> restoreBackupBytes({
    required Uint8List backupBytes,
    required String passphrase,
    required String secretKey,
    required AppDatabase db,
  }) async {
    // 1. Normalize secret key
    final normalizedSecretKey = _secretKeyService.encodeToCrockford(
      _secretKeyService.decodeFromCrockford(secretKey),
    );

    // 2. Extract salt and ciphertext from container (or fallback to legacy)
    List<int> salt;
    List<int> ciphertextBytes;
    String saltBase64;

    final hasMagic = backupBytes.length >= 37 &&
        backupBytes[0] == _magicHeader[0] &&
        backupBytes[1] == _magicHeader[1] &&
        backupBytes[2] == _magicHeader[2] &&
        backupBytes[3] == _magicHeader[3];

    if (hasMagic) {
      salt = backupBytes.sublist(5, 37);
      saltBase64 = base64Encode(salt);
      ciphertextBytes = backupBytes.sublist(37);
    } else {
      final storedSalt = await _masterPasswordService.getSaltBase64();
      if (storedSalt == null) {
        throw StateError(
          "Backup file lacks required salt header and no local salt exists.",
        );
      }
      salt = base64Decode(storedSalt);
      saltBase64 = storedSalt;
      ciphertextBytes = backupBytes;
    }

    // 3. Derive Vault Key using Argon2id(passphrase + secretKey, salt)
    final combined = '$passphrase$normalizedSecretKey';
    final derivedKey = await _cryptoService.deriveKey(combined, salt);

    final activeKey = _masterPasswordService.activeKey;
    if (activeKey != null) {
      final activeBytes = await activeKey.extractBytes();
      final derivedBytes = await derivedKey.extractBytes();
      if (!listEquals(activeBytes, derivedBytes)) {
        throw const FormatException(
          "Backup encryption key does not match active vault key. Use restoreInitialVaultFromBackup for a full vault replacement.",
        );
      }
    }

    // 4. Decrypt payload
    List<int> decryptedBytes;
    try {
      decryptedBytes =
          await _cryptoService.decryptBytes(ciphertextBytes, derivedKey);
    } catch (_) {
      throw const FormatException("Passphrase or Secret Key is incorrect.");
    }
    final payloadJson = utf8.decode(decryptedBytes);
    final dynamic decoded = jsonDecode(payloadJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException("Invalid backup JSON payload root");
    }
    final payloadMap = decoded;

    final rawPasswords = (payloadMap['passwords'] as List?) ?? [];
    final rawNotes = (payloadMap['notes'] as List?) ?? [];
    final rawCards = (payloadMap['cards'] as List?) ?? [];

    // Parse records into Drift Companions in-memory
    final passwordCompanions = <PasswordsCompanion>[];
    for (final item in rawPasswords) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final id = map['id']?.toString();
      final title = map['encryptedTitle']?.toString();
      if (id == null || title == null) continue;
      passwordCompanions.add(
        PasswordsCompanion(
          id: Value(id),
          type: Value(map['type'] as String? ?? 'login'),
          encryptedTitle: Value(title),
          encryptedUsername: Value(map['encryptedUsername'] as String?),
          encryptedPassword: Value(map['encryptedPassword'] as String?),
          encryptedUrl: Value(map['encryptedUrl'] as String?),
          encryptedNotes: Value(map['encryptedNotes'] as String?),
          createdAt: Value(_parseDateTime(map['createdAt'])),
          updatedAt: Value(_parseDateTime(map['updatedAt'])),
          isDeleted: Value(map['isDeleted'] as bool? ?? false),
        ),
      );
    }

    final noteCompanions = <SecureNotesCompanion>[];
    for (final item in rawNotes) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final id = map['id']?.toString();
      final title = map['encryptedTitle']?.toString();
      final content = map['encryptedContent']?.toString() ?? '';
      if (id == null || title == null) continue;
      noteCompanions.add(
        SecureNotesCompanion(
          id: Value(id),
          encryptedTitle: Value(title),
          encryptedContent: Value(content),
          createdAt: Value(_parseDateTime(map['createdAt'])),
          updatedAt: Value(_parseDateTime(map['updatedAt'])),
          isDeleted: Value(map['isDeleted'] as bool? ?? false),
        ),
      );
    }

    final cardCompanions = <PaymentCardsCompanion>[];
    for (final item in rawCards) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final id = map['id']?.toString();
      final title = map['encryptedTitle']?.toString();
      if (id == null || title == null) continue;
      cardCompanions.add(
        PaymentCardsCompanion(
          id: Value(id),
          encryptedTitle: Value(title),
          encryptedCardholderName: Value(map['encryptedCardholderName']?.toString() ?? ''),
          encryptedCardNumber: Value(map['encryptedCardNumber']?.toString() ?? ''),
          encryptedExpiryDate: Value(map['encryptedExpiryDate']?.toString() ?? ''),
          encryptedCvv: Value(map['encryptedCvv']?.toString() ?? ''),
          encryptedPin: Value(map['encryptedPin'] as String?),
          encryptedNotes: Value(map['encryptedNotes'] as String?),
          createdAt: Value(_parseDateTime(map['createdAt'])),
          updatedAt: Value(_parseDateTime(map['updatedAt'])),
          isDeleted: Value(map['isDeleted'] as bool? ?? false),
        ),
      );
    }

    // 5. Transactional in-memory write (all-or-nothing anti-corruption guarantee)
    await db.transaction(() async {
      await db.delete(db.passwords).go();
      await db.delete(db.secureNotes).go();
      await db.delete(db.paymentCards).go();

      for (final p in passwordCompanions) {
        await db.into(db.passwords).insertOnConflictUpdate(p);
      }
      for (final n in noteCompanions) {
        await db.into(db.secureNotes).insertOnConflictUpdate(n);
      }
      for (final c in cardCompanions) {
        await db.into(db.paymentCards).insertOnConflictUpdate(c);
      }
    });

    // 6. Update verification token, session key, and Secret Key locally
    final verificationEncrypted = await _cryptoService.encryptData(
      'VAULT_VALID',
      derivedKey,
    );
    await _masterPasswordService.updateSaltAndVerification(
      saltBase64,
      verificationEncrypted,
    );
    await _masterPasswordService.updateSessionKey(derivedKey);
    await _secretKeyService.saveSecretKey(normalizedSecretKey);
  }
}

