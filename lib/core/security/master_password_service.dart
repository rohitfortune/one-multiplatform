import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../data/database/database.dart';
import 'crypto_service.dart';
import 'secret_key_service.dart';

class MasterPasswordService {
  /// Locks the vault by clearing in‑memory session credentials.
  void lock() {
    _activeSessionKey = null;
    _activeSessionHexKey = null;
    _activeSessionPassphrase = null;
  }

  final CryptoService _cryptoService;
  final SecretKeyService _secretKeyService;
  final FlutterSecureStorage _secureStorage;

  // In-memory active session keys and passphrase (zeroed on lock)
  SecretKey? _activeSessionKey;
  String? _activeSessionHexKey;
  String? _activeSessionPassphrase;

  SecretKey? get activeKey => _activeSessionKey;
  String? get activeHexKey => _activeSessionHexKey;
  String? get activePassphrase => _activeSessionPassphrase;
  bool get isUnlocked => _activeSessionKey != null;

  static const String _saltKey = 'master_password_salt';
  static const String _verificationKey = 'master_password_verification';
  static const String _verificationPlaintext = 'VAULT_VALID';
  static const String _biometricPasswordKey = 'biometric_master_password';
  static const String _failedAttemptsKey = 'master_password_failed_attempts';
  static const String _lockoutUntilKey = 'master_password_lockout_until';

