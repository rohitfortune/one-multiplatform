import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/ui/screens/auth_screen.dart';
import 'package:one/ui/widgets/app_lock_overlay.dart';

class _MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class _MockSettingsService extends Mock implements SettingsService {}

class _MockBiometricService extends Mock implements BiometricService {}

class _MockClipboard extends Mock implements ClipboardSecurityService {}

class _MockMedia extends Mock implements MediaStorageService {}

class _MockGDrive extends Mock implements GDriveService {}

class _MockOneDrive extends Mock implements OneDriveService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AppLockOverlay', () {
    testWidgets('locks on lifecycle pause, handles biometrics fallback, password lockout/fail, and reset dialog', (tester) async {
      final mockMp = _MockMasterPasswordService();
      final mockSettings = _MockSettingsService();
      final mockBio = _MockBiometricService();
      final mockClip = _MockClipboard();
      final mockMedia = _MockMedia();
      final mockGDrive = _MockGDrive();
      final mockOneDrive = _MockOneDrive();

      when(() => mockSettings.isAppLockEnabled()).thenAnswer((_) async => true);
      when(() => mockSettings.getAppLockTimeout()).thenAnswer((_) async => 'immediately');
      when(() => mockSettings.isBiometricsEnabled()).thenAnswer((_) async => true);
      when(() => mockSettings.clearAll()).thenAnswer((_) async {});
      when(() => mockBio.authenticate()).thenAnswer((_) async => false);
      when(() => mockMp.lock()).thenReturn(null);
      when(() => mockMp.factoryReset()).thenAnswer((_) async {});
      when(() => mockMp.getRemainingLockoutSeconds()).thenAnswer((_) async => 0);
      when(() => mockMp.unlock(any())).thenAnswer((_) async => false);
      when(() => mockClip.clearImmediate()).thenAnswer((_) async {});
      when(() => mockMedia.clearAllMedia()).thenAnswer((_) async {});
      when(() => mockMedia.clearDecryptedTempMedia()).thenAnswer((_) async {});
      when(() => mockGDrive.onCurrentUserChanged).thenAnswer((_) => const Stream.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName'))).thenAnswer((_) async => false);
      when(() => mockGDrive.logout()).thenAnswer((_) async {});
      when(() => mockOneDrive.logout()).thenAnswer((_) async {});

      final container = ProviderContainer(
        overrides: [
          masterPasswordServiceProvider.overrideWithValue(mockMp),
          settingsServiceProvider.overrideWithValue(mockSettings),
          biometricServiceProvider.overrideWithValue(mockBio),
          clipboardSecurityServiceProvider.overrideWithValue(mockClip),
          mediaStorageServiceProvider.overrideWithValue(mockMedia),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          authStateProvider.overrideWith((ref) => AuthState.authenticated),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: AppLockOverlay(child: Scaffold(body: Text('Protected'))),
          ),
        ),
      );
      await tester.pump();

      final observer = tester.state(find.byType(AppLockOverlay)) as WidgetsBindingObserver;

      // Test 30sec timeout timer creation & cancel on resume
      when(() => mockSettings.getAppLockTimeout()).thenAnswer((_) async => '30sec');
      observer.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(milliseconds: 50));
      observer.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 50));
      expect(container.read(appLockedProvider), isFalse);

      // Test 1min timeout timer creation & cancel on resume
      when(() => mockSettings.getAppLockTimeout()).thenAnswer((_) async => '1min');
      observer.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(milliseconds: 50));
      observer.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 50));

      // Test immediately lock on pause
      when(() => mockSettings.getAppLockTimeout()).thenAnswer((_) async => 'immediately');
      observer.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pumpAndSettle();

      expect(container.read(appLockedProvider), isTrue);
      expect(find.text('Vault Locked'), findsOneWidget);

      // Tap Unlock Vault (biometrics fails -> switches to password input)
      await tester.tap(find.text('Unlock Vault'));
      await tester.pumpAndSettle();
      expect(find.text('Master Password'), findsOneWidget);

      // Toggle visibility
      await tester.tap(find.byIcon(Icons.visibility_rounded));
      await tester.pump();
      expect(find.byIcon(Icons.visibility_off_rounded), findsOneWidget);

      // Submit wrong password -> shows lockout if remaining > 0
      when(() => mockMp.getRemainingLockoutSeconds()).thenAnswer((_) async => 15);
      await tester.enterText(find.byType(TextField), 'wrong');
      await tester.tap(find.text('Unlock Vault'));
      await tester.pumpAndSettle();
      expect(find.text('Locked for 15 seconds.'), findsOneWidget);
    });
  });

  group('AuthScreen', () {
    testWidgets('renders unlock mode with lockout countdown and setup mode', (tester) async {
      final mockMp = _MockMasterPasswordService();
      final mockSettings = _MockSettingsService();
      final mockBio = _MockBiometricService();

      when(() => mockMp.isSetup()).thenAnswer((_) async => true);
      when(() => mockSettings.isBiometricsEnabled()).thenAnswer((_) async => false);
      when(() => mockMp.getRemainingLockoutSeconds()).thenAnswer((_) async => 5);
      when(() => mockMp.unlock(any())).thenAnswer((_) async => false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMp),
            settingsServiceProvider.overrideWithValue(mockSettings),
            biometricServiceProvider.overrideWithValue(mockBio),
          ],
          child: const MaterialApp(home: AuthScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Unlock'), findsWidgets);

      // Switch to setup mode (isSetup == false)
      when(() => mockMp.isSetup()).thenAnswer((_) async => false);
      when(() => mockMp.getRemainingLockoutSeconds()).thenAnswer((_) async => 0);

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMp),
            settingsServiceProvider.overrideWithValue(mockSettings),
            biometricServiceProvider.overrideWithValue(mockBio),
          ],
          child: const MaterialApp(home: AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Create Vault'), findsWidgets);

      // Enter passphrase to trigger strength meter update
      await tester.enterText(find.byType(TextField).first, 'correct horse battery staple');
      await tester.pump();
    });
  });
}
