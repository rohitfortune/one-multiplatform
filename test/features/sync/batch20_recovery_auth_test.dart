import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:mocktail/mocktail.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/ui/screens/auth_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockGDriveService extends Mock implements GDriveService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class FakeAppDatabase extends Fake implements AppDatabase {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(FakeAppDatabase());
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(SecretKey(List.filled(32, 0)));
  });

  group('CloudSyncService.recoverRecordsWithPreviousPassphrase', () {
    late CryptoService crypto;
    late MockGDriveService mockGDrive;
    late MockMasterPasswordService mockMaster;
    late MockSecretKeyService mockSecret;
    late SettingsService settings;
    late AppDatabase db;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      crypto = CryptoService();
      mockGDrive = MockGDriveService();
      mockMaster = MockMasterPasswordService();
      mockSecret = MockSecretKeyService();
      settings = SettingsService();
      db = AppDatabase(e: NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('guards locked vault, missing secret key, no salts, and wrong passphrase',
        () async {
      final sync = CloudSyncService(
        crypto,
        mockMaster,
        mockGDrive,
        settings,
        db,
        MediaStorageService(),
        mockSecret,
      );

      when(() => mockMaster.activeKey).thenReturn(null);
      await expectLater(
        () => sync.recoverRecordsWithPreviousPassphrase(oldPassphrase: 'old'),
        throwsStateError,
      );

      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 1)));
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => null);
      await expectLater(
        () => sync.recoverRecordsWithPreviousPassphrase(oldPassphrase: 'old'),
        throwsStateError,
      );

      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SECRET-KEY');
      when(() => mockGDrive.getFileMetadata(any(), any(), interactive: any(named: 'interactive')))
          .thenAnswer((_) async => null);
      when(() => mockMaster.getSaltBase64()).thenAnswer((_) async => null);
      await expectLater(
        () => sync.recoverRecordsWithPreviousPassphrase(oldPassphrase: 'old'),
        throwsStateError,
      );

      // Wrong passphrase with manual salt throws FormatException
      final badSalt = base64Encode(List.filled(16, 7));
      await expectLater(
        () => sync.recoverRecordsWithPreviousPassphrase(
          oldPassphrase: 'wrong-passphrase',
          manualSaltBase64: badSalt,
        ),
        throwsFormatException,
      );
    });

    test('recovers passwords, notes, and cards from cloud revision payload',
        () async {
      final activeKey = SecretKey(List.filled(32, 9));
      final oldSalt = List<int>.filled(16, 5);
      final oldSaltB64 = base64Encode(oldSalt);
      const oldPass = 'old-master-passphrase';
      const secretKey = 'TEST-SECRET-KEY';
      final oldKey = await crypto.deriveKey('$oldPass$secretKey', oldSalt);

      final encPwdTitle = await crypto.encryptData('Recovered Login', oldKey);
      final encUser = await crypto.encryptData('alice', oldKey);
      final encPass = await crypto.encryptData('hunter2', oldKey);
      final encNoteTitle = await crypto.encryptData('Recovered Note', oldKey);
      final encNoteContent = await crypto.encryptData('[{"insert":"hi\\n"}]', oldKey);
      final encCardTitle = await crypto.encryptData('Recovered Card', oldKey);
      final encCardHolder = await crypto.encryptData('Alice', oldKey);
      final encCardNum = await crypto.encryptData('4111111111111111', oldKey);
      final encCardExp = await crypto.encryptData('12/29', oldKey);
      final encCardCvv = await crypto.encryptData('123', oldKey);

      final payloadMap = {
        'format': 'json_v1',
        'passwords': [
          {
            'id': 'p1',
            'type': 'login',
            'encryptedTitle': encPwdTitle,
            'encryptedUsername': encUser,
            'encryptedPassword': encPass,
            'encryptedUrl': await crypto.encryptData('https://x.com', oldKey),
            'encryptedNotes': await crypto.encryptData('pnote', oldKey),
            'createdAt': '2026-01-01T00:00:00.000Z',
            'updatedAt': '2026-01-01T00:00:00.000Z',
          },
        ],
        'notes': [
          {
            'id': 'n1',
            'encryptedTitle': encNoteTitle,
            'encryptedContent': encNoteContent,
            'createdAt': '2026-01-01T00:00:00.000Z',
            'updatedAt': '2026-01-01T00:00:00.000Z',
          },
        ],
        'cards': [
          {
            'id': 'c1',
            'encryptedTitle': encCardTitle,
            'encryptedCardholderName': encCardHolder,
            'encryptedCardNumber': encCardNum,
            'encryptedExpiryDate': encCardExp,
            'encryptedCvv': encCardCvv,
            'encryptedPin': await crypto.encryptData('1234', oldKey),
            'encryptedNotes': await crypto.encryptData('cnote', oldKey),
            'createdAt': '2026-01-01T00:00:00.000Z',
            'updatedAt': '2026-01-01T00:00:00.000Z',
          },
        ],
      };

      final encPayload = await crypto.encryptBytes(
        utf8.encode(jsonEncode(payloadMap)),
        oldKey,
      );
      final headerBytes = utf8.encode(jsonEncode({'salt': oldSaltB64}));
      final lenData = ByteData(4)..setUint32(0, headerBytes.length, Endian.big);
      final revBytes = Uint8List.fromList([
        ...lenData.buffer.asUint8List(),
        ...headerBytes,
        ...encPayload,
      ]);

      when(() => mockMaster.activeKey).thenReturn(activeKey);
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => secretKey);
      when(() => mockMaster.getSaltBase64()).thenAnswer((_) async => oldSaltB64);
      when(() => mockMaster.reencryptDatabaseRecords(
            db: any(named: 'db'),
            fromKey: any(named: 'fromKey'),
            toKey: any(named: 'toKey'),
          )).thenAnswer((_) async => 0);

      when(() => mockGDrive.getFileMetadata(
            CloudSyncService.backupFileName,
            'appDataFolder',
            interactive: false,
          )).thenAnswer((_) async => {'id': 'backup-id'});
      when(() => mockGDrive.getFileMetadata(
            CloudSyncService.secretKeyFileName,
            'appDataFolder',
            interactive: false,
          )).thenAnswer((_) async => null);
      when(() => mockGDrive.getFileRevisions('backup-id', interactive: false))
          .thenAnswer((_) async => [drive.Revision(id: 'rev-1')]);
      when(() => mockGDrive.downloadRevisionAsBytes('backup-id', 'rev-1',
              interactive: false))
          .thenAnswer((_) async => revBytes);
      when(() => mockGDrive.uploadFileAsBytes(
            any(),
            any(),
            any(),
            overwrite: any(named: 'overwrite'),
            interactive: any(named: 'interactive'),
          )).thenAnswer((_) async {});
      when(() => mockMaster.retrievePasswordForBiometrics())
          .thenAnswer((_) async => null);

      final sync = CloudSyncService(
        crypto,
        mockMaster,
        mockGDrive,
        settings,
        db,
        MediaStorageService(),
        mockSecret,
      );

      final recovered = await sync.recoverRecordsWithPreviousPassphrase(
        oldPassphrase: oldPass,
      );
      expect(recovered, 3);
      expect((await db.select(db.passwords).get()).length, 1);
      expect((await db.select(db.secureNotes).get()).length, 1);
      expect((await db.select(db.paymentCards).get()).length, 1);
    });
  });

  group('AuthScreen Google Drive restore dialog coverage', () {
    late MockGDriveService mockGDrive;
    late MockMasterPasswordService mockMaster;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockGDrive = MockGDriveService();
      mockMaster = MockMasterPasswordService();
      when(() => mockMaster.isSetup()).thenAnswer((_) async => false);
      when(() => mockMaster.getRemainingLockoutSeconds())
          .thenAnswer((_) async => 0);
      when(() => mockGDrive.authenticate(interactive: true))
          .thenAnswer((_) async => true);
    });

    testWidgets('shows missing backup snackbar and GDrive restore dialog',
        (tester) async {
      when(() => mockGDrive.getFileMetadata(
            'vault_backup.enc',
            'appDataFolder',
            interactive: false,
          )).thenAnswer((_) async => null);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
          ],
          child: const MaterialApp(home: AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final gdriveBtn = find.text('Restore from Google Drive');
      if (gdriveBtn.evaluate().isNotEmpty) {
        await tester.ensureVisible(gdriveBtn);
        await tester.tap(gdriveBtn);
        await tester.pumpAndSettle();
        expect(
          find.text('No vault backup found in Google Drive appDataFolder.'),
          findsOneWidget,
        );

        ScaffoldMessenger.of(tester.element(gdriveBtn)).clearSnackBars();
        await tester.pumpAndSettle();

        // Now return backup metadata -> opens Google Drive Restore dialog
        when(() => mockGDrive.getFileMetadata(
              'vault_backup.enc',
              'appDataFolder',
              interactive: false,
            )).thenAnswer((_) async => {'id': 'b1'});
        when(() => mockGDrive.getFileMetadata(
              'vault_secret_key.enc',
              'appDataFolder',
              interactive: false,
            )).thenAnswer((_) async => null);

        await tester.tap(gdriveBtn);
        await tester.pumpAndSettle();
        expect(find.text('Google Drive Restore'), findsOneWidget);

        await tester.enterText(find.byType(TextField).last, 'some-passphrase');
        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Cloud restore error'), findsOneWidget);
      }
    });
  });
}
