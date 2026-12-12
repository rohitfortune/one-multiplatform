import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/data/database/connection/native.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/main.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('native.dart openConnection with hexKey', () {
    test('opens encrypted/keyed connection and runs setup PRAGMAs', () async {
      final tempDir = Directory.systemTemp.createTempSync('native68_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('secure_application'),
        (call) async => null,
      );

      final db = AppDatabase(
        e: openConnection(
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
        ),
      );
      final rows = await db.select(db.passwords).get();
      expect(rows, isEmpty);
      await db.close();
    });
  });

  group('main.dart VaultApp lifecycle auto-sync', () {
    testWidgets('checks auto-sync on resumed when locked and unlocked',
        (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('main68_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      File(p.join(tempDir.path, 'secure_vault.sqlite'))
          .writeAsBytesSync([1, 2, 3]);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('secure_application'),
        (call) async => null,
      );

      SharedPreferences.setMockInitialValues({
        'setting_sync_provider': 'gdrive',
        'setting_auto_sync': true,
        'setting_last_sync_time': DateTime.now()
            .subtract(const Duration(minutes: 30))
            .toIso8601String(),
      });

      final mockMaster = MockMasterPasswordService();
      final mockSync = MockCloudSyncService();
      final mockGDrive = MockGDriveService();
      final mockOneDrive = MockOneDriveService();

      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(
        () => mockSync.sync(
          interactive: any(named: 'interactive'),
          onBeforeRestore: any(named: 'onBeforeRestore'),
        ),
      ).thenAnswer((_) async {});

      // 1. Locked -> returns early
      when(() => mockMaster.isSetup()).thenAnswer((_) async => false);
      when(() => mockMaster.getRemainingLockoutSeconds())
          .thenAnswer((_) async => 0);
      when(() => mockMaster.activeKey).thenReturn(null);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWith((ref) => null),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            cloudSyncServiceProvider.overrideWithValue(mockSync),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
          child: const VaultApp(),
        ),
      );
      await tester.pump();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      // 2. Unlocked -> triggers non-blocking syncNow
      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 1)));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
