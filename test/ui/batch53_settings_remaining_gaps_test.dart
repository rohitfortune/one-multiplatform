import 'dart:io';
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
import 'package:one/core/services/settings_service.dart';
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

class ThrowingFilePicker extends FilePicker with MockPlatformInterfaceMixin {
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
  }) async {
    throw Exception('picker error');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockMasterPasswordService mockMaster;
  late MockSecretKeyService mockSecret;
  late MockBiometricService mockBio;
  late MockGDriveService mockGDrive;
  late MockOneDriveService mockOneDrive;
  late MockCloudSyncService mockCloudSync;
  late MockVaultBackupService mockBackup;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'setting_sync_provider': 'gdrive',
      'setting_auto_sync': true,
    });
    mockMaster = MockMasterPasswordService();
    mockSecret = MockSecretKeyService();
    mockBio = MockBiometricService();
    mockGDrive = MockGDriveService();
    mockOneDrive = MockOneDriveService();
    mockCloudSync = MockCloudSyncService();
    mockBackup = MockVaultBackupService();

    when(() => mockGDrive.onCurrentUserChanged)
        .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
    when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
        .thenAnswer((_) async => false);
    when(() => mockOneDrive.isLoggedIn()).thenThrow(Exception('onedrive err'));
    when(() => mockMaster.activePassphrase).thenReturn(null);
    when(() => mockMaster.retrievePasswordForBiometrics())
        .thenAnswer((_) async => null);
    when(() => mockMaster.unlock(any())).thenAnswer((_) async => true);
    when(() => mockMaster.storePasswordForBiometrics(any()))
        .thenAnswer((_) async {});
    when(() => mockMaster.clearPasswordForBiometrics())
        .thenAnswer((_) async {});
    when(() => mockMaster.rekeyMasterPassword(any(), db: any(named: 'db')))
        .thenAnswer((_) async {});
  });

  group('SettingsScreen remaining gaps', () {
    testWidgets(
        'biometrics passphrase confirm, view secret key empty, auto-sync off/on, and locked export',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => true);
      when(() => mockBio.authenticate(
            localizedReason: any(named: 'localizedReason'),
          )).thenAnswer((_) async => true);
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => null);
      when(
        () => mockCloudSync.sync(
          interactive: any(named: 'interactive'),
          onBeforeRestore: any(named: 'onBeforeRestore'),
        ),
      ).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWith((ref) => null),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            cloudSyncServiceProvider.overrideWithValue(mockCloudSync),
            vaultBackupServiceProvider.overrideWithValue(mockBackup),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. OneDrive error state should render 'Error'
      expect(find.text('Error'), findsOneWidget);

      // 2. Toggle Biometrics ON -> Confirm Passphrase dialog
      await tester.tap(find.text('Biometric Unlock'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm Passphrase'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'my-passphrase');
      await tester.tap(find.text('Enable'));
      await tester.pumpAndSettle();
      verify(() => mockMaster.storePasswordForBiometrics('my-passphrase'))
          .called(1);

      // 3. View Secret Key when secretKey is null
      await tester.scrollUntilVisible(find.text('Secret Key'), 200);
      await tester.tap(find.text('Secret Key'));
      await tester.pumpAndSettle();
      expect(find.text('No Secret Key configured.'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(SettingsScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // 4. Auto Sync toggle OFF then ON
      await tester.scrollUntilVisible(find.text('Auto Sync'), 200);
      await tester.tap(find.text('Auto Sync'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auto Sync'));
      await tester.pumpAndSettle();
      expect(
        find.text('Auto Sync enabled and synced successfully!'),
        findsOneWidget,
      );
      ScaffoldMessenger.of(tester.element(find.byType(SettingsScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // 5. Export .onevault Backup when db is null
      await tester.scrollUntilVisible(find.text('Export Backup'), 200);
      await tester.tap(find.text('Export Backup'));
      await tester.pumpAndSettle();
      expect(find.text('Vault is locked.'), findsOneWidget);
    });

    testWidgets(
        'Change Master Passphrase dialog validation, toggles, and post-rekey sync failure',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(() => db.close());

      when(() => mockBio.authenticate(
            localizedReason: any(named: 'localizedReason'),
          )).thenAnswer((_) async => false);
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SECRET');
      when(() => mockCloudSync.uploadSecretKeyEnvelope(any()))
          .thenAnswer((_) async {});
      when(
        () => mockCloudSync.sync(
          interactive: any(named: 'interactive'),
          onBeforeRestore: any(named: 'onBeforeRestore'),
        ),
      ).thenThrow(Exception('sync failed'));
      when(() => mockCloudSync.forceBackup())
          .thenThrow(Exception('backup failed'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWith((ref) => db),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            cloudSyncServiceProvider.overrideWithValue(mockCloudSync),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Master Passphrase'), 200);
      await tester.tap(find.text('Master Passphrase'));
      await tester.pumpAndSettle();

      // Toggle visibility icons on old & new passphrase fields
      final showIcons = find.byTooltip('Show passphrase');
      await tester.tap(showIcons.first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Show passphrase').first);
      await tester.pumpAndSettle();

      // Enter mismatched passphrases
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'oldpass');
      await tester.enterText(fields.at(1), 'NewPassphrase123!');
      await tester.enterText(fields.at(2), 'Different123!');
      await tester.tap(find.text('Update Passphrase'));
      await tester.pumpAndSettle();
      expect(find.text('Passphrases do not match.'), findsOneWidget);

      // Fix confirm passphrase and submit
      await tester.enterText(fields.at(2), 'NewPassphrase123!');
      await tester.tap(find.text('Update Passphrase'));
      await tester.pumpAndSettle();

      // Post-rekey sync failed dialog -> tap Overwrite Cloud (which also fails)
      expect(find.text('Overwrite Cloud'), findsOneWidget);
      await tester.tap(find.text('Overwrite Cloud'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Failed to update cloud backup:'),
        findsOneWidget,
      );
    });

    testWidgets(
        'RecoverVaultDialog handles picker error, visibility toggle, onSubmitted, and success Done',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      FilePicker.platform = ThrowingFilePicker();
      when(
        () => mockCloudSync.recoverRecordsWithPreviousPassphrase(
          oldPassphrase: 'old-pass',
          backupFileBytes: null,
        ),
      ).thenAnswer((_) async => 2);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            cloudSyncServiceProvider.overrideWithValue(mockCloudSync),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Recover Previous Data'), 200);
      await tester.tap(find.text('Recover Previous Data'));
      await tester.pumpAndSettle();

      // Trigger picker error
      await tester.tap(find.text('Select .onevault Backup (Optional)'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Failed to load backup file:'),
        findsOneWidget,
      );

      // Toggle visibility
      await tester.tap(find.byTooltip('Show passphrase'));
      await tester.pumpAndSettle();

      // Enter passphrase and submit via keyboard action
      await tester.enterText(find.byType(TextField), 'old-pass');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.text('Vault Data Recovered'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
    });
  });
}
