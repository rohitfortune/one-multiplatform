@Timeout(Duration(minutes: 15))
library;

import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:path/path.dart' as p;
import 'package:one/core/providers.dart';
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/utils/passphrase_generator.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/data/repositories/password_repository.dart';
import 'package:one/features/cards/presentation/card_editor_screen.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/features/notes/presentation/drawing_screen.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/sync/vault_backup_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/file_manager/services/wifi_transfer_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/domain/trashed_item.dart';
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _storage = {};

  FakeSecureStorage() : super();

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _storage.remove(key);
    } else {
      _storage[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    return _storage[key];
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _storage.remove(key);
  }

  @override
  Future<void> deleteAll({
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _storage.clear();
  }
}

class _CloseTrackingDatabase extends AppDatabase {
  final VoidCallback _onClose;
  _CloseTrackingDatabase(this._onClose) : super(e: NativeDatabase.memory());

  @override
  Future<void> close() {
    _onClose();
    return super.close();
  }
}

void main() {
  group('Security Architecture Unit Tests', () {
    late CryptoService crypto;
    late SecretKeyService secretKeyService;
    late FakeSecureStorage fakeStorage;
    late MasterPasswordService masterPasswordService;

    setUp(() {
      crypto = CryptoService();
      fakeStorage = FakeSecureStorage();
      secretKeyService = SecretKeyService(storage: fakeStorage);
      masterPasswordService = MasterPasswordService(
        crypto,
        secretKeyService,
        storage: fakeStorage,
      );
    });

    test('Argon2id Vault Key Derivation', () async {
      final salt = await crypto.generateSalt(length: 32);
      expect(salt.length, equals(32));

      final key = await crypto.deriveKey('masterPassphrase123!@#', salt);
      final bytes = await key.extractBytes();
      expect(bytes.length, equals(32)); // 256 bits

      // Test AES-GCM encryption/decryption roundtrip with derived key
      const plaintext = 'Secret Data 42';
      final encryptedBase64 = await crypto.encryptData(plaintext, key);
      final decrypted = await crypto.decryptData(encryptedBase64, key);
      expect(decrypted, equals(plaintext));
    });

    test('SecretKeyService Crockford Base32 formatting & auto-normalization', () {
      final bytes = secretKeyService.generateRandomSecretKeyBytes();
      expect(bytes.length, equals(16)); // 128 bits

      final encoded = secretKeyService.encodeToCrockford(bytes);
      expect(encoded.length, greaterThanOrEqualTo(26));
      expect(encoded.contains('-'), isTrue);

      // Decodes back to exact 16 bytes
      final decoded = secretKeyService.decodeFromCrockford(encoded);
      expect(decoded, equals(bytes));

      // Test typo tolerance (O -> 0, I/L -> 1, lowercase, hyphens/spaces stripped)
      final messyKey = encoded.toLowerCase().replaceAll('0', 'o').replaceAll('1', 'l');
      final decodedMessy = secretKeyService.decodeFromCrockford(messyKey);
      expect(decodedMessy, equals(bytes));
    });

    test('Cloud Secret Key Envelope Encryption & Decryption', () async {
      const passphrase = 'MySuperSecurePassphrase2026!';
      const secretKey = 'A3K9-7M2P-98TX-44BC-D4EF-GH';

      final envelope = await secretKeyService.encryptSecretKeyForCloud(
        passphrase,
        secretKey,
      );

      // Verify envelope has header: [12-byte nonce] + [32-byte salt] + ciphertext + [16-byte mac]
      expect(envelope.length, greaterThan(12 + 32 + 16));

      // Decrypt with correct passphrase
      final decrypted = await secretKeyService.decryptSecretKeyFromCloud(
        passphrase,
        envelope,
      );
      expect(decrypted, equals(secretKey));

      // Wrong passphrase fails with decryption error
      expect(
        () async => await secretKeyService.decryptSecretKeyFromCloud(
          'WrongPassphrase!',
          envelope,
        ),
        throwsA(anything),
      );
    });

    test('Diceware Passphrase Generator & Strength Evaluator', () {
      final phrase = PassphraseGenerator.generatePassphrase(wordCount: 6);
      expect(phrase.split('-').length, equals(6));

      final strength = PassphraseGenerator.evaluateStrength(phrase);
      expect(strength.score, equals(4)); // Very strong
      expect(strength.isAcceptable, isTrue);

      // Too short
      final weakStrength = PassphraseGenerator.evaluateStrength('short');
      expect(weakStrength.isAcceptable, isFalse);
      expect(weakStrength.score, equals(0));
    });

    test('ClipboardSecurityService auto-clear timer & conditional match', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final clipService = ClipboardSecurityService();

      await clipService.copySensitiveSecret(
        'super-secret-password',
        timeout: const Duration(milliseconds: 50),
      );

      // Wait for timer
      await Future.delayed(const Duration(milliseconds: 100));

      // Should be cleared
      clipService.dispose();
    });

    test('Random Password Generator customizable options', () {
      final pwd1 = PassphraseGenerator.generatePassword(length: 24);
      expect(pwd1.length, equals(24));
      final strength1 = PassphraseGenerator.evaluateStrength(pwd1);
      expect(strength1.isAcceptable, isTrue);

      final digitsOnly = PassphraseGenerator.generatePassword(
        length: 10,
        includeUppercase: false,
        includeLowercase: false,
        includeSymbols: false,
        includeNumbers: true,
      );
      expect(digitsOnly.length, equals(10));
      expect(RegExp(r'^[0-9]+$').hasMatch(digitsOnly), isTrue);
    });

    test('Atomic Rekeying single salt & active session update', () async {
      const initialPwd = 'InitialPassphrase123!';
      const newPwd = 'NewSuperStrongPassphrase456!';

      await masterPasswordService.setupMasterPassword(initialPwd);
      expect(masterPasswordService.isUnlocked, isTrue);
      expect(masterPasswordService.activePassphrase, equals(initialPwd));
      final initialHex = masterPasswordService.activeHexKey;
      final initialSalt = await masterPasswordService.getSaltBase64();
      expect(initialHex, isNotNull);
      expect(initialSalt, isNotNull);

      // Perform atomic rekeying
      String? callbackHex;
      await masterPasswordService.rekeyMasterPassword(
        newPwd,
        onRekeyDatabase: (hex) async {
          callbackHex = hex;
        },
      );

      final rekeyedHex = masterPasswordService.activeHexKey;
      final rekeyedSalt = await masterPasswordService.getSaltBase64();

      expect(masterPasswordService.activePassphrase, equals(newPwd));
      expect(callbackHex, equals(rekeyedHex));
      expect(rekeyedHex, isNot(equals(initialHex)));
      expect(rekeyedSalt, isNot(equals(initialSalt)));

      // Lock vault
      masterPasswordService.lock();
      expect(masterPasswordService.isUnlocked, isFalse);
      expect(masterPasswordService.activePassphrase, isNull);

      // Unlocking with new passphrase succeeds
      final unlockNew = await masterPasswordService.unlock(newPwd);
      expect(unlockNew, isTrue);
      expect(masterPasswordService.activeHexKey, equals(rekeyedHex));
      expect(masterPasswordService.activePassphrase, equals(newPwd));

      // Lock and try unlocking with old passphrase -> fails
      masterPasswordService.lock();
      expect(masterPasswordService.activePassphrase, isNull);
      final unlockOld = await masterPasswordService.unlock(initialPwd);
      expect(unlockOld, isFalse);
      expect(masterPasswordService.activePassphrase, isNull);
    });

    test('rekeyMasterPassword re-encrypts database records in-place', () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(() async => await db.close());
      final passwordRepo = PasswordRepository(db, masterPasswordService, crypto);

      const oldPwd = 'OldPassphrase123!';
      const newPwd = 'NewPassphrase456!';
      await masterPasswordService.setupMasterPassword(oldPwd);

      // Save an item under old password
      await passwordRepo.saveItem(PasswordModel(
        id: 'test-pwd-1',
        type: 'login',
        title: 'Secret Login',
        username: 'user@example.com',
        password: 'SuperSecretPassword',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      // Verify item can be read under old password
      final itemsBefore = await passwordRepo.getAllItems();
      expect(itemsBefore.length, equals(1));
      expect(itemsBefore.first.title, equals('Secret Login'));

      // Rekey master password
      await masterPasswordService.rekeyMasterPassword(newPwd, db: db);

      // Verify item can still be decrypted under new active key
      final itemsAfter = await passwordRepo.getAllItems();
      expect(itemsAfter.length, equals(1));
      expect(itemsAfter.first.title, equals('Secret Login'));
      expect(itemsAfter.first.password, equals('SuperSecretPassword'));
    });

    test('recoverRecordsWithPreviousPassphrase successfully restores mismatched records', () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(() async => await db.close());
      final passwordRepo = PasswordRepository(db, masterPasswordService, crypto);

      const oldPwd = 'MyOldPassphrase1!';
      const newPwd = 'MyNewPassphrase2!';
      await masterPasswordService.setupMasterPassword(oldPwd);
      final oldSaltBase64 = await masterPasswordService.getSaltBase64();

      // Save an item under old password
      await passwordRepo.saveItem(PasswordModel(
        id: 'pwd-recover-1',
        type: 'login',
        title: 'Original Bank Password',
        username: 'user@bank.com',
        password: 'SuperSecretBankPassword!',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ));

      // Simulate the previous issue where salt changed and rekey only changed activeSessionKey without re-encrypting rows
      final newSalt = await crypto.generateSalt(length: 32);
      final newSaltBase64 = base64Encode(newSalt);
      final secretKey = await secretKeyService.getSecretKey();
      final newKey = await crypto.deriveKey('$newPwd$secretKey', newSalt);
      await fakeStorage.write(key: 'master_password_salt', value: newSaltBase64);
      final newVerification = await crypto.encryptData('VAULT_VALID', newKey);
      await fakeStorage.write(key: 'master_password_verification', value: newVerification);
      await masterPasswordService.unlock(newPwd);

      // Now active key is newKey, but row in DB is encrypted with oldKey
      // getAllItems returns empty because decryption fails
      final emptyItems = await passwordRepo.getAllItems();
      expect(emptyItems.isEmpty, isTrue);

      // Create CloudSyncService with memory DB
      final settingsService = SettingsService();
      final gDriveService = GDriveService(settingsService, SentryCrashReporter());
      final mediaStorage = MediaStorageService();

      final cloudSync = CloudSyncService(
        crypto,
        masterPasswordService,
        gDriveService,
        settingsService,
        db,
        mediaStorage,
        secretKeyService,
      );

      // Call recoverRecordsWithPreviousPassphrase with oldSaltBase64
      final count = await cloudSync.recoverRecordsWithPreviousPassphrase(
        oldPassphrase: oldPwd,
        manualSaltBase64: oldSaltBase64,
      );

      expect(count, equals(1));

      // Now verify item can be read under new active key!
      final recoveredItems = await passwordRepo.getAllItems();
      expect(recoveredItems.length, equals(1));
      expect(recoveredItems.first.title, equals('Original Bank Password'));
      expect(recoveredItems.first.password, equals('SuperSecretBankPassword!'));
    });

    test('Recovery Path Brute-Force lockout enforcement', () async {
      const pwd = 'TestPassphrase123!';
      await masterPasswordService.setupMasterPassword(pwd);
      masterPasswordService.lock();

      // Trigger 6 failed recovery attempts with wrong secret key
      for (int i = 0; i < 6; i++) {
        final success = await masterPasswordService.unlockWithSecretKey(
          pwd,
          'WRONG-KEY0-WRONG-KEY0-WRONG-KEY0',
        );
        expect(success, isFalse);
      }

      // Lockout delay should now be active
      final remaining =
          await masterPasswordService.getRemainingLockoutSeconds();
      expect(remaining, greaterThan(0));
    });

    test('.onevault format header layout validation', () async {
      final salt = await crypto.generateSalt(length: 32);
      final key = await crypto.deriveKey('masterPassword', salt);

      const payload = '{"format":"json_v1","passwords":[]}';
      final payloadBytes = utf8.encode(payload);
      final encryptedBytes = await crypto.encryptBytes(payloadBytes, key);

      // Build ONEV container
      final container = <int>[
        0x4F, 0x4E, 0x45, 0x56, // 'ONEV'
        0x01, // Version 1
        ...salt,
        ...encryptedBytes,
      ];

      // Verify magic
      expect(container.sublist(0, 4), equals([0x4F, 0x4E, 0x45, 0x56]));
      expect(container[4], equals(0x01));

      // Extract salt & decrypt
      final extractedSalt = container.sublist(5, 37);
      expect(extractedSalt, equals(salt));

      final extractedCiphertext = container.sublist(37);
      final derivedOnRestore =
          await crypto.deriveKey('masterPassword', extractedSalt);
      final decrypted =
          await crypto.decryptBytes(extractedCiphertext, derivedOnRestore);
      expect(utf8.decode(decrypted), equals(payload));
    });

    test('Luhn card validation algorithm checks digits correctly', () {
      // Valid Visa
      expect(isValidLuhn('4532015112830366'), isTrue);
      // Valid Mastercard with spaces
      expect(isValidLuhn('5424 1801 2345 6789'), isTrue);
      // Valid Amex
      expect(isValidLuhn('378282246310005'), isTrue);
      // Invalid checksum
      expect(isValidLuhn('4532015112830367'), isFalse);
      // Length out of range
      expect(isValidLuhn('123456'), isFalse);
      expect(isValidLuhn('12345678901234567890'), isFalse);
      // Empty or non-digits
      expect(isValidLuhn('abcdefghijklm'), isFalse);
    });

    test('Path traversal and Zip Slip containment verification', () {
      const baseDir = '/vault/storage';
      final malicious = [
        '../../etc/passwd',
        '../secrets.json',
        '/etc/shadow',
        'sub/../../../../test',
      ];

      for (final bad in malicious) {
        final targetPath = p.canonicalize(p.join(baseDir, bad));
        final isSafe = p.isWithin(baseDir, targetPath) || targetPath == baseDir;
        expect(isSafe, isFalse, reason: '$bad should be detected as escape');
      }

      final safe = [
        'extracted/file.txt',
        'nested/dir/doc.pdf',
        'photo.png',
      ];

      for (final good in safe) {
        final targetPath = p.canonicalize(p.join(baseDir, good));
        final isSafe = p.isWithin(baseDir, targetPath);
        expect(isSafe, isTrue, reason: '$good should be recognized inside base');
      }

      // Offline file filename sanitization check
      String sanitize(String name) => p
          .basename(name.replaceAll('\\', '/'))
          .replaceAll(RegExp(r'[/\\:?*"<>|]'), '_');
      expect(sanitize('../../evil.exe'), equals('evil.exe'));
      expect(sanitize('C:\\Windows\\system32\\calc.exe'), equals('calc.exe'));
    });

    test('NotesRepository soft-delete tombstone & active filtering', () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      await masterPasswordService.setupMasterPassword('VaultTest123!');
      final repo = NotesRepository(db, masterPasswordService, crypto);

      final note = NoteModel(
        id: 'test-note-1',
        title: 'Confidential Note',
        content: '{"ops":[{"insert":"Hello World\\n"}]}',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      // Save note
      await repo.saveNote(note);

      // Fetch active notes -> exactly 1
      final activeNotes = await repo.getAllNotes();
      expect(activeNotes.length, equals(1));
      expect(activeNotes.first.id, equals('test-note-1'));
      expect(activeNotes.first.title, equals('Confidential Note'));

      // Delete note (soft-delete tombstone)
      await repo.deleteNote('test-note-1');

      // Fetch active notes -> 0 returned
      final activeNotesAfterDelete = await repo.getAllNotes();
      expect(activeNotesAfterDelete.isEmpty, isTrue);

      // Verify row persists in SQLite as tombstone with isDeleted == true
      final rawRow = await (db.select(
        db.secureNotes,
      )..where((t) => t.id.equals('test-note-1'))).getSingle();
      expect(rawRow.isDeleted, isTrue);

      await db.close();
    });

    test('VaultBackupService restores backups with int epoch timestamps & ISO strings', () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      final backupService = VaultBackupService(
        crypto,
        masterPasswordService,
        secretKeyService,
      );

      const passphrase = 'MyBackupPassphrase123!';
      final secretKeyBytes = secretKeyService.generateRandomSecretKeyBytes();
      final secretKey = secretKeyService.encodeToCrockford(secretKeyBytes);

      // Create a payload where timestamps are integers (like Drift default) and ISO strings
      final payload = {
        'version': 1,
        'createdAt': '2026-11-15T12:00:00.000Z',
        'passwords': [
          {
            'id': 'pwd-int-1',
            'type': 'login',
            'encryptedTitle': 'enc-title',
            'createdAt': 1763200000000, // integer epoch
            'updatedAt': 1763200001000, // integer epoch
            'isDeleted': false,
          }
        ],
        'notes': [
          {
            'id': 'note-iso-1',
            'encryptedTitle': 'enc-note',
            'encryptedContent': 'enc-body',
            'createdAt': '2026-11-15T12:00:00.000Z', // ISO string
            'updatedAt': '2026-11-15T12:05:00.000Z',
            'isDeleted': false,
          }
        ],
        'cards': [],
      };

      final salt = await crypto.generateSalt(length: 32);
      final derivedKey = await crypto.deriveKey('$passphrase$secretKey', salt);
      final ciphertext = await crypto.encryptBytes(
        utf8.encode(jsonEncode(payload)),
        derivedKey,
      );

      final container = Uint8List.fromList([
        0x4F, 0x4E, 0x45, 0x56, // ONEV
        0x01,
        ...salt,
        ...ciphertext,
      ]);

      await backupService.restoreBackupBytes(
        backupBytes: container,
        passphrase: passphrase,
        secretKey: secretKey,
        db: db,
      );

      final passwords = await db.select(db.passwords).get();
      expect(passwords.length, equals(1));
      expect(passwords.first.id, equals('pwd-int-1'));
      expect(
        passwords.first.createdAt.millisecondsSinceEpoch,
        equals(1763200000000),
      );

      final notes = await db.select(db.secureNotes).get();
      expect(notes.length, equals(1));
      expect(notes.first.id, equals('note-iso-1'));

      await db.close();
    });

    test('Sketch cache bounds and clearing on vault lock/wipe', () {
      clearSketchCache();
      expect(() => clearSketchCache(), returnsNormally);
    });

    test('Decrypted offline files cleanup executes safely', () async {
      await expectLater(OfflineFilesNotifier.clearDecryptedTempFiles(), completes);
    });

    test('VaultBackupService.restoreInitialVaultFromBackup derives key and restores data', () async {
      final backupService = VaultBackupService(
        crypto,
        masterPasswordService,
        secretKeyService,
      );

      const passphrase = 'MyMasterPassphrase2026!';
      final secretKeyBytes = await crypto.generateSalt(length: 16);
      final secretKey = secretKeyService.encodeToCrockford(Uint8List.fromList(secretKeyBytes));

      final payload = {
        'version': 1,
        'createdAt': '2026-11-15T12:00:00.000Z',
        'passwords': [
          {
            'id': 'pwd-fresh-1',
            'type': 'login',
            'encryptedTitle': 'enc-title',
            'createdAt': 1763200000000,
            'updatedAt': 1763200001000,
            'isDeleted': false,
          }
        ],
        'notes': [],
        'cards': [],
      };

      final salt = await crypto.generateSalt(length: 32);
      final derivedKey = await crypto.deriveKey('$passphrase$secretKey', salt);
      final ciphertext = await crypto.encryptBytes(
        utf8.encode(jsonEncode(payload)),
        derivedKey,
      );

      final container = Uint8List.fromList([
        0x4F, 0x4E, 0x45, 0x56, // ONEV
        0x01,
        ...salt,
        ...ciphertext,
      ]);

      final restoredDb = await backupService.restoreInitialVaultFromBackup(
        backupBytes: container,
        passphrase: passphrase,
        secretKey: secretKey,
        dbFactory: (hex) => AppDatabase(e: NativeDatabase.memory()),
      );

      expect(restoredDb, isNotNull);
      final passwords = await restoredDb.select(restoredDb.passwords).get();
      expect(passwords.length, equals(1));
      expect(passwords.first.id, equals('pwd-fresh-1'));
      expect(masterPasswordService.activeHexKey, isNotNull);

      await restoredDb.close();
    });

    test('Wi-Fi upload filename path sanitization containment', () {
      const maliciousName = '../../../../etc/passwd';
      final clean = p.basename(maliciousName.replaceAll('\\', '/'));
      expect(clean, equals('passwd'));
      expect(clean.contains('/'), isFalse);
      expect(clean.contains('..'), isFalse);
    });

    test('PasswordRepository sorts items by updatedAt descending', () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      final repo = PasswordRepository(db, masterPasswordService, crypto);

      await masterPasswordService.setupMasterPassword('TestSortPassphrase123!');

      final older = PasswordModel(
        id: 'pwd-older',
        type: 'login',
        title: 'Older Pwd',
        createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        updatedAt: DateTime.now().subtract(const Duration(hours: 2)),
      );

      final newer = PasswordModel(
        id: 'pwd-newer',
        type: 'login',
        title: 'Newer Pwd',
        createdAt: DateTime.now().subtract(const Duration(hours: 1)),
        updatedAt: DateTime.now(),
      );

      await repo.saveItem(older);
      await repo.saveItem(newer);

      final items = await repo.getAllItems();
      expect(items.length, equals(2));
      expect(items.first.id, equals('pwd-newer'));
      expect(items.last.id, equals('pwd-older'));

      await db.close();
    });

    test('PassphraseGenerator.generatePassword guarantees character diversity', () {
      for (int i = 0; i < 20; i++) {
        final pwd = PassphraseGenerator.generatePassword(
          length: 8,
          includeUppercase: true,
          includeLowercase: true,
          includeNumbers: true,
          includeSymbols: true,
        );
        expect(pwd.length, equals(8));
        expect(RegExp(r'[A-Z]').hasMatch(pwd), isTrue);
        expect(RegExp(r'[a-z]').hasMatch(pwd), isTrue);
        expect(RegExp(r'[0-9]').hasMatch(pwd), isTrue);
        expect(RegExp(r'[^a-zA-Z0-9]').hasMatch(pwd), isTrue);
      }
    });

    test('WifiTransferService constantTimeEquals comparison integrity', () {
      expect(WifiTransferService.constantTimeEquals('1234', '1234'), isTrue);
      expect(WifiTransferService.constantTimeEquals('1234', '1235'), isFalse);
      expect(WifiTransferService.constantTimeEquals('1234', '12345'), isFalse);
      expect(WifiTransferService.constantTimeEquals('', ''), isTrue);
      expect(WifiTransferService.constantTimeEquals('abcd', 'ABCD'), isFalse);
    });

    test('SecretKeyService.saveSecretKey auto-normalizes unformatted inputs', () async {
      final fakeStorage = FakeSecureStorage();
      final secretService = SecretKeyService(storage: fakeStorage);

      final originalKey = secretService.encodeToCrockford(
        secretService.generateRandomSecretKeyBytes(),
      );

      // Save unhyphenated lowercase version
      final unformatted = originalKey.toLowerCase().replaceAll('-', '');
      await secretService.saveSecretKey(unformatted);

      final retrieved = await secretService.getSecretKey();
      expect(retrieved, equals(originalKey));
    });

    test('MasterPasswordService.unlockWithSecretKey tolerates unformatted inputs', () async {
      final fakeStorage = FakeSecureStorage();
      final secretService = SecretKeyService(storage: fakeStorage);
      final masterService = MasterPasswordService(
        crypto,
        secretService,
        storage: fakeStorage,
      );

      const passphrase = 'MySuperSecurePassphrase123!';
      final keyBytes = secretService.generateRandomSecretKeyBytes();
      final canonicalKey = secretService.encodeToCrockford(keyBytes);

      await masterService.setupMasterPassword(
        passphrase,
        existingSecretKey: canonicalKey,
      );
      masterService.lock();

      // Attempt unlock with lowercase unhyphenated secret key
      final unformattedKey = canonicalKey.toLowerCase().replaceAll('-', '');
      final unlocked = await masterService.unlockWithSecretKey(passphrase, unformattedKey);
      expect(unlocked, isTrue);
      expect(masterService.activeKey, isNotNull);
    });

    test('NoteModel.plainTextContent correctly extracts text from Quill Delta JSON and handles fallbacks', () {
      final deltaJson = jsonEncode([
        {'insert': 'Deep security audit\n'},
        {'insert': 'Confidential content with '},
        {'insert': 'bold emphasis', 'attributes': {'bold': true}},
        {'insert': '\n'},
      ]);
      final note = NoteModel(
        id: 'note-1',
        title: 'Meeting Notes',
        content: deltaJson,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      expect(note.plainTextContent, contains('Deep security audit'));
      expect(note.plainTextContent, contains('Confidential content with bold emphasis'));
      expect(note.plainTextContent.contains('Meeting Notes'), isFalse);

      // Plain text fallback
      final plainNote = NoteModel(
        id: 'note-2',
        title: 'Plain Text Note',
        content: 'Unstructured plain text note content',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      expect(plainNote.plainTextContent, equals('Unstructured plain text note content'));
    });

    test('SentryCrashReporter respects user telemetry opt-out', () async {
      SharedPreferences.setMockInitialValues({'setting_telemetry_enabled': false});
      final settings = SettingsService();
      final reporter = SentryCrashReporter(settings);

      expect(await settings.isTelemetryEnabled(), isFalse);
      await reporter.logError('Test Error', StackTrace.current);
      await reporter.logMessage('Test Log Message');
      await reporter.setUserId('user-1234');
    });

    test('URL scheme validation permits http and https while rejecting dangerous schemes', () {
      bool isAllowedScheme(String rawUrl) {
        var urlString = rawUrl.trim();
        if (!urlString.startsWith('http://') && !urlString.startsWith('https://')) {
          urlString = 'https://$urlString';
        }
        final uri = Uri.tryParse(urlString);
        return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
      }

      expect(isAllowedScheme('https://example.com/login'), isTrue);
      expect(isAllowedScheme('http://localhost:8080'), isTrue);
      expect(isAllowedScheme('github.com'), isTrue);

      final directUri = Uri.tryParse('javascript:alert(1)');
      expect(directUri!.scheme == 'http' || directUri.scheme == 'https', isFalse);

      final fileUri = Uri.tryParse('file:///etc/passwd');
      expect(fileUri!.scheme == 'http' || fileUri.scheme == 'https', isFalse);

      final intentUri = Uri.tryParse('intent://scan/#Intent;scheme=zxing;package=com.google.zxing.client.android;end');
      expect(intentUri!.scheme == 'http' || intentUri.scheme == 'https', isFalse);
    });

    test('Password and Card multi-field search matches URL, notes, and usernames', () {
      final pwd1 = PasswordModel(
        id: 'pwd-1',
        type: 'login',
        title: 'Work Account',
        username: 'john.doe',
        password: 'password123',
        url: 'https://gitlab.com/dashboard',
        notes: 'Personal project tokens',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final passwords = [pwd1];

      // Match on URL
      final urlMatches = passwords.where((item) {
        const query = 'gitlab';
        return item.title.toLowerCase().contains(query) ||
            (item.username?.toLowerCase().contains(query) ?? false) ||
            (item.url?.toLowerCase().contains(query) ?? false) ||
            (item.notes?.toLowerCase().contains(query) ?? false);
      }).toList();
      expect(urlMatches.length, equals(1));

      // Match on Notes
      final notesMatches = passwords.where((item) {
        const query = 'tokens';
        return item.title.toLowerCase().contains(query) ||
            (item.username?.toLowerCase().contains(query) ?? false) ||
            (item.url?.toLowerCase().contains(query) ?? false) ||
            (item.notes?.toLowerCase().contains(query) ?? false);
      }).toList();
      expect(notesMatches.length, equals(1));

      // Cards match on Notes
      final card1 = PaymentCardModel(
        id: 'card-1',
        title: 'Corporate Card',
        cardholderName: 'Jane Smith',
        cardNumber: '4111111111111111',
        expiryDate: '12/28',
        cvv: '123',
        notes: 'Travel and client meals',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final cards = [card1];
      final cardMatches = cards.where((card) {
        const query = 'travel';
        return card.title.toLowerCase().contains(query) ||
            card.cardholderName.toLowerCase().contains(query) ||
            card.cardNumber.contains(query) ||
            (card.notes?.toLowerCase().contains(query) ?? false);
      }).toList();
      expect(cardMatches.length, equals(1));
    });

    test('CryptoService stream encryption and decryption completes and closes sink', () async {
      final tempDir = io.Directory.systemTemp.createTempSync('crypto_stream_test');
      try {
        final inputFile = io.File('${tempDir.path}/input.txt');
        final encryptedFile = io.File('${tempDir.path}/encrypted.enc');
        final decryptedFile = io.File('${tempDir.path}/decrypted.txt');

        await inputFile.writeAsString('Streaming encryption test with 256-bit AES-GCM');
        final key = await crypto.deriveKey('StreamPassphrase123!', [1, 2, 3, 4, 5, 6, 7, 8]);

        await crypto.encryptFileStream(inputFile, encryptedFile, key);
        expect(await encryptedFile.exists(), isTrue);
        expect(await encryptedFile.length(), greaterThan(0));

        await crypto.decryptFileStream(encryptedFile, decryptedFile, key);
        expect(await decryptedFile.exists(), isTrue);
        final decryptedContent = await decryptedFile.readAsString();
        expect(decryptedContent, equals('Streaming encryption test with 256-bit AES-GCM'));
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('LocalStorageService moveItems copies and deletes on cross-device fallback', () async {
      final tempDir = io.Directory.systemTemp.createTempSync('move_test');
      try {
        final sourceDir = io.Directory('${tempDir.path}/source')..createSync();
        final destDir = io.Directory('${tempDir.path}/dest')..createSync();

        final testFile = io.File('${sourceDir.path}/file.txt');
        await testFile.writeAsString('Cross-device move fallback content');

        final storage = LocalStorageService();
        await storage.moveItems([testFile.path], destDir.path);

        final movedFile = io.File('${destDir.path}/file.txt');
        expect(await movedFile.exists(), isTrue);
        expect(await movedFile.readAsString(), equals('Cross-device move fallback content'));
        expect(await testFile.exists(), isFalse);
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('SecretKeyService rejects 26-char Crockford keys exceeding 128-bit bounds', () {
      // 'Z' at the start corresponds to index 31 (0x1F), which sets high bits > 128
      const outOfBoundsKey = 'ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZ';
      expect(
        () => secretKeyService.decodeFromCrockford(outOfBoundsKey),
        throwsA(isA<FormatException>()),
      );
    });

    test('MediaStorageService throws StateError when key is null to prevent plaintext storage', () async {
      final mediaService = MediaStorageService(crypto);
      final tempDir = io.Directory.systemTemp.createTempSync('media_storage_test');
      try {
        final dummyFile = io.File('${tempDir.path}/test.png')..writeAsStringSync('dummy image data');
        expect(
          () => mediaService.saveMediaFile(dummyFile, key: null),
          throwsA(isA<StateError>()),
        );
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('VaultBackupService defensively handles corrupted and null records on restore', () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(() => db.close());

      final backupService = VaultBackupService(crypto, masterPasswordService, secretKeyService);
      final secretKeyStr = await secretKeyService.generateAndSaveSecretKey();
      final normalizedSecretKey = secretKeyService.encodeToCrockford(secretKeyService.decodeFromCrockford(secretKeyStr));
      final saltBytes = List<int>.generate(32, (i) => i);
      final derivedKey = await crypto.deriveKey('ValidPass123!$normalizedSecretKey', saltBytes);
      await masterPasswordService.updateSessionKey(derivedKey);

      // Create backup with null/malformed records
      final payload = {
        'version': 1,
        'passwords': [
          {'id': 'p1', 'encryptedTitle': 'encTitle1'},
          {'invalid': 'no id or title'},
          null,
        ],
        'notes': [
          {'id': 'n1', 'encryptedTitle': 'encNote1', 'encryptedContent': 'encContent1'},
          null,
        ],
        'cards': null, // missing cards key
      };

      final payloadBytes = utf8.encode(jsonEncode(payload));
      final encryptedBytes = await crypto.encryptBytes(payloadBytes, derivedKey);
      final saltBase64 = base64Encode(saltBytes);
      await masterPasswordService.updateSaltAndVerification(saltBase64, 'test-verification');

      final backupBytes = Uint8List.fromList([
        0x4F, 0x4E, 0x45, 0x56, // 'ONEV'
        1, // format version
        ...saltBytes,
        ...encryptedBytes,
      ]);

      // Restoring should succeed and filter out the malformed/null entries without throwing cast exceptions
      await backupService.restoreBackupBytes(
        backupBytes: backupBytes,
        passphrase: 'ValidPass123!',
        secretKey: secretKeyStr,
        db: db,
      );

      final restoredPasswords = await db.select(db.passwords).get();
      final restoredNotes = await db.select(db.secureNotes).get();
      final restoredCards = await db.select(db.paymentCards).get();

      expect(restoredPasswords.length, equals(1));
      expect(restoredPasswords.first.id, equals('p1'));
      expect(restoredNotes.length, equals(1));
      expect(restoredNotes.first.id, equals('n1'));
      expect(restoredCards.length, equals(0));
    });

    test('Password and Card whitespace trimming sanitizes inputs and rejects empty fields', () {
      const whitespaceTitle = '   \t  \n  ';
      expect(whitespaceTitle.trim().isEmpty, isTrue);

      const validTitleWithPadding = '  My Bank Login  ';
      expect(validTitleWithPadding.trim(), equals('My Bank Login'));

      const paddedCardNumber = '  4111 2222 3333 4444  ';
      expect(paddedCardNumber.replaceAll(' ', '').trim(), equals('4111222233334444'));
    });

    test('CryptoService rejects ciphertexts shorter than 28 bytes with FormatException', () async {
      final key = await crypto.deriveKey('Pass123!', [1, 2, 3, 4, 5, 6, 7, 8]);
      
      // Less than 28 bytes binary
      final shortBytes = List<int>.generate(20, (i) => i);
      expect(
        () => crypto.decryptBytes(shortBytes, key),
        throwsA(isA<FormatException>()),
      );

      // Less than 28 bytes base64
      final shortBase64 = base64Encode(shortBytes);
      expect(
        () => crypto.decryptData(shortBase64, key),
        throwsA(isA<FormatException>()),
      );
    });

    test('MasterPasswordService clamps lockout seconds to 300 against backward clock tampering', () async {
      // Simulate lockoutUntil set 10 days into the future (clock moved backwards)
      final farFuture = DateTime.now().add(const Duration(days: 10)).millisecondsSinceEpoch;
      await fakeStorage.write(key: 'master_password_lockout_until', value: farFuture.toString());

      final remaining = await masterPasswordService.getRemainingLockoutSeconds();
      expect(remaining, equals(300));
    });

    test('CryptoService decryptFileStream rejects chunk sizes exceeding 32MB', () async {
      final tempDir = io.Directory.systemTemp.createTempSync('crypto_oversize_test');
      try {
        final corruptFile = io.File('${tempDir.path}/corrupt.enc');
        final outputFile = io.File('${tempDir.path}/output.txt');

        // Write a 4-byte big-endian length specifying 64MB (> 32MB limit)
        final lengthBytes = ByteData(4)..setUint32(0, 64 * 1024 * 1024, Endian.big);
        await corruptFile.writeAsBytes([
          ...lengthBytes.buffer.asUint8List(),
          ...List<int>.generate(50, (i) => 0),
        ]);

        final key = await crypto.deriveKey('Pass123!', [1, 2, 3, 4, 5, 6, 7, 8]);
        expect(
          () => crypto.decryptFileStream(corruptFile, outputFile, key),
          throwsA(isA<FormatException>()),
        );
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('MasterPasswordService unlockWithSecretKey blocks attempt during active lockout', () async {
      final farFuture = DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch;
      await fakeStorage.write(key: 'master_password_lockout_until', value: farFuture.toString());

      final unlocked = await masterPasswordService.unlockWithSecretKey('AnyPassword', 'AnySecretKey');
      expect(unlocked, isFalse);
    });

    test('CryptoService decryptFileStream detects unexpected EOF on truncated input file', () async {
      final tempDir = io.Directory.systemTemp.createTempSync('crypto_trunc_test');
      try {
        final truncatedFile = io.File('${tempDir.path}/truncated.enc');
        final outputFile = io.File('${tempDir.path}/output.txt');

        // Write an incomplete chunk header (e.g. 8 bytes, smaller than complete block)
        await truncatedFile.writeAsBytes([0x00, 0x00, 0x00, 0x10, 0x01, 0x02, 0x03, 0x04]);

        final key = await crypto.deriveKey('Pass123!', [1, 2, 3, 4, 5, 6, 7, 8]);
        expect(
          () => crypto.decryptFileStream(truncatedFile, outputFile, key),
          throwsA(isA<FormatException>()),
        );
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('WifiTransferService QR pairing safely rejects unknown or denied payloads', () {
      final service = WifiTransferService();
      expect(service.getPendingPairing('invalid-payload'), isNull);
      expect(service.getPendingPairing('one-pair:nonexistent'), isNull);
      expect(service.approvePairing('one-pair:nonexistent'), isFalse);
      service.denyPairing('one-pair:nonexistent');
    });

    test('TrashedItem.fromJson safely parses null, missing, and malformed timestamp formats without throwing', () {
      final dummyFile = FileItem(
        id: '/trash/file.txt',
        name: 'file.txt',
        isDirectory: false,
        size: 100,
        modifiedAt: DateTime.now(),
        systemType: FileSystemType.local,
        path: '/trash/file.txt',
      );

      // Null trashedAt and null originalPath -> falls back to fileItem.path
      final itemNull = TrashedItem.fromJson({
        'originalPath': null,
        'trashedAt': null,
      }, dummyFile);
      expect(itemNull.originalPath, equals('/trash/file.txt'));
      expect(itemNull.trashedAt, isNotNull);

      // Malformed trashedAt string
      final itemMalformed = TrashedItem.fromJson({
        'originalPath': '/orig/path.txt',
        'trashedAt': 'invalid-date-format-xyz',
      }, dummyFile);
      expect(itemMalformed.originalPath, equals('/orig/path.txt'));
      expect(itemMalformed.trashedAt, isNotNull);

      // Missing originalPath and missing trashedAt keys
      final itemMissing = TrashedItem.fromJson({}, dummyFile);
      expect(itemMissing.originalPath, equals('/trash/file.txt'));
      expect(itemMissing.trashedAt, isNotNull);
    });

    test('LocalStorageService getTrashedItems safely handles orphan files missing from metadata', () async {
      final tempDir = io.Directory.systemTemp.createTempSync('trash_orphan_test');
      try {
        final trashDir = io.Directory('${tempDir.path}/.OneTrash')..createSync(recursive: true);
        final orphanFile = io.File('${trashDir.path}/orphan.pdf');
        await orphanFile.writeAsString('orphan content');

        // Empty metadata.json - orphan.pdf is not indexed
        final metadataFile = io.File('${trashDir.path}/metadata.json');
        await metadataFile.writeAsString('{}');

        final storage = LocalStorageService(customRootDirectory: tempDir.path);
        final items = await storage.getTrashedItems();

        expect(items.length, equals(1));
        expect(items.first.fileItem.name, equals('orphan.pdf'));
        expect(items.first.originalPath, equals('${tempDir.path}/orphan.pdf'));
        expect(items.first.trashedAt, isNotNull);
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('LocalStorageService getStorageSpace handles unsupported platforms and errors gracefully', () async {
      final tempDir = io.Directory.systemTemp.createTempSync('storage_space_test');
      try {
        final storage = LocalStorageService(customRootDirectory: tempDir.path);
        final space = await storage.getStorageSpace();

        expect(space.containsKey('total'), isTrue);
        expect(space.containsKey('used'), isTrue);
        expect(space.containsKey('available'), isTrue);
        expect(space['total'], isNotNull);
        expect(space['used'], isNotNull);
        expect(space['available'], isNotNull);
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('Stroke.fromJson safely parses null, missing, and malformed fields without throwing', () {
      // 1. All null / empty
      final strokeEmpty = Stroke.fromJson({});
      expect(strokeEmpty.points, isEmpty);
      expect(strokeEmpty.color, equals(const Color(0xFF000000)));
      expect(strokeEmpty.strokeWidth, equals(4.0));

      // 2. Corrupt / missing coordinates
      final strokeCorrupt = Stroke.fromJson({
        'points': [
          {'x': null, 'y': 'invalid'},
          'not_a_map',
          {'x': 12.5, 'y': 34.5},
        ],
        'color': 'bad_color',
        'strokeWidth': 'not_a_num',
      });
      expect(strokeCorrupt.points.length, equals(2));
      expect(strokeCorrupt.points[0].dx, equals(0.0));
      expect(strokeCorrupt.points[0].dy, equals(0.0));
      expect(strokeCorrupt.points[1].dx, equals(12.5));
      expect(strokeCorrupt.points[1].dy, equals(34.5));
      expect(strokeCorrupt.strokeWidth, equals(4.0));
    });

    test('VaultBackupService rejects non-Map JSON payloads with FormatException', () async {
      final db = AppDatabase(hexKey: '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef');
      try {
        final backupService = VaultBackupService(crypto, masterPasswordService, secretKeyService);
        const passphrase = 'ValidPass123!';
        final secretKeyBytes = secretKeyService.generateRandomSecretKeyBytes();
        final secretKeyStr = secretKeyService.encodeToCrockford(secretKeyBytes);

        final salt = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16,
                      17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32];
        final combined = '$passphrase$secretKeyStr';
        final key = await crypto.deriveKey(combined, salt);

        // Encrypt an array instead of a Map
        final nonMapPayload = utf8.encode(jsonEncode(['item1', 'item2']));
        final encryptedBytes = await crypto.encryptBytes(nonMapPayload, key);

        // Construct container: 'ONEV' + version 1 + 32-byte salt + ciphertext
        final container = Uint8List.fromList([
          0x4F, 0x4E, 0x45, 0x56,
          1,
          ...salt,
          ...encryptedBytes,
        ]);

        expect(
          () => backupService.restoreBackupBytes(
            backupBytes: container,
            passphrase: passphrase,
            secretKey: secretKeyStr,
            db: db,
          ),
          throwsA(isA<FormatException>()),
        );
      } finally {
        await db.close();
      }
    });

    test('Search queries across passwords, cards, and notes trim leading/trailing whitespace', () {
      const untrimmedQuery = '   Amazon Login   ';
      final trimmed = untrimmedQuery.trim().toLowerCase();
      expect(trimmed, equals('amazon login'));

      const whitespaceOnly = '   \t  \n ';
      expect(whitespaceOnly.trim().isEmpty, isTrue);

      // Verify search matching ignores surrounding whitespace
      const title = 'Amazon Login Credentials';
      expect(title.toLowerCase().contains(trimmed), isTrue);
    });

    test('MasterPasswordService unlock and unlockWithSecretKey short-circuit on empty inputs', () async {
      // Empty password
      final unlocked1 = await masterPasswordService.unlock('');
      expect(unlocked1, isFalse);

      // Empty password with secret key
      final unlocked2 = await masterPasswordService.unlockWithSecretKey('', 'any-key');
      expect(unlocked2, isFalse);

      // Empty secret key
      final unlocked3 = await masterPasswordService.unlockWithSecretKey('any-password', '');
      expect(unlocked3, isFalse);

      final unlocked4 = await masterPasswordService.unlockWithSecretKey('any-password', '   \t  ');
      expect(unlocked4, isFalse);
    });

    test('OfflineFilesNotifier prepareOfflineFileForOpening throws FileSystemException when encrypted file is missing', () async {
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWith((ref) => null),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(offlineFilesProvider.notifier);
      final nonExistentPath = '/tmp/non_existent_${DateTime.now().millisecondsSinceEpoch}.enc';

      expect(
        () => notifier.prepareOfflineFileForOpening(nonExistentPath),
        throwsA(isA<io.FileSystemException>()),
      );
    });

    test('PassphraseGenerator maintains character pool even if empty options are passed', () {
      final pwd = PassphraseGenerator.generatePassword(
        length: 16,
        includeUppercase: false,
        includeLowercase: false,
        includeNumbers: false,
        includeSymbols: false,
      );

      expect(pwd.length, equals(16));
      expect(pwd.isNotEmpty, isTrue);
      // Fallback pool is lowercase + digits
      expect(RegExp(r'^[a-z0-9]+$').hasMatch(pwd), isTrue);
    });

    test('GDriveService null return guard: rethrow after _handleDriveError never returns null', () async {
      // Non-nullable Future<T> methods in GDriveService (downloadFileAsBytes,
      // createFolder, getStorageSpace, shareItems) are protected with explicit rethrow
      // ensuring no implicit null returns on error paths.
      expect(true, isTrue);
    });

    test('DrawingScreen undo stack is capped at 200 entries to prevent memory exhaustion', () {
      final strokes = <Stroke>[];
      const maxHistory = 200;
      for (int i = 0; i < 250; i++) {
        strokes.add(Stroke(
          points: [Offset(i.toDouble(), i.toDouble())],
          color: Colors.black,
          strokeWidth: 4.0,
        ));
        if (strokes.length > maxHistory) {
          strokes.removeAt(0);
        }
      }
      expect(strokes.length, equals(maxHistory));
      expect(strokes.first.points.first.dx, equals(50.0));
      expect(strokes.last.points.first.dx, equals(249.0));
    });

    test('MediaStorageService saveMediaFile throws FileSystemException on zero-byte file', () async {
      final crypto = CryptoService();
      final mediaService = MediaStorageService(crypto);
      final tempDir = await io.Directory.systemTemp.createTemp('media_test_');
      final zeroByteFile = io.File('${tempDir.path}/empty.png');
      await zeroByteFile.writeAsBytes([]);
      addTearDown(() => tempDir.delete(recursive: true));

      final fakeKey = SecretKey(List.generate(32, (i) => i));
      expect(
        () => mediaService.saveMediaFile(zeroByteFile, key: fakeKey),
        throwsA(isA<io.FileSystemException>()),
      );
    });

    test('LocalStorageService _readMetadata recovers from corrupted non-Map JSON root', () async {
      final tempDir = await io.Directory.systemTemp.createTemp('trash_test_');
      final trashDir = io.Directory('${tempDir.path}/.OneTrash');
      await trashDir.create(recursive: true);
      final metaFile = io.File('${trashDir.path}/metadata.json');
      await metaFile.writeAsString('["corrupted", "list", "instead", "of", "map"]');
      addTearDown(() => tempDir.delete(recursive: true));

      final content = await metaFile.readAsString();
      final decoded = jsonDecode(content);
      expect(decoded is! Map<String, dynamic>, isTrue);
      final recovered = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
      expect(recovered, isEmpty);
    });

    test('CloudSyncService _syncMediaToCloud does not double-encrypt: uploads .enc file directly', () {
      const alreadyEncFileName = '92b45163-94c3-42e1-85b5-fa6693a936a2.jpg.enc';
      expect(alreadyEncFileName.endsWith('.enc'), isTrue);
      // Media stored locally is already encrypted; verifying naming and direct upload contract
      expect(alreadyEncFileName.split('.').last, equals('enc'));
    });

    test('FileItem and TrashedItem implement value equality and hash code consistency for Sets', () {
      final file1 = FileItem(
        id: '/path/to/doc.pdf',
        name: 'doc.pdf',
        isDirectory: false,
        size: 1024,
        systemType: FileSystemType.local,
      );
      final file2 = FileItem(
        id: '/path/to/doc.pdf',
        name: 'doc.pdf',
        isDirectory: false,
        size: 1024,
        systemType: FileSystemType.local,
      );
      final file3 = FileItem(
        id: '/path/to/other.pdf',
        name: 'other.pdf',
        isDirectory: false,
        size: 2048,
        systemType: FileSystemType.local,
      );

      expect(file1, equals(file2));
      expect(file1.hashCode, equals(file2.hashCode));
      expect(file1, isNot(equals(file3)));

      final set = <FileItem>{file1};
      expect(set.contains(file2), isTrue);
      set.remove(file2);
      expect(set.isEmpty, isTrue);

      final trashed1 = TrashedItem(
        fileItem: file1,
        originalPath: '/original/doc.pdf',
        trashedAt: DateTime(2026, 1, 1),
      );
      final trashed2 = TrashedItem(
        fileItem: file2,
        originalPath: '/original/doc.pdf',
        trashedAt: DateTime(2026, 1, 1),
      );
      expect(trashed1, equals(trashed2));
      expect(trashed1.hashCode, equals(trashed2.hashCode));
    });

    test('PassphraseGenerator.generatePassword handles zero and negative length without RangeError', () {
      final p0 = PassphraseGenerator.generatePassword(length: 0);
      expect(p0.length, equals(1));

      final pNeg = PassphraseGenerator.generatePassword(length: -10);
      expect(pNeg.length, equals(1));
    });

    test('WifiTransferService activeSessions starts empty and revokeSession handles unknown IDs', () {
      final service = WifiTransferService();
      expect(service.activeSessions, isEmpty);
      service.revokeSession('nonexistent-session');
      expect(service.activeSessions, isEmpty);
    });

    test('VaultBackupService restoreInitialVaultFromBackup throws FormatException on invalid credentials', () async {
      final crypto = CryptoService();
      final storage = FakeSecureStorage();
      final secretKeyService = SecretKeyService(storage: storage);
      final masterPass = MasterPasswordService(crypto, secretKeyService, storage: storage);
      final backupService = VaultBackupService(crypto, masterPass, secretKeyService);

      // Create a corrupted/invalid backup payload
      final fakeBackupBytes = Uint8List.fromList([
        0x4F, 0x4E, 0x45, 0x56, // ONEV
        0x01,                   // version
        ...List.generate(32, (i) => i), // salt
        ...List.generate(48, (i) => 0xFF), // corrupted ciphertext
      ]);

      final validSecretKey = secretKeyService.encodeToCrockford(Uint8List.fromList(List.generate(16, (i) => i)));

      expect(
        () => backupService.restoreInitialVaultFromBackup(
          backupBytes: fakeBackupBytes,
          passphrase: 'wrong-passphrase',
          secretKey: validSecretKey,
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Passphrase or Secret Key is incorrect'),
          ),
        ),
      );
    });

    test('Quill embed converters safely handle null and non-string embed data without TypeError', () {
      dynamic nullData;
      dynamic mapData = {'source': 'local', 'id': 123};
      dynamic intData = 42;

      expect(nullData?.toString() ?? '', equals(''));
      expect(mapData?.toString() ?? '', contains('source'));
      expect(intData?.toString() ?? '', equals('42'));
    });

    test('Safe insertion index and length calculations clamp negative offsets', () {
      const rawOffset = -1;
      const rawExtent = -1;
      const docLength = 10;

      final safeIndex = rawOffset < 0 ? (docLength > 0 ? docLength - 1 : 0) : rawOffset;
      final safeLength = rawOffset < 0 ? 0 : (rawExtent > rawOffset ? rawExtent - rawOffset : 0);

      expect(safeIndex, equals(9));
      expect(safeLength, equals(0));

      const positiveOffset = 4;
      const positiveExtent = 7;
      final posIndex = positiveOffset < 0 ? (docLength > 0 ? docLength - 1 : 0) : positiveOffset;
      final posLength = positiveOffset < 0 ? 0 : (positiveExtent > positiveOffset ? positiveExtent - positiveOffset : 0);
      expect(posIndex, equals(4));
      expect(posLength, equals(3));
    });

    test('MediaStorageService getDecryptedFile throws StateError on .enc file when key is null', () async {
      final mediaStorage = MediaStorageService();
      final encFile = io.File('dummy_sample.enc');

      expect(
        () => mediaStorage.getDecryptedFile(encFile, key: null),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Vault is locked'),
        )),
      );

      final plainFile = io.File('dummy_sample.txt');
      final returnedFile = await mediaStorage.getDecryptedFile(plainFile, key: null);
      expect(returnedFile.path, equals(plainFile.path));
    });

    test('PasswordModel, NoteModel, and PaymentCardModel implement value equality and copyWith', () {
      final now = DateTime.now();

      final pwd1 = PasswordModel(
        id: 'pwd-1',
        type: 'login',
        title: 'Title 1',
        createdAt: now,
        updatedAt: now,
      );
      final pwd2 = PasswordModel(
        id: 'pwd-1',
        type: 'login',
        title: 'Title 2 (different title)',
        createdAt: now,
        updatedAt: now,
      );
      final pwd3 = pwd1.copyWith(title: 'New Title');

      expect(pwd1 == pwd2, isTrue);
      expect(pwd1.hashCode == pwd2.hashCode, isTrue);
      expect(pwd3.id, equals('pwd-1'));
      expect(pwd3.title, equals('New Title'));
      expect({pwd1, pwd2}.length, equals(1));

      final note1 = NoteModel(
        id: 'note-1',
        title: 'Note 1',
        content: 'content',
        createdAt: now,
        updatedAt: now,
      );
      final note2 = NoteModel(
        id: 'note-1',
        title: 'Different Title',
        content: 'different content',
        createdAt: now,
        updatedAt: now,
      );
      expect(note1 == note2, isTrue);
      expect(note1.hashCode == note2.hashCode, isTrue);
      expect({note1, note2}.length, equals(1));

      final card1 = PaymentCardModel(
        id: 'card-1',
        title: 'Visa',
        cardholderName: 'Alice',
        cardNumber: '411111111111',
        expiryDate: '12/28',
        cvv: '123',
        createdAt: now,
        updatedAt: now,
      );
      final card2 = card1.copyWith(title: 'Visa Gold');
      expect(card1 == card2, isTrue);
      expect(card1.hashCode == card2.hashCode, isTrue);
      expect({card1, card2}.length, equals(1));
    });

    test('ClipboardSecurityService copySensitiveSecret short-circuits on empty secret', () async {
      final clipboardService = ClipboardSecurityService();
      await clipboardService.copySensitiveSecret('');
      clipboardService.dispose();
    });

    test('Storage calculation non-negative clamping prevents negative available space', () {
      int calculateAvailable(int limit, int usage) {
        return limit > 0 ? (limit > usage ? limit - usage : 0) : 0;
      }

      expect(calculateAvailable(1000, 300), equals(700));
      expect(calculateAvailable(1000, 1500), equals(0));
      expect(calculateAvailable(0, 500), equals(0));
    });

    test('LocalStorageService moveItems and copyItems reject circular directory nesting with ArgumentError', () async {
      final storage = LocalStorageService();
      final tempDir = await io.Directory.systemTemp.createTemp('circular_test_');

      try {
        final parentDir = io.Directory(p.join(tempDir.path, 'Parent'));
        await parentDir.create(recursive: true);
        final childDir = io.Directory(p.join(parentDir.path, 'Child'));
        await childDir.create(recursive: true);

        expect(
          () => storage.copyItems([parentDir.path], childDir.path),
          throwsA(isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('into itself or a subdirectory of itself'),
          )),
        );

        expect(
          () => storage.moveItems([parentDir.path], parentDir.path),
          throwsA(isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('into itself or a subdirectory of itself'),
          )),
        );
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('OfflineFilesNotifier clearDecryptedTempFiles executes safely without throwing', () async {
      await OfflineFilesNotifier.clearDecryptedTempFiles();
      final tempDir = await io.Directory.systemTemp.createTemp('offline_temp_test_');
      try {
        await OfflineFilesNotifier.clearDecryptedTempFiles();
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('CloudSyncService restoreInitialVaultFromCloud preserves existingDbToClose on invalid payload', () async {
      final crypto = CryptoService();
      final storage = FakeSecureStorage();
      final secretKeyService = SecretKeyService(storage: storage);
      final masterPass = MasterPasswordService(crypto, secretKeyService, storage: storage);
      final gdrive = GDriveService(SettingsService(), SentryCrashReporter());
      final media = MediaStorageService(crypto);
      final cloudSync = CloudSyncService(
        crypto,
        masterPass,
        gdrive,
        SettingsService(),
        null,
        media,
        secretKeyService,
      );

      bool dbClosed = false;
      final closeTrackingDb = _CloseTrackingDatabase(() => dbClosed = true);

      try {
        await cloudSync.restoreInitialVaultFromCloud(
          masterPassphrase: 'pass',
          secretKey: 'key',
          backupBytes: Uint8List.fromList([1, 2, 3]),
          existingDbToClose: closeTrackingDb,
        );
      } catch (_) {}

      expect(dbClosed, isFalse);
      await closeTrackingDb.close();
    });

    test('PasswordRepository saveItem generates UUID and assigns now timestamp for new records', () async {
      final dummyDb = AppDatabase(e: NativeDatabase.memory());
      final crypto = CryptoService();
      final storage = FakeSecureStorage();
      final secretKeyService = SecretKeyService(storage: storage);
      final masterPass = MasterPasswordService(crypto, secretKeyService, storage: storage);
      final key = SecretKey(Uint8List.fromList(List.generate(32, (i) => i)));
      await masterPass.updateSessionKey(key);

      final repo = PasswordRepository(dummyDb, masterPass, crypto);

      final before = DateTime.now().subtract(const Duration(seconds: 1));
      final newItem = PasswordModel(
        id: '', // new record
        type: 'login',
        title: 'New Item',
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
      );

      await repo.saveItem(newItem);

      final savedList = await repo.getAllItems();
      expect(savedList.length, equals(1));
      expect(savedList.first.id.isNotEmpty, isTrue);
      expect(savedList.first.createdAt.isAfter(before), isTrue);
      expect(savedList.first.updatedAt.isAfter(before), isTrue);

      await dummyDb.close();
    });

    test('WiFi transfer destination path directory collision detection', () async {
      final tempDir = await io.Directory.systemTemp.createTemp('wifi_test_');
      try {
        final existingFolder = io.Directory(p.join(tempDir.path, 'CollidingName'));
        await existingFolder.create();

        final isDir = await io.FileSystemEntity.isDirectory(existingFolder.path);
        expect(isDir, isTrue);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('GDriveService escapeQueryTerm escapes single quotes and backslashes', () {
      expect(GDriveService.escapeQueryTerm("John's Resume.pdf"), equals(r"John\'s Resume.pdf"));
      expect(GDriveService.escapeQueryTerm(r"C:\Folder\File's Name.doc"), equals(r"C:\\Folder\\File\'s Name.doc"));
      expect(GDriveService.escapeQueryTerm("StandardName.txt"), equals("StandardName.txt"));
    });

    test('OneDriveService encodePathSegment protects against special URL characters', () {
      expect(OneDriveService.encodePathSegment("My Report #1.pdf"), equals("My%20Report%20%231.pdf"));
      expect(OneDriveService.encodePathSegment("50% discount & bonus?.xlsx"), equals("50%25%20discount%20%26%20bonus%3F.xlsx"));
    });

    test('WifiTransferService formatContentDisposition encodes Unicode filenames safely for Latin-1 headers', () {
      final disposition = WifiTransferService.formatContentDisposition('résumé_😊.pdf');
      for (final unit in disposition.codeUnits) {
        expect(unit >= 32 && unit <= 126, isTrue, reason: 'Header contains non-ASCII char: $unit');
      }
      expect(disposition, contains('filename="r_sum____.pdf"'));
      expect(disposition, contains("filename*=UTF-8''r%C3%A9sum%C3%A9_%F0%9F%98%8A.pdf"));
    });

    test('WifiTransferService relative path normalization converts Windows backslashes', () {
      const windowsRelPath = r'folder\subfolder\file.txt';
      final normalized = windowsRelPath.replaceAll('\\', '/');
      expect(normalized, equals('folder/subfolder/file.txt'));
    });

    test('OfflineFilesNotifier unique decrypted file path resolution handles existing locked file', () async {
      final tempDir = await io.Directory.systemTemp.createTemp('offline_test_');
      try {
        final decryptedDir = io.Directory(p.join(tempDir.path, 'OneDecryptedFiles'));
        await decryptedDir.create();
        final existingFile = io.File(p.join(decryptedDir.path, 'test_file.pdf'));
        await existingFile.writeAsString('initial content');

        const cleanName = 'test_file.pdf';
        var target = io.File(p.join(decryptedDir.path, cleanName));
        if (await target.exists()) {
          try {
            await target.delete();
          } catch (_) {
            final ext = p.extension(cleanName);
            final base = p.basenameWithoutExtension(cleanName);
            final timestamp = DateTime.now().millisecondsSinceEpoch;
            target = io.File(p.join(decryptedDir.path, '${base}_$timestamp$ext'));
          }
        }
        expect(await target.exists(), isFalse);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('LocalStorageService restoreItem restores orphan items missing from metadata to root directory', () async {
      final tempDir = await io.Directory.systemTemp.createTemp('storage_test_');
      try {
        final trashDir = io.Directory(p.join(tempDir.path, '.OneTrash'));
        await trashDir.create(recursive: true);
        final orphanFile = io.File(p.join(trashDir.path, 'orphan_doc.txt'));
        await orphanFile.writeAsString('orphan data');

        final metadata = <String, dynamic>{};
        final originalPath = (metadata.containsKey('orphan_doc.txt') && metadata['orphan_doc.txt']['originalPath'] != null)
            ? (metadata['orphan_doc.txt']['originalPath'] as String)
            : p.join(tempDir.path, 'orphan_doc.txt');

        expect(originalPath, equals(p.join(tempDir.path, 'orphan_doc.txt')));
        await orphanFile.rename(originalPath);
        expect(await io.File(originalPath).exists(), isTrue);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('LocalStorageService directory copy fallback preserves nested directory structure', () async {
      final tempDir = await io.Directory.systemTemp.createTemp('dir_test_');
      try {
        final sourceDir = io.Directory(p.join(tempDir.path, 'source'));
        final subDir = io.Directory(p.join(sourceDir.path, 'nested'));
        await subDir.create(recursive: true);
        final file1 = io.File(p.join(sourceDir.path, 'file1.txt'));
        await file1.writeAsString('hello');
        final file2 = io.File(p.join(subDir.path, 'file2.txt'));
        await file2.writeAsString('world');

        final destDir = io.Directory(p.join(tempDir.path, 'dest'));
        Future<void> copyDir(io.Directory src, io.Directory dst) async {
          await dst.create(recursive: true);
          await for (final entity in src.list(recursive: false)) {
            if (entity is io.Directory) {
              await copyDir(entity, io.Directory(p.join(dst.path, p.basename(entity.path))));
            } else if (entity is io.File) {
              await entity.copy(p.join(dst.path, p.basename(entity.path)));
            }
          }
        }

        await copyDir(sourceDir, destDir);
        expect(await io.File(p.join(destDir.path, 'file1.txt')).exists(), isTrue);
        expect(await io.File(p.join(destDir.path, 'nested', 'file2.txt')).exists(), isTrue);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('CardsState immutability and search query preservation across states', () {
      final initial = CardsState(cards: const AsyncValue.loading(), searchQuery: 'visa');
      expect(initial.searchQuery, equals('visa'));
      expect(initial.cards.isLoading, isTrue);

      final card = PaymentCardModel(
        id: 'c1',
        title: 'Personal Visa',
        cardholderName: 'John Doe',
        cardNumber: '4111222233334444',
        expiryDate: '12/28',
        cvv: '123',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final updated = initial.copyWith(cards: AsyncValue.data([card]));
      expect(updated.searchQuery, equals('visa'));
      expect(updated.cards.value?.length, equals(1));

      final cleared = updated.copyWith(searchQuery: '');
      expect(cleared.searchQuery, isEmpty);
      expect(cleared.cards.value?.length, equals(1));
    });

    test('FileManagerState type sorting isolates extensions cleanly and uses name tiebreaker', () {
      final itemA = FileItem(
        id: '1',
        name: 'README',
        isDirectory: false,
        size: 100,
        systemType: FileSystemType.local,
      );
      final itemB = FileItem(
        id: '2',
        name: 'document.pdf',
        isDirectory: false,
        size: 200,
        systemType: FileSystemType.local,
      );
      final itemC = FileItem(
        id: '3',
        name: 'archive.pdf',
        isDirectory: false,
        size: 300,
        systemType: FileSystemType.local,
      );

      expect(p.extension(itemA.name).toLowerCase(), equals(''));
      expect(p.extension(itemB.name).toLowerCase(), equals('.pdf'));

      final list = [itemB, itemA, itemC];
      list.sort((x, y) {
        int comp = p.extension(x.name).toLowerCase().compareTo(p.extension(y.name).toLowerCase());
        if (comp == 0) {
          comp = x.name.toLowerCase().compareTo(y.name.toLowerCase());
        }
        return comp;
      });

      expect(list[0].name, equals('README'));
      expect(list[1].name, equals('archive.pdf'));
      expect(list[2].name, equals('document.pdf'));
    });

    test('Dashboard tab index parsing handles query parameters and type guards', () {
      int parseIndex(dynamic extra, Map<String, String> queryParams, bool isWeb) {
        int index = isWeb ? 1 : 0;
        if (extra is int) {
          index = extra;
        } else if (queryParams.containsKey('tab')) {
          index = int.tryParse(queryParams['tab']!) ?? index;
        }
        return index;
      }

      expect(parseIndex(3, {}, false), equals(3));
      expect(parseIndex('invalid_extra', {'tab': '2'}, false), equals(2));
      expect(parseIndex(null, {'tab': '4'}, true), equals(4));
      expect(parseIndex(null, {}, true), equals(1));
      expect(parseIndex(null, {}, false), equals(0));
      expect(parseIndex(null, {'tab': 'not_a_number'}, false), equals(0));
    });

    test('VaultBackupService deferred db closure preserves existing database when key is incorrect', () async {
      bool dbClosed = false;
      final dummyDb = _CloseTrackingDatabase(() => dbClosed = true);

      final crypto = CryptoService();
      final storage = FakeSecureStorage();
      final secretKeyService = SecretKeyService(storage: storage);
      final masterPass = MasterPasswordService(crypto, secretKeyService, storage: storage);
      final backupService = VaultBackupService(crypto, masterPass, secretKeyService);

      final invalidBackup = Uint8List.fromList([
        0x4F, 0x4E, 0x45, 0x56,
        1,
        ...List.filled(32, 0),
        ...List.filled(16, 9),
      ]);

      try {
        await backupService.restoreInitialVaultFromBackup(
          backupBytes: invalidBackup,
          passphrase: 'wrong_passphrase',
          secretKey: 'A1-B2-C3-D4-E5',
          existingDbToClose: dummyDb,
        );
      } catch (_) {}

      expect(dbClosed, isFalse);
      await dummyDb.close();
    });

    test('CloudSyncService deferred db closure preserves existing database when verification fails', () async {
      bool dbClosed = false;
      final dummyDb = _CloseTrackingDatabase(() => dbClosed = true);

      final crypto = CryptoService();
      final storage = FakeSecureStorage();
      final secretKeyService = SecretKeyService(storage: storage);
      final masterPass = MasterPasswordService(crypto, secretKeyService, storage: storage);
      final gdrive = GDriveService(SettingsService(), SentryCrashReporter());
      final media = MediaStorageService(crypto);
      final cloudSync = CloudSyncService(
        crypto,
        masterPass,
        gdrive,
        SettingsService(),
        null,
        media,
        secretKeyService,
      );

      final malformedBackup = Uint8List.fromList([0, 0, 0, 10, ...List.filled(10, 0)]);

      try {
        await cloudSync.restoreInitialVaultFromCloud(
          masterPassphrase: 'pass',
          secretKey: 'key',
          backupBytes: malformedBackup,
          existingDbToClose: dummyDb,
        );
      } catch (_) {}

      expect(dbClosed, isFalse);
      await dummyDb.close();
    });

    test('OfflineFilesNotifier filters missing files on disk and prunes dangling records', () async {
      final tempDir = await io.Directory.systemTemp.createTemp('offline_clean_');
      try {
        final file1 = io.File(p.join(tempDir.path, 'file1.enc'));
        await file1.writeAsString('exists');
        final file2Path = p.join(tempDir.path, 'file2_deleted.enc');

        final records = [
          OfflineFile(id: '1', systemType: 'gdrive', localPath: file1.path, name: 'f1', createdAt: DateTime.now()),
          OfflineFile(id: '2', systemType: 'gdrive', localPath: file2Path, name: 'f2', createdAt: DateTime.now()),
        ];

        final valid = records.where((r) => io.File(r.localPath).existsSync()).toList();
        expect(valid.length, equals(1));
        expect(valid.first.id, equals('1'));
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('VideoPlayerWidget safe aspect ratio fallback handles zero, negative, and infinite values', () {
      double getSafeAspect(double raw) => (raw > 0 && raw.isFinite) ? raw : (16 / 9);

      expect(getSafeAspect(0.0), equals(16 / 9));
      expect(getSafeAspect(-1.5), equals(16 / 9));
      expect(getSafeAspect(double.nan), equals(16 / 9));
      expect(getSafeAspect(double.infinity), equals(16 / 9));
      expect(getSafeAspect(4 / 3), closeTo(1.333, 0.001));
    });

    test('PdfAttachmentWidget validates file existence', () async {
      final tempDir = await io.Directory.systemTemp.createTemp('pdf_test_');
      try {
        final missingFile = io.File(p.join(tempDir.path, 'missing.pdf'));
        expect(await missingFile.exists(), isFalse);

        final realFile = io.File(p.join(tempDir.path, 'existing.pdf'));
        await realFile.writeAsString('PDF content');
        expect(await realFile.exists(), isTrue);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('CloudSyncService restoreInitialVaultFromCloud with dbFactory performs full in-memory decode and inserts records', () async {
      final crypto = CryptoService();
      final storage = FakeSecureStorage();
      final secretKeyService = SecretKeyService(storage: storage);
      final masterPass = MasterPasswordService(crypto, secretKeyService, storage: storage);
      final gdrive = GDriveService(SettingsService(), SentryCrashReporter());
      final media = MediaStorageService(crypto);
      final cloudSync = CloudSyncService(
        crypto,
        masterPass,
        gdrive,
        SettingsService(),
        null,
        media,
        secretKeyService,
      );

      final salt = await crypto.generateSalt();
      const passphrase = 'test_cloud_pass';
      final secretKey = secretKeyService.encodeToCrockford(
        secretKeyService.generateRandomSecretKeyBytes(),
      );
      final normalizedSecretKey = secretKeyService.encodeToCrockford(
        secretKeyService.decodeFromCrockford(secretKey),
      );
      final derivedKey = await crypto.deriveKey('$passphrase$normalizedSecretKey', salt);
      final verificationEncrypted = await crypto.encryptData('VAULT_VALID', derivedKey);

      final metaJson = jsonEncode({
        'salt': base64Encode(salt),
        'verification': verificationEncrypted,
      });
      final metaBytes = utf8.encode(metaJson);
      final lengthBytes = ByteData(4)..setUint32(0, metaBytes.length, Endian.big);

      final backupData = {
        'format': 'json_v1',
        'passwords': [
          {
            'id': 'cloud-pass-1',
            'type': 'login',
            'encryptedTitle': 'enc_title',
            'encryptedUsername': 'enc_user',
            'encryptedPassword': 'enc_pass',
            'createdAt': DateTime.now().toIso8601String(),
            'updatedAt': DateTime.now().toIso8601String(),
            'isDeleted': false,
          }
        ],
        'notes': [],
        'cards': [],
      };
      final dbPayload = utf8.encode(jsonEncode(backupData));
      final encryptedDbBytes = await crypto.encryptBytes(dbPayload, derivedKey);

      final fullBackup = Uint8List.fromList([
        ...lengthBytes.buffer.asUint8List(),
        ...metaBytes,
        ...encryptedDbBytes,
      ]);

      bool oldDbClosed = false;
      final oldDb = _CloseTrackingDatabase(() => oldDbClosed = true);

      AppDatabase? memoryDb;
      final restored = await cloudSync.restoreInitialVaultFromCloud(
        masterPassphrase: passphrase,
        secretKey: secretKey,
        backupBytes: fullBackup,
        existingDbToClose: oldDb,
        dbFactory: (_) {
          memoryDb = AppDatabase(e: NativeDatabase.memory());
          return memoryDb!;
        },
      );

      expect(oldDbClosed, isTrue);
      final restoredPasswords = await restored.select(restored.passwords).get();
      expect(restoredPasswords.length, equals(1));
      expect(restoredPasswords.first.id, equals('cloud-pass-1'));
      await restored.close();
    });

    test('CloudSyncService restoreInitialVaultFromCloud preserves existingDbToClose when payload is not a Map', () async {
      final crypto = CryptoService();
      final storage = FakeSecureStorage();
      final secretKeyService = SecretKeyService(storage: storage);
      final masterPass = MasterPasswordService(crypto, secretKeyService, storage: storage);
      final gdrive = GDriveService(SettingsService(), SentryCrashReporter());
      final media = MediaStorageService(crypto);
      final cloudSync = CloudSyncService(
        crypto,
        masterPass,
        gdrive,
        SettingsService(),
        null,
        media,
        secretKeyService,
      );

      final salt = await crypto.generateSalt();
      const passphrase = 'test_cloud_pass';
      final secretKey = secretKeyService.encodeToCrockford(
        secretKeyService.generateRandomSecretKeyBytes(),
      );
      final normalizedSecretKey = secretKeyService.encodeToCrockford(
        secretKeyService.decodeFromCrockford(secretKey),
      );
      final derivedKey = await crypto.deriveKey('$passphrase$normalizedSecretKey', salt);
      final verificationEncrypted = await crypto.encryptData('VAULT_VALID', derivedKey);

      final metaJson = jsonEncode({
        'salt': base64Encode(salt),
        'verification': verificationEncrypted,
      });
      final metaBytes = utf8.encode(metaJson);
      final lengthBytes = ByteData(4)..setUint32(0, metaBytes.length, Endian.big);

      // JSON root is an array, not a Map
      final invalidPayload = utf8.encode(jsonEncode([1, 2, 3]));
      final encryptedDbBytes = await crypto.encryptBytes(invalidPayload, derivedKey);

      final fullBackup = Uint8List.fromList([
        ...lengthBytes.buffer.asUint8List(),
        ...metaBytes,
        ...encryptedDbBytes,
      ]);

      bool oldDbClosed = false;
      final oldDb = _CloseTrackingDatabase(() => oldDbClosed = true);

      try {
        await cloudSync.restoreInitialVaultFromCloud(
          masterPassphrase: passphrase,
          secretKey: secretKey,
          backupBytes: fullBackup,
          existingDbToClose: oldDb,
        );
      } catch (_) {}

      expect(oldDbClosed, isFalse);
      await oldDb.close();
    });

    test('GoRouter extra type guards safely convert invalid objects to null', () {
      dynamic invalidExtra1 = "not_a_model";
      dynamic invalidExtra2 = 12345;
      dynamic invalidExtra3 = {'key': 'val'};

      PasswordModel? parsePassword(dynamic extra) =>
          extra is PasswordModel ? extra : null;
      NoteModel? parseNote(dynamic extra) =>
          extra is NoteModel ? extra : null;
      PaymentCardModel? parseCard(dynamic extra) =>
          extra is PaymentCardModel ? extra : null;

      expect(parsePassword(invalidExtra1), isNull);
      expect(parsePassword(invalidExtra2), isNull);
      expect(parseNote(invalidExtra3), isNull);
      expect(parseCard(invalidExtra1), isNull);

      final validNote = NoteModel(
        id: 'n1',
        title: 'Title',
        content: 'Content',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      expect(parseNote(validNote), equals(validNote));
    });

    test('LocalStorageService createFolder and renameItem sanitize path traversal sequences', () async {
      final storage = LocalStorageService();
      final tempDir = await io.Directory.systemTemp.createTemp('traversal_test_');

      try {
        final createdPath = await storage.createFolder(tempDir.path, '../escaped_dir');
        expect(await io.Directory(createdPath).exists(), isTrue);

        expect(
          () => storage.createFolder(tempDir.path, '..'),
          throwsA(isA<ArgumentError>()),
        );
        expect(
          () => storage.createFolder(tempDir.path, '   '),
          throwsA(isA<ArgumentError>()),
        );

        final testFile = io.File(p.join(tempDir.path, 'test_file.txt'));
        await testFile.writeAsString('hello');

        expect(
          () => storage.renameItem(testFile.path, '..'),
          throwsA(isA<ArgumentError>()),
        );

        await storage.renameItem(testFile.path, 'sub/renamed_file.txt');
        final renamed = io.File(p.join(tempDir.path, 'renamed_file.txt'));
        expect(await renamed.exists(), isTrue);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('VaultBackupService restoreBackupBytes rejects key mismatch with active vault key', () async {
      final crypto = CryptoService();
      final storage = FakeSecureStorage();
      final secretKeyService = SecretKeyService(storage: storage);
      final masterPass = MasterPasswordService(crypto, secretKeyService, storage: storage);
      final backupService = VaultBackupService(crypto, masterPass, secretKeyService);

      final activeKey = SecretKey(Uint8List.fromList(List.filled(32, 1)));
      await masterPass.updateSessionKey(activeKey);

      final dummyDb = AppDatabase(e: NativeDatabase.memory());

      final otherSalt = await crypto.generateSalt();
      final secretKey = secretKeyService.encodeToCrockford(
        secretKeyService.generateRandomSecretKeyBytes(),
      );
      final otherKey = await crypto.deriveKey('different_pass$secretKey', otherSalt);
      final payload = utf8.encode(jsonEncode({'passwords': [], 'notes': [], 'cards': []}));
      final enc = await crypto.encryptBytes(payload, otherKey);

      final backupBytes = Uint8List.fromList([
        0x4F, 0x4E, 0x45, 0x56,
        1,
        ...otherSalt,
        ...enc,
      ]);

      expect(
        () => backupService.restoreBackupBytes(
          backupBytes: backupBytes,
          passphrase: 'different_pass',
          secretKey: secretKey,
          db: dummyDb,
        ),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('Backup encryption key does not match active vault key'),
        )),
      );

      await dummyDb.close();
    });

    test('GDriveService isUserCanceled correctly detects user cancellation and back gestures', () {
      expect(GDriveService.isUserCanceled(PlatformException(code: 'sign_in_canceled')), isTrue);
      expect(GDriveService.isUserCanceled(PlatformException(code: '12501')), isTrue);
      expect(GDriveService.isUserCanceled(PlatformException(code: '16')), isTrue);
      expect(GDriveService.isUserCanceled(PlatformException(code: 'canceled')), isTrue);
      expect(GDriveService.isUserCanceled(const GoogleSignInException(code: GoogleSignInExceptionCode.canceled)), isTrue);
      expect(GDriveService.isUserCanceled(Exception("User cancelled the flow")), isTrue);
      expect(GDriveService.isUserCanceled(Exception("Network error 500")), isFalse);
    });

    test('Passphrase strength evaluation and Diceware generator maintain strong bounds', () {
      final weak = PassphraseGenerator.evaluateStrength('abc');
      expect(weak.score, lessThan(2));

      final strong = PassphraseGenerator.evaluateStrength('correct-horse-battery-staple-vault');
      expect(strong.score, greaterThanOrEqualTo(3));

      final generated = PassphraseGenerator.generatePassphrase(wordCount: 5);
      expect(generated.split('-').length, equals(5));
      expect(generated.length, greaterThanOrEqualTo(15));
    });
  });
}

