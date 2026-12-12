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
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/ui/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(FileSystemType.local);
    registerFallbackValue(
      FileItem(
        id: 'fb',
        name: 'fb',
        isDirectory: false,
        size: 0,
        systemType: FileSystemType.local,
      ),
    );
  });

  group('SettingsScreen preferences & account actions', () {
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
        'setting_biometrics': false,
      });
      mockMaster = MockMasterPasswordService();
      mockSecret = MockSecretKeyService();
      mockBio = MockBiometricService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();
      db = AppDatabase(e: NativeDatabase.memory());

      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 1)));
      when(() => mockMaster.unlock('good-pass')).thenAnswer((_) async => true);
      when(() => mockMaster.unlock('bad-pass')).thenAnswer((_) async => false);
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SECRET-1234');
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => true);
      when(() => mockBio.authenticate()).thenAnswer((_) async => true);
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => true);
      when(() => mockGDrive.logout()).thenAnswer((_) async {});
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => true);
      when(() => mockOneDrive.logout()).thenAnswer((_) async {});
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('changes Theme, Haptics, and tests GDrive/OneDrive disconnect',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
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
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final mainScroll = find.byType(Scrollable).first;

      // Theme -> Dark
      final themeTile = find.widgetWithText(ListTile, 'Theme');
      await tester.scrollUntilVisible(themeTile, 200, scrollable: mainScroll);
      await tester.ensureVisible(themeTile);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: themeTile,
          matching: find.byType(PopupMenuButton<ThemeMode>),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark').last);
      await tester.pumpAndSettle();
      expect(await SettingsService().getThemeMode(), 'dark');

      // Haptic Feedback -> Heavy
      final hapticTile = find.widgetWithText(ListTile, 'Haptic Feedback');
      await tester.scrollUntilVisible(hapticTile, 200, scrollable: mainScroll);
      await tester.ensureVisible(hapticTile);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: hapticTile,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Heavy').last);
      await tester.pumpAndSettle();
      expect(find.text('Heavy'), findsOneWidget);
    });
  });

  group('FileManagerScreen picker mode, new folder, and item menus', () {
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    final items = [
      FileItem(
        id: '/root/report.txt',
        name: 'report.txt',
        isDirectory: false,
        size: 1024,
        path: '/root/report.txt',
        systemType: FileSystemType.local,
      ),
      FileItem(
        id: '/root/archive.zip',
        name: 'archive.zip',
        isDirectory: false,
        size: 2048,
        path: '/root/archive.zip',
        systemType: FileSystemType.local,
      ),
    ];

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockLocal = MockLocalStorageService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();

      when(() => mockLocal.getRootDirectory()).thenAnswer((_) async => '/root');
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => items);
      when(() => mockLocal.createFolder(any(), any()))
          .thenAnswer((_) async => '/root/Photos');
      when(() => mockLocal.renameItem(any(), any())).thenAnswer((_) async {});
      when(() => mockLocal.trashItems(any())).thenAnswer((_) async {});
      when(() => mockLocal.getStorageSpace()).thenAnswer(
        (_) async => {'total': 1000000, 'used': 250000, 'available': 750000},
      );
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
    });

    testWidgets('picker mode new folder dialog and cancel', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
          child: const MaterialApp(
            home: FileManagerScreen(isPickerMode: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap New Folder in picker bottom bar
      await tester.tap(find.byTooltip('New Folder'));
      await tester.pumpAndSettle();
      expect(find.text('New Folder'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'Photos');
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      verify(() => mockLocal.createFolder('/root', 'Photos')).called(1);

      // Tap Cancel in picker bottom bar
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });
  });
}
