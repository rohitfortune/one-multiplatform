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
        id: 'fallback',
        name: 'fallback',
        isDirectory: false,
        size: 0,
        systemType: FileSystemType.local,
      ),
    );
  });

  group('SettingsScreen deep UI interactions', () {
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
      when(() => mockMaster.factoryReset()).thenAnswer((_) async {});
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'ABCD-EFGH');
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockGDrive.authenticate(
            interactive: any(named: 'interactive'),
            screenName: any(named: 'screenName'),
          )).thenAnswer((_) async => false);
      when(() => mockGDrive.logout()).thenAnswer((_) async {});
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(() => mockOneDrive.authenticate(interactive: any(named: 'interactive')))
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.logout()).thenAnswer((_) async {});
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
          clipboardSecurityServiceProvider
              .overrideWithValue(ClipboardSecurityService()),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      );
    }

    testWidgets('toggles, popup menus, sync, and reset vault dialog',
        (tester) async {
      await tester.pumpWidget(wrapSettings());
      await tester.pumpAndSettle();

      // Switch Sync Provider to Google Drive
      final mainScroll = find.byType(Scrollable).first;
      final syncTile = find.widgetWithText(ListTile, 'Sync Provider');
      await tester.scrollUntilVisible(syncTile, 200, scrollable: mainScroll);
      await tester.ensureVisible(syncTile);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: syncTile,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Google Drive').last);
      await tester.pumpAndSettle();
      expect(await SettingsService().getSyncProvider(), 'gdrive');

      // Toggle Auto Sync on (triggers verification & failure dialog since mockGDrive not logged in)
      await tester.scrollUntilVisible(find.text('Auto Sync'), 200, scrollable: mainScroll);
      await tester.tap(find.text('Auto Sync'));
      await tester.pumpAndSettle();
      if (find.text('OK').evaluate().isNotEmpty) {
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      }

      // Tap Sync Now
      await tester.scrollUntilVisible(find.text('Sync Now'), 200, scrollable: mainScroll);
      await tester.tap(find.text('Sync Now'));
      await tester.pumpAndSettle();

      // Toggle Crash Diagnostics
      await tester.scrollUntilVisible(find.text('Crash Diagnostics'), 200, scrollable: mainScroll);
      await tester.tap(find.text('Crash Diagnostics'));
      await tester.pumpAndSettle();
      expect(await SettingsService().isTelemetryEnabled(), isTrue);

      // Reset Vault -> Cancel
      await tester.scrollUntilVisible(find.text('Reset Vault'), 200, scrollable: mainScroll);
      await tester.tap(find.text('Reset Vault'));
      await tester.pumpAndSettle();
      expect(find.text('Reset Vault?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });
  });

  group('FileManagerScreen deep UI interactions', () {
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    final rootItems = [
      FileItem(
        id: '/root/Docs',
        name: 'Docs',
        isDirectory: true,
        size: 0,
        path: '/root/Docs',
        systemType: FileSystemType.local,
      ),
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
          .thenAnswer((_) async => rootItems);
      when(() => mockLocal.createFolder(any(), any()))
          .thenAnswer((_) async => '/root/NewFolder');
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

    Widget wrapFileManager() {
      return ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWithValue(mockLocal),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
        ],
        child: const MaterialApp(home: FileManagerScreen()),
      );
    }

    testWidgets('search and selection mode interactions', (tester) async {
      await tester.pumpWidget(wrapFileManager());
      await tester.pumpAndSettle();

      expect(find.text('Docs'), findsOneWidget);
      expect(find.text('report.txt'), findsOneWidget);
      expect(find.text('archive.zip'), findsOneWidget);

      // Search filters list
      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, 'report');
      await tester.pumpAndSettle();
      expect(find.text('report.txt'), findsOneWidget);
      expect(find.text('Docs'), findsNothing);

      await tester.enterText(searchField, '');
      await tester.pumpAndSettle();
      expect(find.text('Docs'), findsOneWidget);

      // Long press to enter selection mode & clear selection
      await tester.longPress(find.text('report.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();

      // Open Docs directory
      await tester.tap(find.text('Docs'));
      await tester.pumpAndSettle();
      verify(() => mockLocal.getDirectoryContents('/root/Docs')).called(1);
    });
  });
}
