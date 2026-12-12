import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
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
import 'package:one/ui/screens/settings_screen.dart';
import 'package:one/ui/screens/user_manual_screen.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

class FakeFilePicker extends FilePicker with MockPlatformInterfaceMixin {
  FakeFilePicker(this.result);
  final FilePickerResult? result;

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
      result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SettingsScreen manual, password prompt, recovery picker, and reset', () {
    late Directory tempDir;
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
        'setting_biometrics': false,
        'setting_last_sync_time': DateTime.utc(2025, 6, 1, 10, 30).toIso8601String(),
      });
      tempDir = Directory.systemTemp.createTempSync('settings_b51_');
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
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('opens User Manual, password prompt visibility/cancel, recovery empty/file pick, and full reset',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      const secureChannel =
          MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, (_) async => tempDir.path);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(secureChannel, (_) async => null);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathChannel, null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(secureChannel, null);
      });

      final backupFile = File(p.join(tempDir.path, 'old.onevault'))
        ..writeAsBytesSync([1, 2, 3]);
      FilePicker.platform = FakeFilePicker(
        FilePickerResult([
          PlatformFile(
            name: 'old.onevault',
            size: 3,
            path: backupFile.path,
          ),
        ]),
      );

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

      // 1. Last synced formatted time rendered
      expect(find.textContaining('Last synced:'), findsOneWidget);

      // 2. Open User Manual & pop back
      await tester.tap(find.byTooltip('User Manual'));
      await tester.pumpAndSettle();
      expect(find.byType(UserManualScreen), findsOneWidget);
      Navigator.of(tester.element(find.byType(UserManualScreen))).pop();
      await tester.pumpAndSettle();

      // 3. Secret Key -> Master Passphrase prompt visibility toggle & Cancel
      await tester.scrollUntilVisible(find.text('Secret Key'), 200);
      await tester.tap(find.text('Secret Key'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Show passphrase'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // 4. Recover Previous Data -> empty passphrase error + file pick
      await tester.scrollUntilVisible(find.text('Recover Previous Data'), 200);
      await tester.tap(find.text('Recover Previous Data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Recover Data'));
      await tester.pumpAndSettle();
      expect(
        find.text('Please enter your previous Master Passphrase.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Select .onevault Backup (Optional)'));
      for (int i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('old.onevault'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // 5. Reset Vault -> Permanently Reset
      await tester.scrollUntilVisible(find.text('Reset Vault'), 200);
      await tester.tap(find.text('Reset Vault'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Permanently Reset'));
      await tester.pumpAndSettle();
    });
  });
}
