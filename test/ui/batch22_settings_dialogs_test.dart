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
import 'package:one/core/services/settings_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/ui/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SettingsScreen security dialogs & toggles', () {
    late MockMasterPasswordService mockMaster;
    late MockSecretKeyService mockSecret;
    late MockBiometricService mockBio;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;
    late AppDatabase db;

    setUp(() {
      SharedPreferences.setMockInitialValues({
        'setting_theme_mode': 'system',
        'setting_haptic_level': 'light',
        'setting_telemetry_enabled': false,
        'setting_sync_provider': 'none',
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
      db = AppDatabase(e: NativeDatabase.memory());

      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 1)));
      when(() => mockMaster.activePassphrase).thenReturn('good-passphrase-123');
      when(() => mockMaster.unlock('good-passphrase-123'))
          .thenAnswer((_) async => true);
      when(() => mockMaster.unlock('bad')).thenAnswer((_) async => false);
      when(() => mockMaster.storePasswordForBiometrics(any()))
          .thenAnswer((_) async {});
      when(() => mockMaster.clearPasswordForBiometrics())
          .thenAnswer((_) async {});
      when(() => mockMaster.lock()).thenReturn(null);
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'ABCD-1234-EFGH');
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => true);
      when(() => mockBio.authenticate(localizedReason: any(named: 'localizedReason')))
          .thenAnswer((_) async => true);
      when(() => mockBio.authenticate()).thenAnswer((_) async => true);
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
    });

    tearDown(() async {
      await db.close();
    });

    Widget wrapSettings([void Function(ProviderContainer)? onContainer]) {
      return ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          masterPasswordServiceProvider.overrideWithValue(mockMaster),
          secretKeyServiceProvider.overrideWithValue(mockSecret),
          biometricServiceProvider.overrideWithValue(mockBio),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          clipboardSecurityServiceProvider
              .overrideWithValue(ClipboardSecurityService()),
        ],
        child: Consumer(
          builder: (ctx, ref, _) {
            onContainer?.call(ProviderScope.containerOf(ctx));
            return const MaterialApp(home: SettingsScreen());
          },
        ),
      );
    }

    testWidgets('Secret Key reveal, Copy, Master Passphrase validation, and Recover dialog',
        (tester) async {
      await tester.pumpWidget(wrapSettings());
      await tester.pumpAndSettle();

      // 1. Secret Key -> Authentication Required -> wrong pass -> good pass -> Copy -> Done
      await tester.tap(find.text('Secret Key'));
      await tester.pumpAndSettle();
      expect(find.text('Authentication Required'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, 'bad');
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).last, 'good-passphrase-123');
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      expect(find.text('Your Secret Key'), findsOneWidget);
      await tester.tap(find.text('Copy Secret Key'));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // 2. Master Passphrase -> Change Master Passphrase dialog -> Cancel
      await tester.tap(find.text('Master Passphrase'));
      await tester.pumpAndSettle();
      expect(find.text('Change Master Passphrase'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // 3. Recover Previous Data -> opens dialog -> Cancel
      await tester.tap(find.text('Recover Previous Data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('Biometrics toggle, App Lock + Timeout, and Lock Vault',
        (tester) async {
      late ProviderContainer container;
      await tester.pumpWidget(wrapSettings((c) => container = c));
      await tester.pumpAndSettle();

      // Enable & disable Biometric Unlock
      await tester.tap(find.text('Biometric Unlock'));
      await tester.pumpAndSettle();
      expect(await SettingsService().isBiometricsEnabled(), isTrue);

      await tester.tap(find.text('Biometric Unlock'));
      await tester.pumpAndSettle();
      expect(await SettingsService().isBiometricsEnabled(), isFalse);

      // Enable App Lock -> reveals Lock Timeout -> select 1 minute
      await tester.tap(find.text('App Lock'));
      await tester.pumpAndSettle();
      expect(find.text('Lock Timeout'), findsOneWidget);

      final timeoutTile = find.widgetWithText(ListTile, 'Lock Timeout');
      await tester.tap(
        find.descendant(
          of: timeoutTile,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 seconds').last);
      await tester.pumpAndSettle();
      expect(await SettingsService().getAppLockTimeout(), '30sec');

      await tester.tap(
        find.descendant(
          of: timeoutTile,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 minute').last);
      await tester.pumpAndSettle();
      expect(await SettingsService().getAppLockTimeout(), '1min');

      // Tap Lock Vault -> locks & sets unauthenticated
      await tester.tap(find.text('Lock Vault'));
      await tester.pumpAndSettle();
      expect(container.read(authStateProvider), AuthState.unauthenticated);
      verify(() => mockMaster.lock()).called(1);
    });
  });
}
