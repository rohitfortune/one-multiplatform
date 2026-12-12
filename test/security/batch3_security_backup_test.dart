import 'dart:convert';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/sync/vault_backup_service.dart';

class _FakeSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _storage = {};
  _FakeSecureStorage() : super();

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

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('MasterPasswordService full branches', () {
    test('biometric password helpers, updateSessionKey, and factoryReset', () async {
      final storage = _FakeSecureStorage();
      final crypto = CryptoService();
      final secretKey = SecretKeyService(storage: storage);
      final mp = MasterPasswordService(crypto, secretKey, storage: storage);

      await mp.storePasswordForBiometrics('my-secret-pass');
      expect(await mp.retrievePasswordForBiometrics(), 'my-secret-pass');
      await mp.clearPasswordForBiometrics();
      expect(await mp.retrievePasswordForBiometrics(), isNull);

      final key = SecretKey(List.filled(32, 4));
      await mp.updateSessionKey(key, null, 'my-secret-pass');
      expect(mp.activeKey, key);
      expect(mp.activeHexKey?.length, 64);

      await mp.factoryReset();
      expect(mp.activeKey, isNull);
      expect(mp.activeHexKey, isNull);
    });

    test('reencryptDatabase and purgeUnreadableRecords handle all tables', () async {
      final storage = _FakeSecureStorage();
      final crypto = CryptoService();
      final secretKey = SecretKeyService(storage: storage);
      final mp = MasterPasswordService(crypto, secretKey, storage: storage);
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(db.close);

      await expectLater(() => mp.purgeUnreadableRecords(db), throwsStateError);

      final fromKey = SecretKey(List.filled(32, 1));
      final toKey = SecretKey(List.filled(32, 2));
      final wrongKey = SecretKey(List.filled(32, 9));
      await mp.updateSessionKey(toKey);

      final now = DateTime(2026);
      // Insert valid records encrypted with fromKey (with url, notes, pin)
      await db.into(db.passwords).insert(PasswordsCompanion.insert(
        id: 'p_ok',
        type: 'login',
        encryptedTitle: await crypto.encryptData('T', fromKey),
        encryptedUrl: Value(await crypto.encryptData('https://a.com', fromKey)),
        encryptedNotes: Value(await crypto.encryptData('notes', fromKey)),
        createdAt: now,
        updatedAt: now,
      ));
      await db.into(db.secureNotes).insert(SecureNotesCompanion.insert(
        id: 'n_ok',
        encryptedTitle: await crypto.encryptData('N', fromKey),
        encryptedContent: await crypto.encryptData('C', fromKey),
        createdAt: now,
        updatedAt: now,
      ));
      await db.into(db.paymentCards).insert(PaymentCardsCompanion.insert(
        id: 'c_ok',
        encryptedTitle: await crypto.encryptData('Card', fromKey),
        encryptedCardholderName: await crypto.encryptData('Alice', fromKey),
        encryptedCardNumber: await crypto.encryptData('4111', fromKey),
        encryptedExpiryDate: await crypto.encryptData('12/30', fromKey),
        encryptedCvv: await crypto.encryptData('123', fromKey),
        encryptedPin: Value(await crypto.encryptData('9999', fromKey)),
        encryptedNotes: Value(await crypto.encryptData('cnote', fromKey)),
        createdAt: now,
        updatedAt: now,
      ));

      // Insert unreadable records encrypted with wrongKey
      await db.into(db.passwords).insert(PasswordsCompanion.insert(
        id: 'p_bad',
        type: 'login',
        encryptedTitle: await crypto.encryptData('Bad', wrongKey),
        createdAt: now,
        updatedAt: now,
      ));
      await db.into(db.secureNotes).insert(SecureNotesCompanion.insert(
        id: 'n_bad',
        encryptedTitle: await crypto.encryptData('BadN', wrongKey),
        encryptedContent: await crypto.encryptData('BadC', wrongKey),
        createdAt: now,
        updatedAt: now,
      ));
      await db.into(db.paymentCards).insert(PaymentCardsCompanion.insert(
        id: 'c_bad',
        encryptedTitle: await crypto.encryptData('BadC', wrongKey),
        encryptedCardholderName: await crypto.encryptData('X', wrongKey),
        encryptedCardNumber: await crypto.encryptData('1', wrongKey),
        encryptedExpiryDate: await crypto.encryptData('01/26', wrongKey),
        encryptedCvv: await crypto.encryptData('000', wrongKey),
        createdAt: now,
        updatedAt: now,
      ));

      // Re-encrypt without purging unreadable (skips bad records)
      final count1 = await mp.reencryptDatabaseRecords(
        db: db,
        fromKey: fromKey,
        toKey: toKey,
        purgeUnreadable: false,
      );
      expect(count1, 3);
      expect((await db.select(db.passwords).get()).length, 2);

      // Re-encrypt from toKey -> fromKey WITH purgeUnreadable: true (purges bad records)
      final count2 = await mp.reencryptDatabaseRecords(
        db: db,
        fromKey: toKey,
        toKey: fromKey,
        purgeUnreadable: true,
      );
      expect(count2, 3);
      expect((await db.select(db.passwords).get()).length, 1);
      expect((await db.select(db.secureNotes).get()).length, 1);
      expect((await db.select(db.paymentCards).get()).length, 1);

      // Now insert unreadable records again and call purgeUnreadableRecords
      await mp.updateSessionKey(fromKey);
      await db.into(db.passwords).insert(PasswordsCompanion.insert(
        id: 'p_bad2',
        type: 'login',
        encryptedTitle: await crypto.encryptData('Bad', wrongKey),
        createdAt: now,
        updatedAt: now,
      ));
      await db.into(db.secureNotes).insert(SecureNotesCompanion.insert(
        id: 'n_bad2',
        encryptedTitle: await crypto.encryptData('BadN', wrongKey),
        encryptedContent: await crypto.encryptData('BadC', wrongKey),
        createdAt: now,
        updatedAt: now,
      ));
      await db.into(db.paymentCards).insert(PaymentCardsCompanion.insert(
        id: 'c_bad2',
        encryptedTitle: await crypto.encryptData('BadC', wrongKey),
        encryptedCardholderName: await crypto.encryptData('X', wrongKey),
        encryptedCardNumber: await crypto.encryptData('1', wrongKey),
        encryptedExpiryDate: await crypto.encryptData('01/26', wrongKey),
        encryptedCvv: await crypto.encryptData('000', wrongKey),
        createdAt: now,
        updatedAt: now,
      ));

      final purged = await mp.purgeUnreadableRecords(db);
      expect(purged, 3);
    });
  });

  group('VaultBackupService full branches', () {
    test('exportBackupBytes, restoreInitialVaultFromBackup (with/without magic), and cards', () async {
      final storage = _FakeSecureStorage();
      final crypto = CryptoService();
      final secretKeySvc = SecretKeyService(storage: storage);
      final mp = MasterPasswordService(crypto, secretKeySvc, storage: storage);
      final backup = VaultBackupService(crypto, mp, secretKeySvc);

      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(db.close);

      // Locked throws
      await expectLater(() => backup.exportBackupBytes(db), throwsStateError);

      // Missing salt throws
      await mp.updateSessionKey(SecretKey(List.filled(32, 1)));
      await expectLater(() => backup.exportBackupBytes(db), throwsStateError);

      // Proper setup
      final sk = await secretKeySvc.generateAndSaveSecretKey();
      await mp.setupMasterPassword('pass-123');
      final activeKey = mp.activeKey!;
      final now = DateTime(2026);

      await db.into(db.passwords).insert(PasswordsCompanion.insert(
        id: 'p1',
        type: 'login',
        encryptedTitle: await crypto.encryptData('GitHub', activeKey),
        createdAt: now,
        updatedAt: now,
      ));
      await db.into(db.secureNotes).insert(SecureNotesCompanion.insert(
        id: 'n1',
        encryptedTitle: await crypto.encryptData('Note', activeKey),
        encryptedContent: await crypto.encryptData('Body', activeKey),
        createdAt: now,
        updatedAt: now,
      ));
      await db.into(db.paymentCards).insert(PaymentCardsCompanion.insert(
        id: 'c1',
        encryptedTitle: await crypto.encryptData('Visa', activeKey),
        encryptedCardholderName: await crypto.encryptData('Bob', activeKey),
        encryptedCardNumber: await crypto.encryptData('4111', activeKey),
        encryptedExpiryDate: await crypto.encryptData('12/30', activeKey),
        encryptedCvv: await crypto.encryptData('123', activeKey),
        createdAt: now,
        updatedAt: now,
      ));

      final bytes = await backup.exportBackupBytes(db);
      expect(utf8.decode(bytes.sublist(0, 4)), 'ONEV');

      // Restore via restoreBackupBytes (covers cards branch in restoreBackupBytes)
      final db2 = AppDatabase(e: NativeDatabase.memory());
      addTearDown(db2.close);
      await backup.restoreBackupBytes(
        backupBytes: bytes,
        passphrase: 'pass-123',
        secretKey: sk,
        db: db2,
      );
      expect((await db2.select(db2.paymentCards).get()).length, 1);

      // Restore via restoreInitialVaultFromBackup WITH magic header
      final db3 = await backup.restoreInitialVaultFromBackup(
        backupBytes: bytes,
        passphrase: 'pass-123',
        secretKey: sk,
        existingDbToClose: AppDatabase(e: NativeDatabase.memory()),
        dbFactory: (_) => AppDatabase(e: NativeDatabase.memory()),
      );
      expect((await db3.select(db3.passwords).get()).length, 1);
      expect((await db3.select(db3.secureNotes).get()).length, 1);
      expect((await db3.select(db3.paymentCards).get()).length, 1);
      await db3.close();

      // Restore WITHOUT magic header (raw ciphertext using stored salt)
      final rawCiphertext = Uint8List.fromList(bytes.sublist(37));
      final db4 = await backup.restoreInitialVaultFromBackup(
        backupBytes: rawCiphertext,
        passphrase: 'pass-123',
        secretKey: sk,
        dbFactory: (_) => AppDatabase(e: NativeDatabase.memory()),
      );
      expect((await db4.select(db4.passwords).get()).length, 1);
      await db4.close();

      // Restore WITHOUT magic header and NO local salt throws StateError
      await storage.deleteAll();
      await expectLater(
        () => backup.restoreInitialVaultFromBackup(
          backupBytes: rawCiphertext,
          passphrase: 'pass-123',
          secretKey: sk,
          dbFactory: (_) => AppDatabase(e: NativeDatabase.memory()),
        ),
        throwsStateError,
      );
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}
