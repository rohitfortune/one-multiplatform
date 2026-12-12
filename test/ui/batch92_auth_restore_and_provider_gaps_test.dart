import 'dart:async';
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
import 'package:one/core/services/biometric_service.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/ui/screens/auth_screen.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockLocalStorageService extends Mock implements LocalStorageService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 92: AuthScreen _isRestoring & FileManagerNotifier gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap92_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'AuthScreen shows _isRestoring loading view during Google Drive restore',
      (tester) async {
        final mockMaster = MockMasterPasswordService();
        final mockBio = MockBiometricService();
        final mockGDrive = MockGDriveService();
        final authCompleter = Completer<bool>();

        when(() => mockMaster.isSetup()).thenAnswer((_) async => false);
        when(() => mockMaster.getRemainingLockoutSeconds())
            .thenAnswer((_) async => 0);
        when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.authenticate(interactive: true))
            .thenAnswer((_) => authCompleter.future);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              biometricServiceProvider.overrideWithValue(mockBio),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
            ],
            child: const MaterialApp(home: AuthScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to Restore tab
        final restoreTab = find.text('Restore');
        expect(restoreTab, findsOneWidget);
        await tester.tap(restoreTab);
        await tester.pumpAndSettle();

        // Tap Restore from Google Drive
        final gdriveBtn = find.textContaining('Google Drive');
        expect(gdriveBtn, findsOneWidget);
        await tester.tap(gdriveBtn);
        await tester.pump();

        // _isRestoring is true while authCompleter is pending
        expect(find.text('Decrypting & restoring vault...'), findsOneWidget);

        authCompleter.complete(false);
        await tester.pumpAndSettle();
      },
    );

    test('FileManagerNotifier loadLocalRoot error sets error state', () async {
      final mockLocal = MockLocalStorageService();
      final mockGDrive = MockGDriveService();
      final mockOneDrive = MockOneDriveService();
      when(() => mockLocal.getRootDirectory())
          .thenThrow(Exception('root failed'));

      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(mockLocal),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
        ],
      );
      addTearDown(container.dispose);

      container.read(fileManagerProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final localState = container
          .read(fileManagerProvider)
          .tabStates[FileManagerTab.local]!;
      expect(localState.items.hasError, isTrue);
    });
  });
}
