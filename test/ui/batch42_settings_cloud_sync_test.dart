import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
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
import 'package:one/ui/screens/settings_screen.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SettingsScreen cloud connect, switch, and disconnect', () {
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
      db = AppDatabase(e: NativeDatabase.memory());

      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 1)));
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SECRET');
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('connects GDrive & OneDrive, switches account, and disconnects',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(
        () => mockGDrive.authenticate(
          interactive: any(named: 'interactive'),
          isRetry: any(named: 'isRetry'),
          screenName: any(named: 'screenName'),
        ),
      ).thenAnswer((_) async => true);
      when(() => mockOneDrive.authenticate(interactive: any(named: 'interactive')))
          .thenAnswer((_) async => true);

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

      // Tap Connect for Google Drive and OneDrive
      final connectBtns = find.text('Connect');
      expect(connectBtns, findsNWidgets(2));
      await tester.tap(connectBtns.first);
      await tester.pumpAndSettle();
      await tester.tap(connectBtns.last);
      await tester.pumpAndSettle();

      verify(
        () => mockGDrive.authenticate(
          interactive: true,
          isRetry: any(named: 'isRetry'),
          screenName: any(named: 'screenName'),
        ),
      ).called(1);
      verify(() => mockOneDrive.authenticate(interactive: true)).called(1);

      // Now mount with both logged in -> test Switch Account & Disconnect
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => true);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => true);
      when(() => mockGDrive.logout()).thenAnswer((_) async {});
      when(() => mockOneDrive.logout()).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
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

      final accountBtns = find.text('Account');
      expect(accountBtns, findsNWidgets(2));

      // GDrive Switch Account -> Disconnect
      await tester.tap(accountBtns.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Switch Account'));
      await tester.pumpAndSettle();

      await tester.tap(accountBtns.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();

      // OneDrive Switch Account -> Disconnect
      await tester.tap(accountBtns.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Switch Account'));
      await tester.pumpAndSettle();

      await tester.tap(accountBtns.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();

      verify(() => mockGDrive.logout()).called(greaterThanOrEqualTo(1));
      verify(() => mockOneDrive.logout()).called(greaterThanOrEqualTo(1));
    });
  });
}
