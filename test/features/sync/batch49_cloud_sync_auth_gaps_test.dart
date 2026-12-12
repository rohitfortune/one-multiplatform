import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/ui/screens/auth_screen.dart';

class MockCryptoService extends Mock implements CryptoService {}

class MockMasterPasswordService extends Mock implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class FakeSecretKey extends Fake implements SecretKey {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(FakeSecretKey());
    registerFallbackValue(Uint8List(0));
  });

  group('CloudSyncService restoreInitialVaultFromCloud & recovery salt parsing', () {
    late Directory tempDir;
    late CryptoService crypto;
    late MockMasterPasswordService mockMaster;
    late MockSecretKeyService mockSecret;
    late MockGDriveService mockGDrive;
    late MockMediaStorageService mockMedia;
    late SettingsService settings;
    late AppDatabase db;
    late CloudSyncService syncService;

    setUp(() {
      SharedPreferences.setMockInitialValues({'setting_sync_provider': 'gdrive'});
      tempDir = Directory.systemTemp.createTempSync('sync_init_gaps_');
             crypto = MockCryptoService();
       // Stub CryptoService heavy operations
       when(() => crypto.deriveKey(any(), any()))
           .thenAnswer((_) async => SecretKey(List.filled(32, 0)));
       when(() => crypto.encryptData(any(), any()))
           .thenAnswer((inv) async => base64Encode(utf8.encode(inv.positionalArguments[0] as String)));
       when(() => crypto.encryptBytes(any(), any()))
           .thenAnswer((inv) async => Uint8List.fromList(inv.positionalArguments[0] as List<int>));
       when(() => crypto.decryptData(any(), any()))
           .thenAnswer((inv) async => utf8.decode(base64Decode(inv.positionalArguments[0] as String)));
       when(() => crypto.decryptBytes(any(), any()))
           .thenAnswer((inv) async => inv.positionalArguments[0] as Uint8List);
      mockMaster = MockMasterPasswordService();
      mockSecret = MockSecretKeyService();
      mockGDrive = MockGDriveService();
      mockMedia = MockMediaStorageService();
      settings = SettingsService();
      db = AppDatabase(e: NativeDatabase.memory());

      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 3)));
      when(() => mockMaster.getSaltBase64()).thenAnswer((_) async => null);
      when(() => mockMaster.updateSaltAndVerification(any(), any()))
          .thenAnswer((_) async {});
      when(() => mockMaster.updateSessionKey(any(), any()))
          .thenAnswer((_) async {});
      when(() => mockSecret.decodeFromCrockford(any()))
          .thenReturn(Uint8List.fromList(List.filled(16, 1)));
      when(() => mockSecret.encodeToCrockford(any()))
          .thenReturn('NORM-SECRET-KEY');
      when(() => mockSecret.saveSecretKey(any())).thenAnswer((_) async {});
      when(() => mockMedia.getMediaDirectory()).thenAnswer((_) async => tempDir);

      syncService = CloudSyncService(
        crypto,
        mockMaster,
        mockGDrive,
        settings,
        db,
        mockMedia,
        mockSecret,
      );
    });

    tearDown(() async {
      await db.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    Future<Uint8List> buildCloudBackup({
      required String passphrase,
      required String normalizedSecret,
      required Map<String, dynamic> payload,
    }) async {
      final salt = Uint8List.fromList(List.generate(32, (i) => i + 1));
      final saltB64 = base64Encode(salt);
      final derived = await crypto.deriveKey('$passphrase$normalizedSecret', salt);
      final verification = await crypto.encryptData('VAULT_VALID', derived);

      final headerJson = utf8.encode(
        jsonEncode({'salt': saltB64, 'verification': verification}),
      );
      final lenBytes = ByteData(4)..setUint32(0, headerJson.length, Endian.big);

      final encDb = await crypto.encryptBytes(
        utf8.encode(jsonEncode(payload)),
        derived,
      );

      return Uint8List.fromList([
        ...lenBytes.buffer.asUint8List(),
        ...headerJson,
        ...encDb,
      ]);
    }

    test('restoreInitialVaultFromCloud restores passwords, notes, cards and rejects bad format', () async {
      final existingDb = AppDatabase(e: NativeDatabase.memory());
      final now = DateTime.utc(2025, 6, 1).millisecondsSinceEpoch;

      final validBytes = await buildCloudBackup(
        passphrase: 'pass',
        normalizedSecret: 'NORM-SECRET-KEY',
        payload: {
          'format': 'json_v1',
          'passwords': [
            {
              'id': 'p1',
              'type': 'login',
              'encryptedTitle': 'T1',
              'createdAt': now,
              'updatedAt': now,
            },
          ],
          'notes': [
            {
              'id': 'n1',
              'encryptedTitle': 'N1',
              'encryptedContent': 'C1',
              'createdAt': now,
              'updatedAt': now,
            },
          ],
          'cards': [
            {
              'id': 'c1',
              'encryptedTitle': 'Card1',
              'encryptedCardholderName': 'Alice',
              'encryptedCardNumber': 'enc',
              'encryptedExpiryDate': 'enc',
              'encryptedCvv': 'enc',
              'createdAt': now,
              'updatedAt': now,
            },
          ],
        },
      );

      final badFormatBytes = await buildCloudBackup(
        passphrase: 'pass',
        normalizedSecret: 'NORM-SECRET-KEY',
        payload: {'format': 'unknown_v99'},
      );
      await expectLater(
        syncService.restoreInitialVaultFromCloud(
          masterPassphrase: 'pass',
          secretKey: 'RAW',
          backupBytes: badFormatBytes,
        ),
        throwsA(isA<FormatException>()),
      );

      when(
        () => mockGDrive.getDirectoryContents(
          'appDataFolder',
          interactive: false,
          isRetry: any(named: 'isRetry'),
          spaces: 'appDataFolder',
        ),
      ).thenThrow(Exception('offline'));

      final restored = await syncService.restoreInitialVaultFromCloud(
        masterPassphrase: 'pass',
        secretKey: 'RAW',
        backupBytes: validBytes,
        existingDbToClose: existingDb,
        dbFactory: (_) => AppDatabase(e: NativeDatabase.memory()),
      );
      addTearDown(() => restored.close());

      expect((await restored.select(restored.passwords).get()).length, 1);
      expect((await restored.select(restored.secureNotes).get()).length, 1);
      expect((await restored.select(restored.paymentCards).get()).length, 1);
      verify(() => mockSecret.saveSecretKey('NORM-SECRET-KEY')).called(1);
    });

    test('recoverRecordsWithPreviousPassphrase extracts salts from ONEV and cloud headers', () async {
      when(
        () => mockGDrive.getFileMetadata(
          CloudSyncService.backupFileName,
          'appDataFolder',
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async => null);
      when(() => mockSecret.getSecretKey())
          .thenAnswer((_) async => 'NORM-SECRET-KEY');

      // 1. ONEV header format
      final onevBytes = Uint8List.fromList([
        0x4F, 0x4E, 0x45, 0x56, 0x01,
        ...List.filled(32, 9),
      ]);
      await expectLater(
        syncService.recoverRecordsWithPreviousPassphrase(
          oldPassphrase: 'old',
          backupFileBytes: onevBytes,
        ),
        throwsA(isA<FormatException>()),
      );

      // 2. Cloud 4-byte JSON header format
      final metaJson = utf8.encode(
        jsonEncode({'salt': base64Encode(List.filled(32, 5))}),
      );
      final hdrLen = ByteData(4)..setUint32(0, metaJson.length, Endian.big);
      final cloudHdrBytes = Uint8List.fromList([
        ...hdrLen.buffer.asUint8List(),
        ...metaJson,
        1, 2, 3,
      ]);
      await expectLater(
        syncService.recoverRecordsWithPreviousPassphrase(
          oldPassphrase: 'old',
          backupFileBytes: cloudHdrBytes,
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('AuthScreen Reset Vault icon & missing cloud secret key error', () {
    late MockMasterPasswordService mockMaster;
    late MockSecretKeyService mockSecret;
    late MockBiometricService mockBio;
    late MockGDriveService mockGDrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockMaster = MockMasterPasswordService();
      mockSecret = MockSecretKeyService();
      mockBio = MockBiometricService();
      mockGDrive = MockGDriveService();
      when(() => mockMaster.getRemainingLockoutSeconds())
          .thenAnswer((_) async => 0);
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
    });

    testWidgets('opens Reset Vault dialog when setup and shows missing cloud secret key error',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      // Part 1: _isSetup = true -> Reset Vault tooltip button
      when(() => mockMaster.isSetup()).thenAnswer((_) async => true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
          ],
          child: const MaterialApp(home: AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Reset Vault'));
      await tester.pumpAndSettle();
      expect(find.text('Reset Vault?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Part 2: _isSetup = false -> Restore from Google Drive -> missing secret key
      when(() => mockMaster.isSetup()).thenAnswer((_) async => false);
      when(
        () => mockGDrive.authenticate(
          interactive: any(named: 'interactive'),
          isRetry: any(named: 'isRetry'),
          screenName: any(named: 'screenName'),
        ),
      ).thenAnswer((_) async => true);
      when(
        () => mockGDrive.getFileMetadata(
          CloudSyncService.backupFileName,
          'appDataFolder',
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async => {'id': 'bk_1'});
      when(
        () => mockGDrive.getFileMetadata(
          CloudSyncService.secretKeyFileName,
          'appDataFolder',
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async => null);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
          ],
          child: const MaterialApp(
            home: AuthScreen(key: ValueKey('setup_false')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore from appDataFolder backup'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).last, 'passphrase');
      await tester.tap(find.byIcon(Icons.visibility).last);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton).last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Cloud restore error:'), findsOneWidget);
    });
  });
}
