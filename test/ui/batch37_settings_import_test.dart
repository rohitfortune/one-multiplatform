import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/features/sync/vault_backup_service.dart';
import 'package:one/ui/screens/settings_screen.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

class MockVaultBackupService extends Mock implements VaultBackupService {}

class FakeFilePicker extends Fake
    with MockPlatformInterfaceMixin
    implements FilePicker {
  FilePickerResult? nextResult;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      nextResult;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SettingsScreen Import Backup dialog', () {
    late MockMasterPasswordService mockMaster;
    late MockSecretKeyService mockSecret;
    late MockBiometricService mockBio;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;
    late MockCloudSyncService mockSync;
    late MockVaultBackupService mockBackup;
    late AppDatabase db;

    setUp(() {
      SharedPreferences.setMockInitialValues({
        'setting_theme_mode': 'system',
        'setting_haptic_level': 'light',
        'setting_telemetry_enabled': false,
        'setting_sync_provider': 'none',
        'setting_auto_sync': false,
        'setting_app_lock': false,
        'setting_biometrics': false,
      });
      mockMaster = MockMasterPasswordService();
      mockSecret = MockSecretKeyService();
      mockBio = MockBiometricService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();
      mockSync = MockCloudSyncService();
      mockBackup = MockVaultBackupService();
      db = AppDatabase(e: NativeDatabase.memory());

      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 1)));
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SECRET');
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('imports .onevault backup with error and success',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final fakePicker = FakeFilePicker();
      FilePicker.platform = fakePicker;
      final bytes = Uint8List.fromList([10, 20, 30]);
      fakePicker.nextResult = FilePickerResult([
        PlatformFile(name: 'vault.onevault', size: 3, bytes: bytes),
      ]);

      when(() => mockBackup.restoreInitialVaultFromBackup(
            backupBytes: bytes,
            passphrase: 'bad',
            secretKey: 'BAD',
            existingDbToClose: any(named: 'existingDbToClose'),
          )).thenThrow(Exception('wrong key'));

      final restoredDb = AppDatabase(e: NativeDatabase.memory());
      when(() => mockBackup.restoreInitialVaultFromBackup(
            backupBytes: bytes,
            passphrase: 'good',
            secretKey: 'GOOD',
            existingDbToClose: any(named: 'existingDbToClose'),
          )).thenAnswer((_) async => restoredDb);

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
            vaultBackupServiceProvider.overrideWithValue(mockBackup),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Error path
      await tester.tap(find.text('Import Backup'));
      await tester.pumpAndSettle();
      expect(find.text('Import .onevault Backup'), findsOneWidget);

      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), 'bad');
      await tester.enterText(fields.at(1), 'BAD');
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Restore failed:'), findsOneWidget);

      ScaffoldMessenger.of(tester.element(find.byType(SettingsScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // 2. Success path
      await tester.tap(find.text('Import Backup'));
      await tester.pumpAndSettle();
      final fields2 = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields2.at(0), 'good');
      await tester.enterText(fields2.at(1), 'GOOD');
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(find.text('Backup successfully restored!'), findsOneWidget);

      await restoredDb.close();
    });
  });
}
