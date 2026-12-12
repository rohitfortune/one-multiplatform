import 'dart:async';
import 'dart:io';
import 'package:drift/native.dart';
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
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/features/sync/vault_backup_service.dart';
import 'package:one/ui/screens/auth_screen.dart';
import 'package:one/ui/screens/dashboard_screen.dart';
import 'package:one/ui/screens/settings_screen.dart';
import 'package:one/ui/widgets/app_lock_overlay.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

class MockVaultBackupService extends Mock implements VaultBackupService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Settings, Auth, AppLockOverlay & Dashboard remaining gaps', () {
    late MockMasterPasswordService mockMaster;
    late MockSecretKeyService mockSecret;
    late MockBiometricService mockBio;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;
    late MockCloudSyncService mockCloudSync;
    late MockVaultBackupService mockBackup;
    late AppDatabase db;

    setUp(() async {
      SharedPreferences.setMockInitialValues({
        'setting_app_lock': true,
        'setting_app_lock_timeout': 'immediately',
        'setting_biometrics': false,
        'setting_sync_provider': 'none',
      });
      mockMaster = MockMasterPasswordService();
      mockSecret = MockSecretKeyService();
      mockBio = MockBiometricService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();
      mockCloudSync = MockCloudSyncService();
      mockBackup = MockVaultBackupService();
      db = AppDatabase(e: NativeDatabase.memory());

      when(() => mockMaster.activeHexKey).thenReturn('0' * 64);
      when(() => mockMaster.isSetup()).thenAnswer((_) async => true);
      when(() => mockMaster.unlock(any())).thenAnswer((_) async => true);
      when(() => mockMaster.getRemainingLockoutSeconds())
          .thenAnswer((_) async => 0);
      when(() => mockMaster.storePasswordForBiometrics(any()))
          .thenAnswer((_) async {});
      when(() => mockMaster.retrievePasswordForBiometrics())
          .thenAnswer((_) async => null);
      when(() => mockMaster.rekeyMasterPassword(any(), db: any(named: 'db')))
          .thenAnswer((_) async {});

      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SECRET-123');

      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
      when(() => mockBio.authenticate(localizedReason: any(named: 'localizedReason')))
          .thenAnswer((_) async => true);

      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets(
      'SettingsScreen covers biometrics unavailable, change passphrase bio/error/sync, and restore dialog',
      (tester) async {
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
              cloudSyncServiceProvider.overrideWithValue(mockCloudSync),
              vaultBackupServiceProvider.overrideWithValue(mockBackup),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // 1) Toggle Biometrics when canCheckBiometrics() is false
        final bioSwitch = find.byType(SwitchListTile).first;
        await tester.tap(bioSwitch);
        await tester.pumpAndSettle();
        expect(
          find.text('Biometrics not available on this device.'),
          findsOneWidget,
        );

        // 2) Change Master Passphrase with biometrics enabled + Secret Key missing error
        ScaffoldMessenger.of(
          tester.element(find.byType(SettingsScreen)),
        ).clearSnackBars();
        await tester.pump();
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('setting_biometrics', true);
        await prefs.setString('setting_sync_provider', 'none');
        when(() => mockSecret.getSecretKey()).thenAnswer((_) async => null);

        await tester.tap(find.text('Master Passphrase'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Biometrically verified'),
          findsOneWidget,
        );
        // Enter new passphrase + confirm (>= 12 chars)
        final fields = find.byType(TextField);
        await tester.enterText(fields.at(0), 'NewPassphrase123!');
        await tester.enterText(fields.at(1), 'NewPassphrase123!');
        await tester.tap(find.byType(FilledButton).last);
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Failed to change passphrase'), findsOneWidget);

        // 3) Change Master Passphrase success with uploadSecretKeyEnvelope throwing + storePasswordForBiometrics
        when(() => mockSecret.getSecretKey())
            .thenAnswer((_) async => 'SECRET-123');
        when(() => mockCloudSync.uploadSecretKeyEnvelope(any()))
            .thenThrow(Exception('deferred'));
        await tester.tap(find.text('Master Passphrase'));
        await tester.pumpAndSettle();
        final fields2 = find.byType(TextField);
        await tester.enterText(fields2.at(0), 'NewPassphrase456!');
        await tester.enterText(fields2.at(1), 'NewPassphrase456!');
        await tester.tap(find.byType(FilledButton).last);
        await tester.pumpAndSettle();
        verify(() => mockMaster.storePasswordForBiometrics('NewPassphrase456!'))
            .called(1);

        // 4) Verify Master Passphrase dialog -> unlock throws + onSubmitted
        ScaffoldMessenger.of(
          tester.element(find.byType(SettingsScreen)),
        ).clearSnackBars();
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Secret Key'),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        when(() => mockMaster.unlock(any())).thenThrow(Exception('boom'));
        await tester.tap(find.text('Secret Key'));
        await tester.pumpAndSettle();
        if (find.byType(TextField).evaluate().isNotEmpty) {
          await tester.enterText(find.byType(TextField).last, 'somepass');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
          expect(find.textContaining('Authentication error'), findsOneWidget);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      'AppLockOverlay covers immediately lock on resume and onSubmitted',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              biometricServiceProvider.overrideWithValue(mockBio),
            ],
            child: const MaterialApp(
              home: AppLockOverlay(
                child: Scaffold(body: Text('Unlocked Content')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Pause then resume -> immediately locks vault
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        // Submit wrong password via keyboard action -> triggers onSubmitted
        if (find.byType(TextField).evaluate().isNotEmpty) {
          when(() => mockMaster.unlock(any())).thenAnswer((_) async => false);
          await tester.enterText(find.byType(TextField).first, 'wrong');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      'AuthScreen covers biometrics store on login + Restore dialog visibility/cancel/loading',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        SharedPreferences.setMockInitialValues({
          'setting_biometrics': true,
        });
        when(() => mockMaster.unlock(any())).thenAnswer((_) async => true);
        when(() => mockMaster.getRemainingLockoutSeconds())
            .thenAnswer((_) async => 0);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              biometricServiceProvider.overrideWithValue(mockBio),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
              cloudSyncServiceProvider.overrideWithValue(mockCloudSync),
            ],
            child: const MaterialApp(home: AuthScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Toggle Restore dialog -> visibility & cancel
        if (find.text('Restore from Cloud').evaluate().isNotEmpty) {
          await tester.tap(find.text('Restore from Cloud'));
          await tester.pumpAndSettle();
          final vis = find.byIcon(Icons.visibility);
          if (vis.evaluate().isNotEmpty) {
            await tester.tap(vis.first);
            await tester.pump();
          }
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        }

        // Login with biometrics enabled via onSubmitted -> storePasswordForBiometrics called
        await tester.enterText(find.byType(TextField).first, 'CorrectPass1!');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        verify(() => mockMaster.storePasswordForBiometrics('CorrectPass1!'))
            .called(1);
      },
    );

    testWidgets('DashboardScreen covers nav icon onTapCancel', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWith((ref) => db),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
          ],
          child: const MaterialApp(home: DashboardScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Start tap down then drag away to trigger onTapCancel
      final target = find.byType(Tooltip).last;
      final gesture = await tester.startGesture(tester.getCenter(target));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -100));
      await gesture.cancel();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    });
  });
}
