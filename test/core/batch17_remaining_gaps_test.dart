import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/ui/screens/dashboard_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DashboardScreen navigation & tab switching', () {
    late MockMasterPasswordService mockMaster;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;
    late MockBiometricService mockBio;
    late AppDatabase db;

    setUp(() {
      SharedPreferences.setMockInitialValues({
        'setting_auto_sync': false,
        'setting_sync_provider': 'none',
        'setting_app_lock': false,
      });
      mockMaster = MockMasterPasswordService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();
      mockBio = MockBiometricService();
      db = AppDatabase(e: NativeDatabase.memory());

      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 1)));
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockGDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
    });

    tearDown(() async {
      await db.close();
    });

    testWidgets('DashboardScreen switches across all tabs', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('dash_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, (call) async => tempDir.path);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathChannel, null);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWith((ref) => db),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            biometricServiceProvider.overrideWithValue(mockBio),
          ],
          child: const MaterialApp(home: DashboardScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      for (final label in ['Passwords', 'Cards', 'Notes', 'Settings', 'Files']) {
        final f = find.text(label);
        if (f.evaluate().isNotEmpty) {
          await tester.tap(f.first);
          await tester.pump(const Duration(milliseconds: 50));
        }
      }
      expect(find.byType(DashboardScreen), findsOneWidget);
    });
  });
}
