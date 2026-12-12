import 'dart:io';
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
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/scanned_card_data.dart';
import 'package:one/features/cards/presentation/card_editor_screen.dart';
import 'package:one/features/cards/services/nfc_card_reader_service.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/ui/screens/auth_screen.dart';
import 'package:one/ui/screens/dashboard_screen.dart';

class MockCardsRepository extends Mock implements CardsRepository {}

class MockNfcCardReaderService extends Mock implements NfcCardReaderService {}

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockSettingsService extends Mock implements SettingsService {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockClipboardSecurityService extends Mock
    implements ClipboardSecurityService {}

class FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<void> clearAllOfflineFiles() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CardEditorScreen NFC scan, PIN visibility & card number cap', () {
    late MockCardsRepository mockRepo;
    late MockNfcCardReaderService mockNfc;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockRepo = MockCardsRepository();
      mockNfc = MockNfcCardReaderService();
      when(() => mockRepo.getAllCards()).thenAnswer((_) async => []);
      when(() => mockNfc.isPlatformSupported).thenReturn(true);
      when(() => mockNfc.stopReading()).thenAnswer((_) async {});
      when(() => mockNfc.readCard()).thenAnswer(
        (_) async => const ScannedCardData(
          cardNumber: '4111222233334444',
          expiryDate: '12/30',
          cardholderName: 'Bob Builder',
          cardType: 'Visa',
        ),
      );
    });

    testWidgets(
        'scans card via NFC, toggles PIN visibility, and caps card number at 19 digits',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardsRepositoryProvider.overrideWithValue(mockRepo),
            nfcCardReaderServiceProvider.overrideWithValue(mockNfc),
          ],
          child: const MaterialApp(home: CardEditorScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Tap NFC scan icon in AppBar
      await tester.tap(find.byIcon(Icons.nfc_rounded).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();

      // Fields should be populated from NFC scan
      expect(find.text('Visa Card'), findsOneWidget);
      expect(find.text('Bob Builder'), findsOneWidget);

      // 2. Toggle PIN visibility
      final pinVisIcon = find.byIcon(Icons.visibility_rounded).last;
      await tester.ensureVisible(pinVisIcon);
      await tester.tap(pinVisIcon);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.visibility_off_rounded), findsWidgets);

      // 3. Enter >19 digits in Card Number field to hit _CardNumberFormatter cap
      final cardNumberField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Card Number',
      );
      await tester.ensureVisible(cardNumberField);
      await tester.enterText(cardNumberField, '411122223333444455556666');
      await tester.pumpAndSettle();
      expect(find.text('4111 2222 3333 4444 555'), findsOneWidget);
    });
  });

  group('DashboardScreen & ModernBottomBar gaps', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('dash_gap52_');
      mockLocal = MockLocalStorageService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();

      when(() => mockLocal.getRootDirectory())
          .thenAnswer((_) async => tempDir.path);
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => []);
      when(() => mockLocal.getStorageSpace()).thenAnswer(
        (_) async => {'total': 1000, 'used': 200, 'available': 800},
      );
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
        'ModernBottomBar handles 4 items + onSettingsTap, out-of-bounds index, and tapCancel',
        (tester) async {
      int tappedIndex = -1;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: const SizedBox(),
            bottomNavigationBar: ModernBottomBar(
              currentIndex: 99, // out of bounds -> fallback primary color
              onTap: (i) => tappedIndex = i,
              onSettingsTap: () => tappedIndex = 4,
              items: const [
                BottomBarItem(
                  icon: Icons.folder_outlined,
                  label: 'Files',
                  accentColor: Colors.teal,
                ),
                BottomBarItem(
                  icon: Icons.lock_outline,
                  label: 'Passwords',
                  accentColor: Colors.blue,
                ),
                BottomBarItem(
                  icon: Icons.credit_card_outlined,
                  label: 'Cards',
                  accentColor: Colors.orange,
                ),
                BottomBarItem(
                  icon: Icons.note_outlined,
                  label: 'Notes',
                  accentColor: Colors.amber,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);

      // Tap Settings added via onSettingsTap
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(tappedIndex, 4);

      // Start gesture and cancel on Files item to hit onTapCancel
      final center = tester.getCenter(find.text('Files'));
      final gesture = await tester.startGesture(center);
      await tester.pump();
      await gesture.cancel();
      await tester.pumpAndSettle();
    });

    testWidgets('DashboardScreen switches to Settings tab from Files',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
          child: const MaterialApp(home: DashboardScreen(initialIndex: 0)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      final stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
      expect(stack.index, 4);
    });
  });

  group('AuthScreen remaining gaps', () {
    late MockMasterPasswordService mockMaster;
    late MockSecretKeyService mockSecret;
    late MockBiometricService mockBio;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;
    late MockSettingsService mockSettings;
    late MockMediaStorageService mockMedia;
    late MockClipboardSecurityService mockClip;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => throw PlatformException(code: 'unavailable'),
      );
      mockMaster = MockMasterPasswordService();
      mockSecret = MockSecretKeyService();
      mockBio = MockBiometricService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();
      mockSettings = MockSettingsService();
      mockMedia = MockMediaStorageService();
      mockClip = MockClipboardSecurityService();

      when(() => mockMaster.getRemainingLockoutSeconds())
          .thenAnswer((_) async => 0);
      when(() => mockMaster.factoryReset()).thenAnswer((_) async {});
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => true);
      when(() => mockSettings.isBiometricsEnabled())
          .thenAnswer((_) async => true);
      when(() => mockSettings.clearAll()).thenAnswer((_) async {});
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockGDrive.logout()).thenAnswer((_) async {});
      when(() => mockOneDrive.logout()).thenAnswer((_) async {});
      when(() => mockMedia.clearAllMedia()).thenAnswer((_) async {});
      when(() => mockMedia.clearDecryptedTempMedia()).thenAnswer((_) async {});
      when(() => mockClip.clearImmediate()).thenAnswer((_) async {});
    });

    testWidgets(
        'biometric unlock credential failure, visibility toggle, and reset vault confirm',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      when(() => mockMaster.isSetup()).thenAnswer((_) async => true);
      when(() => mockBio.authenticate()).thenAnswer((_) async => true);
      when(() => mockMaster.retrievePasswordForBiometrics())
          .thenAnswer((_) async => 'stored_pwd');
      when(() => mockMaster.unlock('stored_pwd'))
          .thenAnswer((_) async => false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            settingsServiceProvider.overrideWithValue(mockSettings),
            mediaStorageServiceProvider.overrideWithValue(mockMedia),
            clipboardSecurityServiceProvider.overrideWithValue(mockClip),
            offlineFilesProvider.overrideWith(
              (ref) => FakeOfflineFilesNotifier(null, ref),
            ),
          ],
          child: const MaterialApp(home: AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Biometric failed snackbar should appear from auto-trigger
      expect(
        find.text(
          'Biometric credential verification failed. Please enter your Master Passphrase.',
        ),
        findsOneWidget,
      );

      // Toggle passphrase visibility in unlock view
      await tester.tap(find.byIcon(Icons.visibility_rounded));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.visibility_off_rounded), findsOneWidget);

      // Reset Vault -> Confirm Reset
      await tester.tap(find.byTooltip('Reset Vault'));
      await tester.pumpAndSettle();
      expect(find.text('Reset Vault?'), findsOneWidget);
      await tester.tap(find.text('Reset'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Reset Vault?'), findsNothing);
      verify(() => mockMedia.clearAllMedia()).called(1);
      verify(() => mockClip.clearImmediate()).called(1);
      verify(() => mockMaster.factoryReset()).called(1);
      expect(find.text('Create New'), findsOneWidget);

      // Toggle visibility in setup view
      await tester.tap(find.byIcon(Icons.visibility_off_rounded).first);
      await tester.pumpAndSettle();
    });

    testWidgets(
        'Google Drive restore handles auth=false, null metadata, and error exception',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      when(() => mockMaster.isSetup()).thenAnswer((_) async => false);
      when(() => mockSettings.isBiometricsEnabled())
          .thenAnswer((_) async => false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            settingsServiceProvider.overrideWithValue(mockSettings),
            mediaStorageServiceProvider.overrideWithValue(mockMedia),
            clipboardSecurityServiceProvider.overrideWithValue(mockClip),
            offlineFilesProvider.overrideWith(
              (ref) => FakeOfflineFilesNotifier(null, ref),
            ),
          ],
          child: const MaterialApp(home: AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();

      // 1. authenticate returns false
      when(() => mockGDrive.authenticate(interactive: true))
          .thenAnswer((_) async => false);
      await tester.tap(find.text('Restore from appDataFolder backup'));
      await tester.pumpAndSettle();

      // 2. authenticate returns true, getFileMetadata returns null
      when(() => mockGDrive.authenticate(interactive: true))
          .thenAnswer((_) async => true);
      when(
        () => mockGDrive.getFileMetadata(
          'vault_backup.enc',
          'appDataFolder',
          interactive: false,
        ),
      ).thenAnswer((_) async => null);
      await tester.tap(find.text('Restore from appDataFolder backup'));
      await tester.pumpAndSettle();
      expect(
        find.text('No vault backup found in Google Drive appDataFolder.'),
        findsOneWidget,
      );
      ScaffoldMessenger.of(tester.element(find.byType(AuthScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // 3. authenticate throws non-canceled exception
      when(() => mockGDrive.authenticate(interactive: true))
          .thenThrow(Exception('network timeout'));
      await tester.tap(find.text('Restore from appDataFolder backup'));
      await tester.pumpAndSettle();
      expect(
        find.text('Google Drive error: network timeout'),
        findsOneWidget,
      );

      // 4. metadata present -> open dialog -> Cancel
      when(() => mockGDrive.authenticate(interactive: true))
          .thenAnswer((_) async => true);
      when(
        () => mockGDrive.getFileMetadata(
          'vault_backup.enc',
          'appDataFolder',
          interactive: false,
        ),
      ).thenAnswer((_) async => {'id': 'bk1'});
      await tester.tap(find.text('Restore from appDataFolder backup'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });
  });
}
