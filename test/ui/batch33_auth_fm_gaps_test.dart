import 'dart:io';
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
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/ui/screens/auth_screen.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AuthScreen lockout countdown & biometric unlock', () {
    late MockMasterPasswordService mockMaster;
    late MockSecretKeyService mockSecret;
    late MockBiometricService mockBio;

    setUp(() {
      mockMaster = MockMasterPasswordService();
      mockSecret = MockSecretKeyService();
      mockBio = MockBiometricService();
      when(() => mockMaster.isSetup()).thenAnswer((_) async => true);
      when(() => mockSecret.getSecretKey())
          .thenAnswer((_) async => 'SECRET-123');
    });

    testWidgets('displays lockout countdown and clears after timer expires',
        (tester) async {
      SharedPreferences.setMockInitialValues({'setting_biometrics': false});
      when(() => mockMaster.getRemainingLockoutSeconds())
          .thenAnswer((_) async => 2);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
          ],
          child: const MaterialApp(home: AuthScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.text('Locked out for 2 seconds due to repeated failed attempts.'),
        findsOneWidget,
      );

      await tester.pump(const Duration(seconds: 1));
      expect(
        find.text('Locked out for 1 seconds due to repeated failed attempts.'),
        findsOneWidget,
      );

      await tester.pump(const Duration(seconds: 1));
      expect(
        find.textContaining('Locked out for'),
        findsNothing,
      );
    });

    testWidgets('auto-triggers biometric unlock when enabled', (tester) async {
      SharedPreferences.setMockInitialValues({'setting_biometrics': true});
      when(() => mockMaster.getRemainingLockoutSeconds())
          .thenAnswer((_) async => 0);
      when(() => mockBio.authenticate()).thenAnswer((_) async => true);
      when(() => mockMaster.retrievePasswordForBiometrics())
          .thenAnswer((_) async => 'bio-pass');
      when(() => mockMaster.unlock('bio-pass')).thenAnswer((_) async => true);

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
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

      expect(container.read(authStateProvider), AuthState.authenticated);
      await container.read(databaseProvider)?.close();
    });
  });

  group('FileManagerScreen cloud share options & delete', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('fm_share_');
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
          .thenAnswer((_) async => true);
      when(() => mockGDrive.getStorageSpace()).thenAnswer(
        (_) async => {'total': 1000, 'used': 100, 'available': 900},
      );
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('opens Share Options sheet for Google Drive item',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final cloudItem = FileItem(
        id: 'gd-file-1',
        name: 'report.pdf',
        isDirectory: false,
        size: 1024,
        systemType: FileSystemType.gdrive,
      );
      when(() => mockGDrive.getDirectoryContents('root'))
          .thenAnswer((_) async => [cloudItem]);
      when(() => mockGDrive.shareItems(['gd-file-1']))
          .thenAnswer((_) async => []);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
          child: const MaterialApp(home: FileManagerScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Google Drive tab
      await tester.tap(find.byTooltip('Google Drive'));
      await tester.pumpAndSettle();
      expect(find.text('report.pdf'), findsOneWidget);

      // Open popup menu for report.pdf and tap Share
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();

      expect(find.text('Share Options'), findsOneWidget);
      await tester.tap(find.text('Share Web Link'));
      await tester.pumpAndSettle();

      verify(() => mockGDrive.shareItems(['gd-file-1'])).called(1);
    });
  });
}
