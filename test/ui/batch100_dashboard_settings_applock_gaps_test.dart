import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/features/sync/vault_backup_service.dart';
import 'package:one/ui/screens/dashboard_screen.dart';
import 'package:one/ui/screens/settings_screen.dart';
import 'package:one/ui/widgets/app_lock_overlay.dart';

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

class MockVaultBackupService extends Mock implements VaultBackupService {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockClipboardSecurityService extends Mock
    implements ClipboardSecurityService {}

class FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<String> prepareOfflineFileForOpening(String localEncPath) async =>
      localEncPath;

  @override
  Future<void> clearAllOfflineFiles() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(AppDatabase(e: NativeDatabase.memory()));
  });

  group('Batch 100: Dashboard, Settings & AppLockOverlay gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap100_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('receive_sharing_intent/messages'),
        (call) async => null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('receive_sharing_intent/events-media'),
        (call) async => null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/quick_actions'),
        (call) async => null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async => null,
      );
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      for (final ch in [
        'plugins.flutter.io/path_provider',
        'receive_sharing_intent/messages',
        'receive_sharing_intent/events-media',
        'plugins.flutter.io/quick_actions',
        'plugins.it_nomads.com/flutter_secure_storage',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(ch), null);
      }
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'DashboardScreen iOS init & ReceiveSharingIntent EventChannel data & error',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        try {
          final mockLocal = MockLocalStorageService();
          final mockGDrive = MockGDriveService();
          final mockOneDrive = MockOneDriveService();
          when(() => mockLocal.getRootDirectory())
              .thenAnswer((_) async => tempDir.path);
          when(() => mockLocal.getDirectoryContents(any()))
              .thenAnswer((_) async => []);
          when(() => mockGDrive.onCurrentUserChanged)
              .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
          when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
              .thenAnswer((_) async => false);
          when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                localStorageServiceProvider.overrideWithValue(mockLocal),
                gDriveServiceProvider.overrideWithValue(mockGDrive),
                oneDriveServiceProvider.overrideWithValue(mockOneDrive),
                offlineFilesProvider.overrideWith(
                  (ref) => FakeOfflineFilesNotifier(null, ref),
                ),
              ],
              child: const MaterialApp(home: DashboardScreen()),
            ),
          );
          await tester.pumpAndSettle();

          const codec = StandardMethodCodec();
          // Send media stream event (lines 50-52)
          await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            'receive_sharing_intent/events-media',
            codec.encodeSuccessEnvelope(
              jsonEncode([
                {
                  'path': '${tempDir.path}/shared.txt',
                  'type': 'file',
                }
              ]),
            ),
            (_) {},
          );
          await tester.pumpAndSettle();

          // Send media stream error (lines 55-56)
          await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            'receive_sharing_intent/events-media',
            codec.encodeErrorEnvelope(
              code: 'ERR',
              message: 'stream fail',
              details: null,
            ),
            (_) {},
          );
          await tester.pumpAndSettle();
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'SettingsScreen Export Backup (lines 709-710) & syncNotifierProvider listener (line 930)',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final db = AppDatabase(e: NativeDatabase.memory());
        addTearDown(db.close);

        final mockMaster = MockMasterPasswordService();
        final mockSecret = MockSecretKeyService();
        final mockBio = MockBiometricService();
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        final mockCloudSync = MockCloudSyncService();
        final mockBackup = MockVaultBackupService();

        when(() => mockMaster.activeHexKey).thenReturn('0' * 64);
        when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SEC');
        when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
        when(() => mockBackup.exportBackupBytes(any()))
            .thenAnswer((_) async => Uint8List.fromList([1, 2, 3]));
        when(() => mockCloudSync.sync()).thenAnswer((_) async {
          await SettingsService().setLastSyncTime(DateTime.utc(2026, 6, 1));
        });

        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWith((ref) => db),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            cloudSyncServiceProvider.overrideWithValue(mockCloudSync),
            vaultBackupServiceProvider.overrideWithValue(mockBackup),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Trigger syncNotifierProvider state change so ref.listen updates _lastSyncTime (line 930)
        await container.read(syncNotifierProvider.notifier).syncNow();
        await tester.pumpAndSettle();

        // Scroll to Export Backup & tap (lines 709-710)
        await tester.scrollUntilVisible(
          find.text('Export Backup'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Export Backup'));
        await tester.pumpAndSettle();
        verify(() => mockBackup.exportBackupBytes(any())).called(1);
      },
    );
  });
}