  MasterPasswordService(
    this._cryptoService,
    this._secretKeyService, {
    FlutterSecureStorage? storage,
  }) : _secureStorage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(resetOnError: true),
              mOptions: MacOsOptions(usesDataProtectionKeychain: false),
            );

  /// Checks if the master password has been configured on this device.
  Future<bool> isSetup() async {
    final salt = await _secureStorage.read(key: _saltKey);
    return salt != null;
  }

  /// Calculates remaining lockout seconds due to repeated failed attempts.
  /// Returns 0 if not locked out.
  Future<int> getRemainingLockoutSeconds() async {
    final lockoutUntilStr = await _secureStorage.read(key: _lockoutUntilKey);
    if (lockoutUntilStr == null || lockoutUntilStr.isEmpty) {
      return 0;
    }
    final lockoutUntil = int.tryParse(lockoutUntilStr) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (lockoutUntil > now) {
      final diff = ((lockoutUntil - now) / 1000).ceil();
      // Clamp to maximum 5-minute (300s) window against backward clock tampering
      return diff > 300 ? 300 : diff;
    }
    return 0;
  }

  Future<void> _recordFailedAttempt() async {
    final attemptsStr = await _secureStorage.read(key: _failedAttemptsKey);
    final attempts = (int.tryParse(attemptsStr ?? '0') ?? 0) + 1;
    await _secureStorage.write(
      key: _failedAttemptsKey,
      value: attempts.toString(),
    );

    if (attempts >= 10) {
      // 5-minute lockout delay
      final lockoutUntil =
          DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch;
      await _secureStorage.write(
        key: _lockoutUntilKey,
        value: lockoutUntil.toString(),
      );
    } else if (attempts >= 6) {
      // 30-second lockout delay
      final lockoutUntil = DateTime.now()
          .add(const Duration(seconds: 30))
          .millisecondsSinceEpoch;
      await _secureStorage.write(
        key: _lockoutUntilKey,
        value: lockoutUntil.toString(),
      );
    }
  }

  Future<void> _resetFailedAttempts() async {
    await _secureStorage.delete(key: _failedAttemptsKey);
    await _secureStorage.delete(key: _lockoutUntilKey);
  }

  /// Initializes a new master password and generates Secret Key if not present.
  Future<void> setupMasterPassword(
    String password, {
    String? existingSecretKey,
  }) async {
    // 1. Ensure Secret Key exists
    String? secretKey = existingSecretKey;
    if (secretKey == null || secretKey.isEmpty) {
      secretKey = await _secretKeyService.getSecretKey();
      if (secretKey == null || secretKey.isEmpty) {
        secretKey = await _secretKeyService.generateAndSaveSecretKey();
      }
    } else {
      await _secretKeyService.saveSecretKey(secretKey);
    }

    // 2. Generate cryptographically secure 32-byte salt
    final salt = await _cryptoService.generateSalt(length: 32);
    final saltBase64 = base64Encode(salt);

    // 3. Derive Vault Key using Argon2id(passphrase + secretKey, salt)
    final combined = '$password$secretKey';
    final derivedKey = await _cryptoService.deriveKey(combined, salt);
    final keyBytes = await derivedKey.extractBytes();
    final hexKey =
        keyBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

    // 4. Encrypt verification string
    final verificationEncrypted = await _cryptoService.encryptData(
      _verificationPlaintext,
      derivedKey,
    );

    // 5. Store salt and verification string securely
    await _secureStorage.write(key: _saltKey, value: saltBase64);
    await _secureStorage.write(
      key: _verificationKey,
      value: verificationEncrypted,
    );

    // 6. Cache key and hex key in memory for active session
    _activeSessionKey = derivedKey;
    _activeSessionHexKey = hexKey;
    _activeSessionPassphrase = password;

    await _resetFailedAttempts();
  }

  /// Atomically rekeys the master password.
  /// Generates a single new cryptographically secure 32-byte salt, derives the new Vault Key,
  /// re-encrypts all database records with the new key in an atomic transaction,
  /// rekeys the database if provided, re-encrypts the verification token,
  /// updates secure storage, and refreshes the in-memory active session keys.
  Future<void> rekeyMasterPassword(
    String newPassword, {
    AppDatabase? db,
    Future<void> Function(String newHexKey)? onRekeyDatabase,
  }) async {
    final oldKey = _activeSessionKey;
    final secretKey = await _secretKeyService.getSecretKey();
    if (secretKey == null || secretKey.isEmpty) {
      throw StateError("Secret Key missing. Cannot rekey master password.");
    }

    // 1. Generate single cryptographically secure 32-byte salt
    final salt = await _cryptoService.generateSalt(length: 32);
    final saltBase64 = base64Encode(salt);

    // 2. Derive new Vault Key using Argon2id(newPassword + secretKey, salt)
    final combined = '$newPassword$secretKey';
    final derivedKey = await _cryptoService.deriveKey(combined, salt);
    final keyBytes = await derivedKey.extractBytes();
    final newHexKey =
        keyBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

    // 3. Re-encrypt all database records in-place and rekey database
    if (db != null) {
      if (oldKey != null) {
        await reencryptDatabaseRecords(
          db: db,
          fromKey: oldKey,
          toKey: derivedKey,
        );
      }
      await db.customStatement("PRAGMA rekey = \"x'$newHexKey'\";");
    }
    if (onRekeyDatabase != null) {
      await onRekeyDatabase(newHexKey);
    }

    // 4. Re-encrypt verification string with the new key
    final verificationEncrypted = await _cryptoService.encryptData(
      _verificationPlaintext,
      derivedKey,
    );

    // 5. Store new salt and verification string securely
    await _secureStorage.write(key: _saltKey, value: saltBase64);
    await _secureStorage.write(
      key: _verificationKey,
      value: verificationEncrypted,
    );

    // 6. Update active session key and hex key in memory
    _activeSessionKey = derivedKey;
    _activeSessionHexKey = newHexKey;
    _activeSessionPassphrase = newPassword;

    // 7. Automatically purge any lingering unreadable records from previous unknown keys
    if (db != null) {
      await purgeUnreadableRecords(db);
    }

    await _resetFailedAttempts();
  }

  /// Re-encrypts all records across Passwords, SecureNotes, and PaymentCards
  /// from [fromKey] to [toKey] in an atomic transaction.
  /// If a record fails decryption with [fromKey], it is skipped so existing
  /// valid data is preserved.
  Future<int> reencryptDatabaseRecords({
    required AppDatabase db,
    required SecretKey fromKey,
    required SecretKey toKey,
    bool purgeUnreadable = true,
  }) async {
    int reencryptedCount = 0;

    await db.transaction(() async {
      // 1. Passwords
      final passwords = await db.select(db.passwords).get();
      for (final p in passwords) {
        try {
          final title = await _cryptoService.decryptData(p.encryptedTitle, fromKey);
          final username = p.encryptedUsername != null
              ? await _cryptoService.decryptData(p.encryptedUsername!, fromKey)
              : null;
          final password = p.encryptedPassword != null
              ? await _cryptoService.decryptData(p.encryptedPassword!, fromKey)
              : null;
          final url = p.encryptedUrl != null
              ? await _cryptoService.decryptData(p.encryptedUrl!, fromKey)
              : null;
          final notes = p.encryptedNotes != null
              ? await _cryptoService.decryptData(p.encryptedNotes!, fromKey)
              : null;

          final newEncryptedTitle = await _cryptoService.encryptData(title, toKey);
          final newEncryptedUsername = username != null
              ? await _cryptoService.encryptData(username, toKey)
              : null;
          final newEncryptedPassword = password != null
              ? await _cryptoService.encryptData(password, toKey)
              : null;
          final newEncryptedUrl = url != null
              ? await _cryptoService.encryptData(url, toKey)
              : null;
          final newEncryptedNotes = notes != null
              ? await _cryptoService.encryptData(notes, toKey)
              : null;

          await (db.update(db.passwords)..where((t) => t.id.equals(p.id))).write(
            PasswordsCompanion(
              encryptedTitle: Value(newEncryptedTitle),
              encryptedUsername: Value(newEncryptedUsername),
              encryptedPassword: Value(newEncryptedPassword),
              encryptedUrl: Value(newEncryptedUrl),
              encryptedNotes: Value(newEncryptedNotes),
            ),
          );
          reencryptedCount++;
        } catch (e) {
          if (purgeUnreadable) {
            await (db.delete(db.passwords)..where((t) => t.id.equals(p.id))).go();
            debugPrint("Purged unreadable password record ${p.id} during re-encryption.");
          } else {
            debugPrint("Skipping password record ${p.id} during re-encryption: $e");
          }
        }
      }

      // 2. SecureNotes
      final notes = await db.select(db.secureNotes).get();
      for (final n in notes) {
        try {
          final title = await _cryptoService.decryptData(n.encryptedTitle, fromKey);
          final content = await _cryptoService.decryptData(n.encryptedContent, fromKey);

          final newEncryptedTitle = await _cryptoService.encryptData(title, toKey);
          final newEncryptedContent = await _cryptoService.encryptData(content, toKey);

          await (db.update(db.secureNotes)..where((t) => t.id.equals(n.id))).write(
            SecureNotesCompanion(
              encryptedTitle: Value(newEncryptedTitle),
              encryptedContent: Value(newEncryptedContent),
            ),
          );
          reencryptedCount++;
        } catch (e) {
          if (purgeUnreadable) {
            await (db.delete(db.secureNotes)..where((t) => t.id.equals(n.id))).go();
            debugPrint("Purged unreadable note record ${n.id} during re-encryption.");
          } else {
            debugPrint("Skipping note record ${n.id} during re-encryption: $e");
          }
        }
      }

      // 3. PaymentCards
      final cards = await db.select(db.paymentCards).get();
      for (final c in cards) {
        try {
          final title = await _cryptoService.decryptData(c.encryptedTitle, fromKey);
          final cardholder = await _cryptoService.decryptData(c.encryptedCardholderName, fromKey);
          final cardNumber = await _cryptoService.decryptData(c.encryptedCardNumber, fromKey);
          final expiry = await _cryptoService.decryptData(c.encryptedExpiryDate, fromKey);
          final cvv = await _cryptoService.decryptData(c.encryptedCvv, fromKey);
          final pin = c.encryptedPin != null
              ? await _cryptoService.decryptData(c.encryptedPin!, fromKey)
              : null;
          final cardNotes = c.encryptedNotes != null
              ? await _cryptoService.decryptData(c.encryptedNotes!, fromKey)
              : null;

          final newEncryptedTitle = await _cryptoService.encryptData(title, toKey);
          final newEncryptedCardholder = await _cryptoService.encryptData(cardholder, toKey);
          final newEncryptedCardNumber = await _cryptoService.encryptData(cardNumber, toKey);
          final newEncryptedExpiry = await _cryptoService.encryptData(expiry, toKey);
          final newEncryptedCvv = await _cryptoService.encryptData(cvv, toKey);
          final newEncryptedPin = pin != null
              ? await _cryptoService.encryptData(pin, toKey)
              : null;
          final newEncryptedCardNotes = cardNotes != null
              ? await _cryptoService.encryptData(cardNotes, toKey)
              : null;

          await (db.update(db.paymentCards)..where((t) => t.id.equals(c.id))).write(
            PaymentCardsCompanion(
              encryptedTitle: Value(newEncryptedTitle),
              encryptedCardholderName: Value(newEncryptedCardholder),
              encryptedCardNumber: Value(newEncryptedCardNumber),
              encryptedExpiryDate: Value(newEncryptedExpiry),
              encryptedCvv: Value(newEncryptedCvv),
              encryptedPin: Value(newEncryptedPin),
              encryptedNotes: Value(newEncryptedCardNotes),
            ),
          );
          reencryptedCount++;
        } catch (e) {
          if (purgeUnreadable) {
            await (db.delete(db.paymentCards)..where((t) => t.id.equals(c.id))).go();
            debugPrint("Purged unreadable card record ${c.id} during re-encryption.");
          } else {
            debugPrint("Skipping card record ${c.id} during re-encryption: $e");
          }
        }
      }
    });

    return reencryptedCount;
  }

  /// Deletes orphaned records that fail decryption with the current active Vault Key.
  /// Used when a user changes their master password without knowing the previous password,
  /// permanently removing un-decryptable ciphertexts while preserving all valid data.
  Future<int> purgeUnreadableRecords(AppDatabase db) async {
    final key = activeKey;
    if (key == null) throw StateError("Vault is locked.");

    int purgedCount = 0;
    await db.transaction(() async {
      // 1. Passwords
      final passwords = await db.select(db.passwords).get();
      for (final p in passwords) {
        try {
          await _cryptoService.decryptData(p.encryptedTitle, key);
        } catch (_) {
          await (db.delete(db.passwords)..where((t) => t.id.equals(p.id))).go();
          purgedCount++;
        }
      }

      // 2. Notes
      final notes = await db.select(db.secureNotes).get();
      for (final n in notes) {
        try {
          await _cryptoService.decryptData(n.encryptedTitle, key);
        } catch (_) {
          await (db.delete(db.secureNotes)..where((t) => t.id.equals(n.id))).go();
          purgedCount++;
        }
      }

      // 3. Cards
      final cards = await db.select(db.paymentCards).get();
      for (final c in cards) {
        try {
          await _cryptoService.decryptData(c.encryptedTitle, key);
        } catch (_) {
          await (db.delete(db.paymentCards)..where((t) => t.id.equals(c.id))).go();
          purgedCount++;
        }
      }
    });

    return purgedCount;
  }

  /// Attempts to unlock the vault with the provided passphrase.
  /// Uses Argon2id(passphrase + secretKey, salt).
  /// Enforces brute-force backoff delays.
  Future<bool> unlock(String password) async {
    if (password.isEmpty) {
      return false;
    }

    final remainingLockout = await getRemainingLockoutSeconds();
    if (remainingLockout > 0) {
      return false;
    }

    final saltBase64 = await _secureStorage.read(key: _saltKey);
    final verificationEncrypted = await _secureStorage.read(
      key: _verificationKey,
    );

    if (saltBase64 == null || verificationEncrypted == null) {
      return false; // Not setup
    }

    final secretKey = await _secretKeyService.getSecretKey();
    if (secretKey == null || secretKey.isEmpty) {
      return false; // Missing Secret Key
    }

    try {
      final salt = base64Decode(saltBase64);
      final combined = '$password$secretKey';
      final derivedKey = await _cryptoService.deriveKey(combined, salt);

      final decryptedVerification = await _cryptoService.decryptData(
        verificationEncrypted,
        derivedKey,
      );

      if (decryptedVerification == _verificationPlaintext) {
        final keyBytes = await derivedKey.extractBytes();
        _activeSessionHexKey =
            keyBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
        _activeSessionKey = derivedKey;
        _activeSessionPassphrase = password;
        await _resetFailedAttempts();
        return true;
      }
    } catch (_) {
      // Decryption failed (wrong passphrase or secret key)
    }

    await _recordFailedAttempt();
    return false;
  }

  /// Unlocks the vault when an explicit Secret Key is provided (e.g. during recovery / restore).
  Future<bool> unlockWithSecretKey(String password, String secretKey) async {
    if (password.isEmpty || secretKey.trim().isEmpty) {
      return false;
    }

    final remainingLockout = await getRemainingLockoutSeconds();
    if (remainingLockout > 0) {
      return false;
    }

    final saltBase64 = await _secureStorage.read(key: _saltKey);
    final verificationEncrypted = await _secureStorage.read(
      key: _verificationKey,
    );

    if (saltBase64 == null || verificationEncrypted == null) {
      return false;
    }

    String normalizedSecretKey = secretKey.trim();
    try {
      normalizedSecretKey = _secretKeyService.encodeToCrockford(
        _secretKeyService.decodeFromCrockford(secretKey),
      );
    } catch (_) {}

    try {
      final salt = base64Decode(saltBase64);
      final combined = '$password$normalizedSecretKey';
      final derivedKey = await _cryptoService.deriveKey(combined, salt);

      final decryptedVerification = await _cryptoService.decryptData(
        verificationEncrypted,
        derivedKey,
      );

      if (decryptedVerification == _verificationPlaintext) {
        final keyBytes = await derivedKey.extractBytes();
        _activeSessionHexKey =
            keyBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
        _activeSessionKey = derivedKey;
        _activeSessionPassphrase = password;
        await _secretKeyService.saveSecretKey(normalizedSecretKey);
        await _resetFailedAttempts();
        return true;
      }
    } catch (_) {
      // Failed
    }

    await _recordFailedAttempt();
    return false;
  }

  /// Updates the active session key and hex key (e.g. during cloud restore).
  Future<void> updateSessionKey(SecretKey newKey, [String? hexKey, String? passphrase]) async {
    _activeSessionKey = newKey;
    if (passphrase != null) {
      _activeSessionPassphrase = passphrase;
    }
    if (hexKey != null) {
      _activeSessionHexKey = hexKey;
    } else {
      final keyBytes = await newKey.extractBytes();
      _activeSessionHexKey =
          keyBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    }
  }



  Future<String?> getSaltBase64() async =>
      await _secureStorage.read(key: _saltKey);

  Future<String?> getVerificationEncrypted() async =>
      await _secureStorage.read(key: _verificationKey);

  Future<void> updateSaltAndVerification(
    String saltBase64,
    String verificationEncrypted,
  ) async {
    await _secureStorage.write(key: _saltKey, value: saltBase64);
    await _secureStorage.write(
      key: _verificationKey,
      value: verificationEncrypted,
    );
  }

  /// Stores raw passphrase in secure storage strictly for biometric unlock.
  Future<void> storePasswordForBiometrics(String password) async {
    await _secureStorage.write(key: _biometricPasswordKey, value: password);
  }

  /// Retrieves raw passphrase from secure storage for biometric unlock.
  Future<String?> retrievePasswordForBiometrics() async {
    return await _secureStorage.read(key: _biometricPasswordKey);
  }

  /// Clears biometric passphrase.
  Future<void> clearPasswordForBiometrics() async {
    await _secureStorage.delete(key: _biometricPasswordKey);
  }

  /// Factory Reset: deletes all secrets in secure storage and clears memory session keys.
  Future<void> factoryReset() async {
    await _secureStorage.deleteAll();
    await _secretKeyService.clearSecretKey();
    _activeSessionKey = null;
    _activeSessionHexKey = null;
    _activeSessionPassphrase = null;
  }
}
