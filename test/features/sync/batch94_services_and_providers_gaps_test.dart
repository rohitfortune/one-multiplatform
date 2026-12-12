import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/cards/services/card_scanner_service.dart';
import 'package:one/features/cards/services/nfc_card_reader_service.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/wifi_transfer_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/features/sync/vault_backup_service.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context);
}

class MockCryptoService extends Mock implements CryptoService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class _FakeFailingDb extends Fake implements AppDatabase {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(SecretKey(List.filled(32, 0)));
    registerFallbackValue(File(''));
    registerFallbackValue(Uint8List(0));
  });

  group('Batch 94: Sync, WifiTransfer, OfflineFiles & CardScanner gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap94_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      for (final ch in [
        'plugins.flutter.io/path_provider',
        'google_mlkit_text_recognizer',
        'emv_nfc_reader',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(ch), null);
      }
      if (tempDir.existsSync()) {
        // Restore write permissions if any subdir was made read-only
        for (final e in tempDir.listSync(recursive: true)) {
          if (e is Directory) {
            Process.runSync('chmod', ['755', e.path]);
          }
        }
        tempDir.deleteSync(recursive: true);
      }
    });

    test('CloudSyncService sync card timestamp & restoreInitialVaultFromCloud default dbFactory + media err',
        () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(db.close);

      final t0 = DateTime.utc(2025, 1, 1);
      final t1 = DateTime.utc(2025, 1, 2);
      await db.into(db.secureNotes).insert(
            SecureNotesCompanion.insert(
              id: 'n1',
              encryptedTitle: 't',
              encryptedContent: 'c',
              createdAt: t0,
              updatedAt: t0,
            ),
          );
      await db.into(db.paymentCards).insert(
            PaymentCardsCompanion.insert(
              id: 'c1',
              encryptedTitle: 't',
              encryptedCardNumber: '4111',
              encryptedCardholderName: 'A',
              encryptedExpiryDate: '12/28',
              encryptedCvv: '123',
              createdAt: t1,
              updatedAt: t1,
            ),
          );

      final settings = SettingsService();
      await settings.setSyncProvider('gdrive');
      await settings.setLastSyncTime(DateTime.utc(2026, 1, 1));

      final mockMaster = MockMasterPasswordService();
      final mockGDrive = MockGDriveService();
      final mockCrypto = MockCryptoService();
      final mockMedia = MockMediaStorageService();
      final key = SecretKey(List.filled(32, 1));

      when(() => mockMaster.activeKey).thenReturn(key);
      when(
        () => mockGDrive.getFileMetadata(
          CloudSyncService.backupFileName,
          'appDataFolder',
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer(
        (_) async => {'id': 'b1', 'modifiedTime': DateTime.utc(2025, 1, 1)},
      );

      final service = CloudSyncService(
        mockCrypto,
        mockMaster,
        mockGDrive,
        settings,
        db,
        mockMedia,
      );
      await service.sync(interactive: false);

      // restoreInitialVaultFromCloud with dbFactory == null & media sync throwing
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

      when(() => mockCrypto.deriveKey(any(), any())).thenAnswer((_) async => key);
      when(() => mockCrypto.decryptData('enc_ver', key))
          .thenAnswer((_) async => 'VAULT_VALID');
      when(() => mockCrypto.encryptData(any(), key))
          .thenAnswer((_) async => 'enc_ver');
      when(() => mockCrypto.decryptBytes(any(), key)).thenAnswer(
        (_) async => utf8.encode(jsonEncode({
          'format': 'json_v1',
          'passwords': [],
          'notes': [],
          'cards': [],
        })),
      );
      when(() => mockMaster.getSaltBase64())
          .thenAnswer((_) async => base64Encode(List.filled(16, 2)));
      when(() => mockMaster.updateSaltAndVerification(any(), any()))
          .thenAnswer((_) async {});
      when(() => mockMaster.updateSessionKey(any(), any()))
          .thenAnswer((_) async {});
      when(() => mockMedia.getMediaDirectory())
          .thenThrow(Exception('media fail'));

      final restoredDb = await service.restoreInitialVaultFromCloud(
        backupBytes: rawBackup,
        masterPassphrase: 'pass',
        secretKey: 'secret',
      );
      await restoredDb.close();
    });

    test('VaultBackupService importBackupBytes with dbFactory == null', () async {
      final mockCrypto = MockCryptoService();
      final mockMaster = MockMasterPasswordService();
      final mockSecret = MockSecretKeyService();
      final key = SecretKey(List.filled(32, 3));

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

      when(() => mockSecret.decodeFromCrockford(any()))
          .thenReturn(Uint8List.fromList([1, 2, 3]));
      when(() => mockSecret.encodeToCrockford(any())).thenReturn('SEC');
      when(() => mockCrypto.deriveKey(any(), any())).thenAnswer((_) async => key);
      when(() => mockCrypto.decryptData('enc_ver', key))
          .thenAnswer((_) async => 'VAULT_VALID');
      when(() => mockCrypto.encryptData(any(), key))
          .thenAnswer((_) async => 'enc_ver');
      when(() => mockCrypto.decryptBytes(any(), key)).thenAnswer(
        (_) async => utf8.encode(jsonEncode({
          'format': 'json_v1',
          'passwords': [],
          'notes': [],
          'cards': [],
        })),
      );
      when(() => mockMaster.getSaltBase64())
          .thenAnswer((_) async => base64Encode(List.filled(16, 2)));
      when(() => mockMaster.updateSaltAndVerification(any(), any()))
          .thenAnswer((_) async {});
      when(() => mockMaster.updateSessionKey(any(), any()))
          .thenAnswer((_) async {});
      when(() => mockSecret.saveSecretKey(any())).thenAnswer((_) async {});

      final backupService = VaultBackupService(
        mockCrypto,
        mockMaster,
        mockSecret,
      );
      final restoredDb = await backupService.restoreInitialVaultFromBackup(
        backupBytes: rawBackup,
        passphrase: 'pass',
        secretKey: 'SEC',
      );
      await restoredDb.close();
    });

    test('OfflineFilesNotifier load error on throwing db & locked target dir fallback',
        () async {
      final mockDb = _FakeFailingDb();
      final c1 = ProviderContainer(
        overrides: [
          offlineFilesProvider.overrideWith((ref) => OfflineFilesNotifier(mockDb, ref)),
        ],
      );
      addTearDown(c1.dispose);
      c1.read(offlineFilesProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(c1.read(offlineFilesProvider).hasError, isTrue);

      // 2. prepareOfflineFileForOpening when targetDecryptedFile is a non-empty dir
      final mockMaster = MockMasterPasswordService();
      final mockCrypto = MockCryptoService();
      final key = SecretKey(List.filled(32, 4));
      when(() => mockMaster.activeKey).thenReturn(key);
      when(() => mockCrypto.decryptFileStream(any(), any(), key))
          .thenAnswer((_) async {});

      final c2 = ProviderContainer(
        overrides: [
          masterPasswordServiceProvider.overrideWithValue(mockMaster),
          cryptoServiceProvider.overrideWithValue(mockCrypto),
        ],
      );
      addTearDown(c2.dispose);

      final encFile = File(p.join(tempDir.path, 'doc.txt.enc'))
        ..writeAsBytesSync([1, 2, 3]);
      final decDir = Directory(p.join(tempDir.path, 'OneDecryptedFiles'))
        ..createSync(recursive: true);
      File(p.join(decDir.path, 'doc.txt')).writeAsStringSync('locked');
      Process.runSync('chmod', ['555', decDir.path]);

      final offlineNotifier = c2.read(offlineFilesProvider.notifier);
      final outPath = await offlineNotifier.prepareOfflineFileForOpening(
        encFile.path,
      );
      expect(outPath, contains('doc_'));
    });

    test('CardScannerService MLKit channel & deleteSync error, plus NfcCardReaderService channel',
        () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('google_mlkit_text_recognizer'),
          (call) async {
            if (call.method == 'vision#startTextRecognizer') {
              return {
                'text': '4111 1111 1111 1111\n12/28',
                'blocks': [],
              };
            }
            return null;
          },
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('emv_nfc_reader'),
          (call) async => null,
        );

        final roDir = Directory(p.join(tempDir.path, 'ro_dir'))..createSync();
        final imgFile = File(p.join(roDir.path, 'card.jpg'))
          ..writeAsBytesSync([1, 2, 3]);
        Process.runSync('chmod', ['555', roDir.path]);

        final scanner = CardScannerService();
        final scanned = await scanner.scanImage(
          XFile(imgFile.path),
          deleteAfterScan: true,
        );
        expect(scanned.cardNumber, isNotNull);

        final nfc = NfcCardReaderService();
        expect(await nfc.readCard(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
