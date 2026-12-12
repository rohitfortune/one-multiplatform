import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/ui/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(AppDatabase(e: NativeDatabase.memory()));
  });

  group('SettingsScreen change passphrase & sync error dialogs', () {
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
      });
      mockMaster = MockMasterPasswordService();
      mockSecret = MockSecretKeyService();
      mockBio = MockBiometricService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();
      mockSync = MockCloudSyncService();
      db = AppDatabase(e: NativeDatabase.memory());

      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 1)));
      when(() => mockMaster.unlock('old-good-pass')).thenAnswer((_) async => true);
      when(() => mockMaster.unlock('wrong-pass')).thenAnswer((_) async => false);
      when(() => mockMaster.rekeyMasterPassword(any(), db: any(named: 'db')))
          .thenAnswer((_) async {});
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SECRET-KEY');
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => true);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(() => mockSync.uploadSecretKeyEnvelope(any()))
          .thenAnswer((_) async {});
      when(() => mockSync.sync(
            onBeforeRestore: any(named: 'onBeforeRestore'),
            isDatabaseEmpty: any(named: 'isDatabaseEmpty'),
            interactive: any(named: 'interactive'),
          )).thenAnswer((_) async {});
    });

    tearDown(() async {
      await db.close();
    });

    Widget wrapSettings() {
      return ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          masterPasswordServiceProvider.overrideWithValue(mockMaster),
          secretKeyServiceProvider.overrideWithValue(mockSecret),
          biometricServiceProvider.overrideWithValue(mockBio),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          cloudSyncServiceProvider.overrideWithValue(mockSync),
          clipboardSecurityServiceProvider
              .overrideWithValue(ClipboardSecurityService()),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      );
    }

    testWidgets('Change Master Passphrase validation, Diceware, and rekey',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(wrapSettings());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Master Passphrase'));
      await tester.pumpAndSettle();
      expect(find.text('Change Master Passphrase'), findsOneWidget);

      // 1. Empty old password
      await tester.tap(find.text('Update Passphrase'));
      await tester.pumpAndSettle();
      expect(find.text('Please enter your current passphrase.'), findsOneWidget);

      // 2. Wrong old password
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'wrong-pass');
      await tester.tap(find.text('Update Passphrase'));
      await tester.pumpAndSettle();
      expect(find.text('Current passphrase incorrect.'), findsOneWidget);

      // 3. Valid old + short new
      await tester.enterText(fields.at(0), 'old-good-pass');
      await tester.enterText(fields.at(1), 'short');
      await tester.tap(find.text('Update Passphrase'));
      await tester.pumpAndSettle();
      expect(
        find.text('New passphrase must be at least 12 characters.'),
        findsOneWidget,
      );

      // 4. Generate Diceware & submit
      await tester.tap(find.text('Generate Diceware'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Update Passphrase'));
      await tester.pumpAndSettle();

      verify(() => mockMaster.rekeyMasterPassword(any(), db: db)).called(1);
    });

    testWidgets('Sync conflict, passphrase mismatch, and auto-sync failed dialogs',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(wrapSettings());
      await tester.pumpAndSettle();

      final mainScroll = find.byType(Scrollable).first;

      // 1. Sync conflict dialog
      when(() => mockSync.sync(
            onBeforeRestore: any(named: 'onBeforeRestore'),
            isDatabaseEmpty: any(named: 'isDatabaseEmpty'),
            interactive: any(named: 'interactive'),
          )).thenThrow(Exception('Sync conflict detected'));

      await tester.scrollUntilVisible(find.text('Sync Now'), 200, scrollable: mainScroll);
      await tester.ensureVisible(find.text('Sync Now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sync Now'));
      await tester.pumpAndSettle();
      expect(find.text('Sync Conflict Detected'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Clear SnackBar before next tap
      ScaffoldMessenger.of(tester.element(find.text('Sync Now'))).clearSnackBars();
      await tester.pumpAndSettle();

      // 2. Passphrase mismatch dialog
      when(() => mockSync.sync(
            onBeforeRestore: any(named: 'onBeforeRestore'),
            isDatabaseEmpty: any(named: 'isDatabaseEmpty'),
            interactive: any(named: 'interactive'),
          )).thenThrow(Exception('Master password does not match'));

      await tester.tap(find.text('Sync Now'));
      await tester.pumpAndSettle();
      expect(find.text('Passphrase Mismatch'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      ScaffoldMessenger.of(tester.element(find.text('Auto Sync'))).clearSnackBars();
      await tester.pumpAndSettle();

      // 3. Auto Sync failed dialog with mismatch -> Dismiss
      await tester.ensureVisible(find.text('Auto Sync'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auto Sync'));
      await tester.pumpAndSettle();
      expect(find.text('Auto Sync Disabled'), findsOneWidget);
      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();
    });
  });
}
