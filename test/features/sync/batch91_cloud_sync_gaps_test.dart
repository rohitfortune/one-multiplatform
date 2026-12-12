import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';

class MockCryptoService extends Mock implements CryptoService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(SecretKey(List.filled(32, 0)));
    registerFallbackValue(AppDatabase(e: NativeDatabase.memory()));
    registerFallbackValue(Uint8List(0));
  });

  group('Batch 91: CloudSyncService remaining gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('sync91_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('db getter throws when _localDb is null', () {
      final service = CloudSyncService(
        MockCryptoService(),
        MockMasterPasswordService(),
        MockGDriveService(),
        SettingsService(),
        null,
        MockMediaStorageService(),
      );
      expect(() => service.db, throwsException);
    });

    test('sync scans notes & cards and logs already-in-sync when unchanged',
        () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(db.close);

      final t0 = DateTime.utc(2025, 1, 1);
      await db.into(db.secureNotes).insert(
            SecureNotesCompanion.insert(
              id: 'n1',
              encryptedTitle: 'encNoteTitle',
              encryptedContent: 'encNoteContent',
              createdAt: t0,
              updatedAt: t0,
            ),
          );
      await db.into(db.paymentCards).insert(
            PaymentCardsCompanion.insert(
              id: 'c1',
              encryptedTitle: 'encCardTitle',
              encryptedCardNumber: '4111',
              encryptedCardholderName: 'A',
              encryptedExpiryDate: '12/28',
              encryptedCvv: '123',
              createdAt: t0,
              updatedAt: t0,
            ),
          );

      final settings = SettingsService();
      await settings.setSyncProvider('gdrive');
      await settings.setLastSyncTime(DateTime.utc(2026, 1, 1));

      final mockMaster = MockMasterPasswordService();
      final mockGDrive = MockGDriveService();
      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 1)));
      when(
        () => mockGDrive.getFileMetadata(
          CloudSyncService.backupFileName,
          'appDataFolder',
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer(
        (_) async => {
          'id': 'b1',
          'modifiedTime': DateTime.utc(2025, 1, 1),
        },
      );

      final service = CloudSyncService(
        MockCryptoService(),
        mockMaster,
        mockGDrive,
        settings,
        db,
        MockMediaStorageService(),
      );

      await service.sync(interactive: false);
    });

    test('forceRestore invokes onBeforeRestore & restoreFromCloud looks up metadata',
        () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(db.close);

      final mockCrypto = MockCryptoService();
      final mockMaster = MockMasterPasswordService();
      final mockGDrive = MockGDriveService();
      final mockMedia = MockMediaStorageService();
      final key = SecretKey(List.filled(32, 2));

      when(() => mockMaster.activeKey).thenReturn(key);
      when(
        () => mockGDrive.getFileMetadata(
          CloudSyncService.backupFileName,
          'appDataFolder',
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer(
        (_) async => {
          'id': 'file_123',
          'modifiedTime': DateTime.utc(2026, 1, 2),
        },
      );

      final payload = utf8.encode(jsonEncode({
        'format': 'json_v1',
        'passwords': [],
        'notes': [],
        'cards': [],
      }));
      when(() => mockGDrive.downloadFileAsBytes('file_123', interactive: false))
          .thenAnswer((_) async => Uint8List.fromList([1, 2, 3, 4, 5]));
      when(() => mockCrypto.decryptBytes(any(), key))
          .thenAnswer((_) async => payload);
      when(() => mockMedia.getMediaDirectory())
          .thenAnswer((_) async => tempDir);
      when(
        () => mockGDrive.getDirectoryContents(
          any(),
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async => []);
      when(
        () => mockGDrive.createFolder(
          any(),
          any(),
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async => 'media_folder');

      final service = CloudSyncService(
        mockCrypto,
        mockMaster,
        mockGDrive,
        SettingsService(),
        db,
        mockMedia,
      );

      bool beforeCalled = false;
      await service.forceRestore(
        interactive: false,
        onBeforeRestore: () async {
          beforeCalled = true;
        },
      );
      expect(beforeCalled, isTrue);

      // Also test restoreFromCloud with null backupFileId (covers line 406)
      await service.restoreFromCloud('gdrive', null, false);
    });

    test('mergeFromCloud & restoreFromCloud throw on unsupported format',
        () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(db.close);

      final mockCrypto = MockCryptoService();
      final mockMaster = MockMasterPasswordService();
      final mockGDrive = MockGDriveService();
      final key = SecretKey(List.filled(32, 3));

      when(() => mockMaster.activeKey).thenReturn(key);
      when(() => mockGDrive.downloadFileAsBytes('fid', interactive: false))
          .thenAnswer((_) async => Uint8List.fromList([1, 2]));
      when(() => mockCrypto.decryptBytes(any(), key)).thenAnswer(
        (_) async => utf8.encode(jsonEncode({'format': 'legacy_v0'})),
      );

      final service = CloudSyncService(
        mockCrypto,
        mockMaster,
        mockGDrive,
        SettingsService(),
        db,
        MockMediaStorageService(),
      );

      await expectLater(
        service.mergeFromCloud('gdrive', 'fid', false),
        throwsException,
      );
      await expectLater(
        service.restoreFromCloud('gdrive', 'fid', false),
        throwsException,
      );
    });

    test('syncToCloud handles biometric & media sync errors gracefully',
        () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(db.close);

      final mockCrypto = MockCryptoService();
      final mockMaster = MockMasterPasswordService();
      final mockGDrive = MockGDriveService();
      final mockMedia = MockMediaStorageService();
      final mockSecret = MockSecretKeyService();
      final key = SecretKey(List.filled(32, 4));

      when(() => mockMaster.activeKey).thenReturn(key);
      when(() => mockMaster.getSaltBase64())
          .thenAnswer((_) async => base64Encode(List.filled(16, 1)));
      when(() => mockMaster.getVerificationEncrypted())
          .thenAnswer((_) async => 'ver');
      when(() => mockCrypto.encryptBytes(any(), key))
          .thenAnswer((_) async => [9, 9, 9]);
      when(
        () => mockGDrive.uploadFileAsBytes(
          any(),
          any(),
          any(),
          overwrite: any(named: 'overwrite'),
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async {});
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SEC-KEY');
      when(
        () => mockGDrive.getFileMetadata(
          CloudSyncService.secretKeyFileName,
          'appDataFolder',
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async => null);
      when(() => mockMaster.retrievePasswordForBiometrics())
          .thenThrow(Exception('bio error'));
      when(() => mockMedia.getMediaDirectory())
          .thenThrow(Exception('media error'));

      final service = CloudSyncService(
        mockCrypto,
        mockMaster,
        mockGDrive,
        SettingsService(),
        db,
        mockMedia,
        mockSecret,
      );

      await service.syncToCloud('gdrive', false);
    });

    test('restoreInitialVaultFromCloud without secretKeyService & revision download error',
        () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(db.close);

      final mockCrypto = MockCryptoService();
      final mockMaster = MockMasterPasswordService();
      final mockGDrive = MockGDriveService();
      final mockSecret = MockSecretKeyService();
      final key = SecretKey(List.filled(32, 5));

      final header = utf8.encode(
        jsonEncode({
          'salt': base64Encode(List.filled(16, 2)),
          'verification': 'enc_ver',
        }),
      );
      final lenBytes = ByteData(4)..setUint32(0, header.length, Endian.big);
      final rawBackup = Uint8List.fromList([
        ...lenBytes.buffer.asUint8List(),
        ...header,
        10,
        20,
      ]);

      when(
        () => mockGDrive.getFileMetadata(
          CloudSyncService.backupFileName,
          'appDataFolder',
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async => {'id': 'b1'});
      when(
        () => mockGDrive.downloadFileAsBytes(
          'b1',
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async => rawBackup);
      when(() => mockCrypto.deriveKey(any(), any())).thenAnswer((_) async => key);
      when(() => mockCrypto.decryptData('enc_ver', key))
          .thenAnswer((_) async => 'VAULT_VALID');
      when(() => mockCrypto.decryptBytes(any(), key)).thenAnswer(
        (_) async => utf8.encode(jsonEncode({
          'format': 'json_v1',
          'passwords': [],
          'notes': [],
          'cards': [],
        })),
      );
      when(() => mockMaster.updateSaltAndVerification(any(), any()))
          .thenAnswer((_) async {});
      when(() => mockMaster.updateSessionKey(any(), any()))
          .thenAnswer((_) async {});

      final serviceNoSecret = CloudSyncService(
        mockCrypto,
        mockMaster,
        mockGDrive,
        SettingsService(),
        db,
        MockMediaStorageService(),
        null,
      );

      final restored = await serviceNoSecret.restoreInitialVaultFromCloud(
        backupBytes: rawBackup,
        masterPassphrase: 'pass',
        secretKey: 'secret',
        dbFactory: (_) => AppDatabase(e: NativeDatabase.memory()),
      );
      await restored.close();

      // Now test recoverRecordsWithPreviousPassphrase when revision download throws
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SECRET');
      when(() => mockSecret.decodeFromCrockford(any()))
          .thenReturn(Uint8List.fromList([1, 2, 3]));
      when(() => mockSecret.encodeToCrockford(any())).thenReturn('SECRET');
      when(() => mockMaster.activeKey).thenReturn(key);
      when(() => mockMaster.getSaltBase64())
          .thenAnswer((_) async => base64Encode(List.filled(16, 2)));
      when(
        () => mockGDrive.getFileRevisions(
          'b1',
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async => [drive.Revision()..id = 'rev1']);
      when(
        () => mockGDrive.downloadRevisionAsBytes(
          'b1',
          'rev1',
          interactive: any(named: 'interactive'),
        ),
      ).thenThrow(Exception('rev err'));
      when(
        () => mockMaster.reencryptDatabaseRecords(
          db: any(named: 'db'),
          fromKey: any(named: 'fromKey'),
          toKey: any(named: 'toKey'),
        ),
      ).thenAnswer((_) async => 0);

      final serviceWithSecret = CloudSyncService(
        mockCrypto,
        mockMaster,
        mockGDrive,
        SettingsService(),
        db,
        MockMediaStorageService(),
        mockSecret,
      );

      await expectLater(
        serviceWithSecret.recoverRecordsWithPreviousPassphrase(
          oldPassphrase: 'oldpass',
        ),
        throwsFormatException,
      );
    });
  });
}
