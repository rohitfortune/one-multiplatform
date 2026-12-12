import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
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
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/ui/screens/settings_screen.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SettingsScreen App Lock & Sync Now dialogs', () {
    late MockMasterPasswordService mockMaster;
    late MockSecretKeyService mockSecret;
    late MockBiometricService mockBio;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;
    late MockCloudSyncService mockSync;
    late AppDatabase db;

    setUp(() {
      SharedPreferences.setMockInitialValues({
        'setting_theme_mode': 'system',
        'setting_haptic_level': 'light',
        'setting_telemetry_enabled': false,
        'setting_sync_provider': 'gdrive',
        'setting_auto_sync': false,
        'setting_app_lock': false,
        'setting_app_lock_timeout': 'immediately',
        'setting_biometrics': false,
      });
      mockMaster = MockMasterPasswordService();
      mockSecret = MockSecretKeyService();
      mockBio = MockBiometricService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();
      mockSync = MockCloudSyncService();
      db = AppDatabase(e: NativeDatabase.memory());

      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 1)));
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SECRET');
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => true);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> pumpSettings(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWith((ref) => db),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            cloudSyncServiceProvider.overrideWithValue(mockSync),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('toggles App Lock timeout and runs Sync Now success & conflicts',
        (tester) async {
      when(
        () => mockSync.sync(
          onBeforeRestore: any(named: 'onBeforeRestore'),
          isDatabaseEmpty: any(named: 'isDatabaseEmpty'),
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async {});
      when(() => mockSync.mergeFromCloud(any(), any(), any()))
          .thenAnswer((_) async {});
      when(() => mockSync.syncToCloud(any(), any())).thenAnswer((_) async {});
      when(
        () => mockSync.forceRestore(
          onBeforeRestore: any(named: 'onBeforeRestore'),
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async {});
      when(() => mockSync.forceBackup(interactive: any(named: 'interactive')))
          .thenAnswer((_) async {});

      await pumpSettings(tester);

      // Enable App Lock & change Lock Timeout
      await tester.scrollUntilVisible(find.text('App Lock'), 200);
      await tester.tap(find.text('App Lock'));
      await tester.pumpAndSettle();

      expect(find.text('Lock Timeout'), findsOneWidget);
      await tester.tap(find.text('Immediately'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 minute'));
      await tester.pumpAndSettle();
      expect(await SettingsService().getAppLockTimeout(), '1min');

      // Sync Now -> success
      await tester.scrollUntilVisible(find.text('Sync Now'), 200);
      await tester.tap(find.text('Sync Now'));
      await tester.pumpAndSettle();
      expect(find.text('Synced successfully'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(SettingsScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // Sync Now -> Sync conflict -> Merge Both (LWW)
      when(
        () => mockSync.sync(
          onBeforeRestore: any(named: 'onBeforeRestore'),
          isDatabaseEmpty: any(named: 'isDatabaseEmpty'),
          interactive: any(named: 'interactive'),
        ),
      ).thenThrow(Exception('Sync conflict detected'));

      await tester.tap(find.text('Sync Now'));
      await tester.pumpAndSettle();
      expect(find.text('Sync Conflict Detected'), findsOneWidget);
      await tester.tap(find.text('Merge Both (LWW)'));
      await tester.pumpAndSettle();
      verify(() => mockSync.mergeFromCloud('gdrive', null, true)).called(1);
      ScaffoldMessenger.of(tester.element(find.byType(SettingsScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // Sync Now -> Sync conflict -> Overwrite Local
      await tester.tap(find.text('Sync Now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Overwrite Local'));
      await tester.pumpAndSettle();
      verify(
        () => mockSync.forceRestore(
          onBeforeRestore: any(named: 'onBeforeRestore'),
          interactive: true,
        ),
      ).called(1);
      ScaffoldMessenger.of(tester.element(find.byType(SettingsScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // Sync Now -> Sync conflict -> Overwrite Cloud
      await tester.tap(find.text('Sync Now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Overwrite Cloud'));
      await tester.pumpAndSettle();
      verify(() => mockSync.forceBackup(interactive: true)).called(1);
    });
  });

  group('CloudSyncService mergeFromCloud & restoreFromCloud gaps', () {
    late Directory tempDir;
    late AppDatabase db;
    late CryptoService crypto;
    late MockMasterPasswordService mockMaster;
    late MockGDriveService mockGDrive;
    late MockMediaStorageService mockMedia;
    late SettingsService settings;
    late CloudSyncService syncService;
    late SecretKey key;

    setUp(() {
      SharedPreferences.setMockInitialValues({'setting_sync_provider': 'gdrive'});
      tempDir = Directory.systemTemp.createTempSync('cloud_sync_gap_');
      db = AppDatabase(e: NativeDatabase.memory());
      crypto = CryptoService();
      mockMaster = MockMasterPasswordService();
      mockGDrive = MockGDriveService();
      mockMedia = MockMediaStorageService();
      settings = SettingsService();
      key = SecretKey(List.filled(32, 7));

      when(() => mockMaster.activeKey).thenReturn(key);
      when(() => mockMedia.getMediaDirectory()).thenAnswer((_) async => tempDir);

      syncService = CloudSyncService(
        crypto,
        mockMaster,
        mockGDrive,
        settings,
        db,
        mockMedia,
      );
    });

    tearDown(() async {
      await db.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('mergeFromCloud inserts new records, resolves equal-timestamp tombstones, and downloads media', () async {
      final now = DateTime.utc(2025, 6, 1, 12, 0, 0);

      // Local records with same updatedAt and isDeleted=false for tie-breaker
      await db.into(db.passwords).insert(
        PasswordsCompanion.insert(
          id: 'p_tie',
          type: 'login',
          encryptedTitle: 'Tie',
          encryptedUsername: const Value('u'),
          encryptedPassword: const Value('enc'),
          createdAt: now,
          updatedAt: now,
          isDeleted: const Value(false),
        ),
      );
      await db.into(db.secureNotes).insert(
        SecureNotesCompanion.insert(
          id: 'n_tie',
          encryptedTitle: 'TieNote',
          encryptedContent: 'enc',
          createdAt: now,
          updatedAt: now,
          isDeleted: const Value(false),
        ),
      );
      await db.into(db.paymentCards).insert(
        PaymentCardsCompanion.insert(
          id: 'c_tie',
          encryptedTitle: 'CardTie',
          encryptedCardholderName: 'Alice',
          encryptedCardNumber: 'enc',
          encryptedExpiryDate: 'enc',
          encryptedCvv: 'enc',
          createdAt: now,
          updatedAt: now,
          isDeleted: const Value(false),
        ),
      );

      final payload = jsonEncode({
        'format': 'json_v1',
        'passwords': [
          {
            'id': 'p_new',
            'type': 'login',
            'encryptedTitle': 'NewP',
            'encryptedUsername': 'u2',
            'encryptedPassword': 'enc',
            'createdAt': now.millisecondsSinceEpoch,
            'updatedAt': now.millisecondsSinceEpoch,
            'isDeleted': false,
          },
          {
            'id': 'p_tie',
            'type': 'login',
            'encryptedTitle': 'Tie',
            'encryptedUsername': 'u',
            'encryptedPassword': 'enc',
            'createdAt': now.millisecondsSinceEpoch,
            'updatedAt': now.millisecondsSinceEpoch,
            'isDeleted': true,
          },
        ],
        'notes': [
          {
            'id': 'n_new',
            'encryptedTitle': 'NewN',
            'encryptedContent': 'enc',
            'createdAt': now.millisecondsSinceEpoch,
            'updatedAt': now.millisecondsSinceEpoch,
            'isDeleted': false,
          },
          {
            'id': 'n_tie',
            'encryptedTitle': 'TieNote',
            'encryptedContent': 'enc',
            'createdAt': now.millisecondsSinceEpoch,
            'updatedAt': now.millisecondsSinceEpoch,
            'isDeleted': true,
          },
        ],
        'cards': [
          {
            'id': 'c_new',
            'encryptedTitle': 'CardNew',
            'encryptedCardholderName': 'Bob',
            'encryptedCardNumber': 'enc',
            'encryptedExpiryDate': 'enc',
            'encryptedCvv': 'enc',
            'createdAt': now.millisecondsSinceEpoch,
            'updatedAt': now.millisecondsSinceEpoch,
            'isDeleted': false,
          },
          {
            'id': 'c_tie',
            'encryptedTitle': 'CardTie',
            'encryptedCardholderName': 'Alice',
            'encryptedCardNumber': 'enc',
            'encryptedExpiryDate': 'enc',
            'encryptedCvv': 'enc',
            'createdAt': now.millisecondsSinceEpoch,
            'updatedAt': now.millisecondsSinceEpoch,
            'isDeleted': true,
          },
        ],
      });

      final encrypted = await crypto.encryptBytes(utf8.encode(payload), key);
      when(
        () => mockGDrive.getFileMetadata(
          CloudSyncService.backupFileName,
          'appDataFolder',
          interactive: false,
        ),
      ).thenAnswer((_) async => {'id': 'bk_1'});
      when(
        () => mockGDrive.downloadFileAsBytes('bk_1', interactive: false),
      ).thenAnswer((_) async => Uint8List.fromList(encrypted));

      // Media sync stubs
      when(
        () => mockGDrive.getDirectoryContents(
          'appDataFolder',
          interactive: false,
          isRetry: any(named: 'isRetry'),
          spaces: 'appDataFolder',
        ),
      ).thenAnswer(
        (_) async => [
          FileItem(
            id: 'media_folder_1',
            name: 'Media',
            isDirectory: true,
            size: 0,
            systemType: FileSystemType.gdrive,
          ),
        ],
      );
      when(
        () => mockGDrive.getDirectoryContents(
          'media_folder_1',
          interactive: false,
          isRetry: any(named: 'isRetry'),
          spaces: 'appDataFolder',
        ),
      ).thenAnswer(
        (_) async => [
          FileItem(
            id: 'rm_1',
            name: 'img1.enc',
            isDirectory: false,
            size: 10,
            systemType: FileSystemType.gdrive,
          ),
        ],
      );
      when(
        () => mockGDrive.downloadFile(
          'rm_1',
          '${tempDir.path}/img1.enc',
          interactive: false,
        ),
      ).thenAnswer((_) async {});

      await syncService.mergeFromCloud();

      final pRows = await db.select(db.passwords).get();
      expect(pRows.length, 2);
      expect(pRows.firstWhere((e) => e.id == 'p_tie').isDeleted, isTrue);

      final nRows = await db.select(db.secureNotes).get();
      expect(nRows.length, 2);
      expect(nRows.firstWhere((e) => e.id == 'n_tie').isDeleted, isTrue);

      final cRows = await db.select(db.paymentCards).get();
      expect(cRows.length, 2);
      expect(cRows.firstWhere((e) => e.id == 'c_tie').isDeleted, isTrue);

      verify(
        () => mockGDrive.downloadFile(
          'rm_1',
          '${tempDir.path}/img1.enc',
          interactive: false,
        ),
      ).called(1);
    });

    test('restoreFromCloud throws when locked or remote backup missing', () async {
      when(() => mockMaster.activeKey).thenReturn(null);
      await expectLater(
        syncService.restoreFromCloud(),
        throwsA(isA<Exception>()),
      );

      when(() => mockMaster.activeKey).thenReturn(key);
      when(
        () => mockGDrive.getFileMetadata(
          CloudSyncService.backupFileName,
          'appDataFolder',
          interactive: false,
        ),
      ).thenAnswer((_) async => null);
      await expectLater(
        syncService.restoreFromCloud(),
        throwsA(isA<Exception>()),
      );
    });
  });
}
