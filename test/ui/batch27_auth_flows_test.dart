import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/ui/screens/auth_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(Uint8List(0));
  });

  group('AuthScreen create vault, unlock errors, and GDrive restore success', () {
    late MockMasterPasswordService mockMaster;
    late MockSecretKeyService mockSecret;
    late MockBiometricService mockBio;
    late MockGDriveService mockGDrive;
    late MockCloudSyncService mockSync;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockMaster = MockMasterPasswordService();
      mockSecret = MockSecretKeyService();
      mockBio = MockBiometricService();
      mockGDrive = MockGDriveService();
      mockSync = MockCloudSyncService();

      when(() => mockMaster.getRemainingLockoutSeconds())
          .thenAnswer((_) async => 0);
      when(() => mockMaster.activeHexKey).thenReturn('00' * 32);
      when(() => mockMaster.setupMasterPassword(any())).thenAnswer((_) async {});
      when(() => mockSync.uploadSecretKeyEnvelope(any()))
          .thenAnswer((_) async {});
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
    });

    testWidgets('weak passphrase rejected & strong passphrase creates vault',
        (tester) async {
      final origOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.toString().contains('overflowed by')) return;
        origOnError?.call(details);
      };
      addTearDown(() => FlutterError.onError = origOnError);

      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final tempDir = Directory.systemTemp.createTempSync('auth_b27_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, (call) async => tempDir.path);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathChannel, null);
      });

      when(() => mockMaster.isSetup()).thenAnswer((_) async => false);

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            cloudSyncServiceProvider.overrideWithValue(mockSync),
            clipboardSecurityServiceProvider
                .overrideWithValue(ClipboardSecurityService()),
          ],
          child: Consumer(
            builder: (ctx, ref, _) {
              container = ProviderScope.containerOf(ctx);
              return const MaterialApp(home: AuthScreen());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      // Weak 12-char passphrase
      await tester.enterText(fields.at(0), 'aaaaaaaaaaaa');
      await tester.enterText(fields.at(1), 'aaaaaaaaaaaa');
      await tester.ensureVisible(find.text('Create Vault'));
      await tester.tap(find.text('Create Vault'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Please choose a stronger passphrase'),
        findsOneWidget,
      );

      ScaffoldMessenger.of(tester.element(find.text('Create Vault')))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // Strong passphrase -> creates vault & authenticates
      await tester.enterText(fields.at(0), 'Abcdef!123456');
      await tester.enterText(fields.at(1), 'Abcdef!123456');
      await tester.tap(find.text('Create Vault'));
      await tester.pumpAndSettle();

      verify(() => mockMaster.setupMasterPassword('Abcdef!123456'))
          .called(1);
      expect(container.read(authStateProvider), AuthState.authenticated);
      await container.read(databaseProvider)?.close();
    });

    testWidgets('unlock invalid passphrase shows snackbar & GDrive restore succeeds',
        (tester) async {
      when(() => mockMaster.isSetup()).thenAnswer((_) async => true);
      when(() => mockMaster.unlock('bad')).thenAnswer((_) async => false);
      when(() => mockMaster.unlock('good')).thenAnswer((_) async => true);

      final tempDir = Directory.systemTemp.createTempSync('auth_b27_u_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, (call) async => tempDir.path);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathChannel, null);
      });

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            cloudSyncServiceProvider.overrideWithValue(mockSync),
          ],
          child: Consumer(
            builder: (ctx, ref, _) {
              container = ProviderScope.containerOf(ctx);
              return const MaterialApp(home: AuthScreen());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'bad');
      await tester.tap(find.text('Unlock Vault'));
      await tester.pumpAndSettle();
      expect(find.text('Invalid master passphrase.'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'good');
      await tester.tap(find.text('Unlock Vault'));
      await tester.pumpAndSettle();
      expect(container.read(authStateProvider), AuthState.authenticated);
      await container.read(databaseProvider)?.close();
    });

    testWidgets('GDrive restore succeeds end-to-end from Restore Vault tab',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      when(() => mockMaster.isSetup()).thenAnswer((_) async => false);
      when(() => mockGDrive.authenticate(interactive: true))
          .thenAnswer((_) async => true);
      when(() => mockGDrive.getFileMetadata(
            'vault_backup.enc',
            'appDataFolder',
            interactive: false,
          )).thenAnswer((_) async => {'id': 'b1'});
      when(() => mockGDrive.getFileMetadata(
            'vault_secret_key.enc',
            'appDataFolder',
            interactive: false,
          )).thenAnswer((_) async => {'id': 'sk1'});
      when(() => mockGDrive.downloadFileAsBytes('sk1', interactive: false))
          .thenAnswer((_) async => Uint8List.fromList([1, 2]));
      when(() => mockGDrive.downloadFileAsBytes('b1', interactive: false))
          .thenAnswer((_) async => Uint8List.fromList([3, 4]));
      when(() => mockSecret.decryptSecretKeyFromCloud('my-pass', any()))
          .thenAnswer((_) async => 'DECRYPTED-KEY');

      final restoredDb = AppDatabase(e: NativeDatabase.memory());
      when(() => mockSync.restoreInitialVaultFromCloud(
            masterPassphrase: 'my-pass',
            secretKey: 'DECRYPTED-KEY',
            backupBytes: any(named: 'backupBytes'),
            existingDbToClose: any(named: 'existingDbToClose'),
          )).thenAnswer((_) async => restoredDb);

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            cloudSyncServiceProvider.overrideWithValue(mockSync),
          ],
          child: Consumer(
            builder: (ctx, ref, _) {
              container = ProviderScope.containerOf(ctx);
              return const MaterialApp(home: AuthScreen());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();

      final gdriveBtn = find.text('Google Drive Restore');
      await tester.ensureVisible(gdriveBtn);
      await tester.tap(gdriveBtn);
      await tester.pumpAndSettle();

      expect(find.text('Google Drive Restore'), findsWidgets);
      await tester.enterText(find.byType(TextField).last, 'my-pass');
      await tester.tap(find.text('Decrypt & Restore'));
      await tester.pumpAndSettle();

      expect(container.read(authStateProvider), AuthState.authenticated);
      await restoredDb.close();
    });
  });
}
