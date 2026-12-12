import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  FakeOfflineFilesNotifier(super.db, super.ref, this.openPath);
  final String openPath;
  bool shouldThrowOnPrepare = false;

  @override
  Future<String> prepareOfflineFileForOpening(String localEncPath) async {
    if (shouldThrowOnPrepare) throw Exception('decrypt failed');
    return openPath;
  }

  @override
  Future<void> makeOffline(FileItem item) async {}

  @override
  Future<void> removeOffline(FileItem item) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FileManagerScreen open error paths & Connect Account', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;
    late FakeOfflineFilesNotifier fakeOffline;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('fm_err67_');
      mockLocal = MockLocalStorageService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );

      when(() => mockLocal.getRootDirectory())
          .thenAnswer((_) async => tempDir.path);
      when(() => mockLocal.getStorageSpace()).thenAnswer(
        (_) async => {'total': 1000, 'used': 200, 'available': 800},
      );
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => true);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
        'covers list & grid open result!=done and catch branches + Connect Account',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final missingLocalPath = p.join(tempDir.path, 'nonexistent_local.txt');
      final missingOfflinePath = p.join(tempDir.path, 'nonexistent_offline.txt');

      final localItem = FileItem(
        id: 'l1',
        name: 'local.txt',
        path: missingLocalPath,
        isDirectory: false,
        size: 10,
        modifiedAt: DateTime(2026),
        systemType: FileSystemType.local,
      );
      final offlineItem = FileItem(
        id: 'o1',
        name: 'offline.txt',
        path: 'o1',
        isDirectory: false,
        size: 10,
        modifiedAt: DateTime(2026),
        systemType: FileSystemType.gdrive,
        isAvailableOffline: true,
        localOfflinePath: p.join(tempDir.path, 'offline.enc'),
      );
      final cloudItem = FileItem(
        id: 'c1',
        name: 'cloud.txt',
        path: 'c1',
        isDirectory: false,
        size: 10,
        modifiedAt: DateTime(2026),
        systemType: FileSystemType.gdrive,
      );

      bool throwDownload = false;
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => [localItem]);
      when(
        () => mockGDrive.getDirectoryContents(
          any(),
          interactive: any(named: 'interactive'),
          isRetry: any(named: 'isRetry'),
          spaces: any(named: 'spaces'),
        ),
      ).thenAnswer((_) async => [offlineItem, cloudItem]);
      when(
        () => mockGDrive.downloadFile(
          any(),
          any(),
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((inv) async {
        if (throwDownload) throw Exception('dl fail');
        // Do not create file so OpenFilex.open returns ResultType != done
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            offlineFilesProvider.overrideWith((ref) {
              fakeOffline =
                  FakeOfflineFilesNotifier(null, ref, missingOfflinePath);
              return fakeOffline;
            }),
          ],
          child: const MaterialApp(home: FileManagerScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // --- LIST VIEW ---
      // 1. Local file: ResultType != done
      await tester.tap(find.text('local.txt'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();

      // Switch to Google Drive (List View)
      await tester.tap(find.byTooltip('Google Drive'));
      await tester.pumpAndSettle();

      // 2. Offline file: ResultType != done, then prepareOffline throw
      await tester.tap(find.text('offline.txt'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      fakeOffline.shouldThrowOnPrepare = true;
      await tester.tap(find.text('offline.txt'));
      await tester.pumpAndSettle();
      fakeOffline.shouldThrowOnPrepare = false;

      // 3. Cloud file: ResultType != done, then throwDownload
      await tester.tap(find.text('cloud.txt'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      throwDownload = true;
      await tester.tap(find.text('cloud.txt'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      throwDownload = false;

      // --- SWITCH TO GRID VIEW ---
      await tester.tap(find.byIcon(Icons.grid_view_rounded));
      await tester.pumpAndSettle();

      // 4. Grid Offline file: ResultType != done, then prepareOffline throw
      await tester.tap(find.text('offline.txt'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      fakeOffline.shouldThrowOnPrepare = true;
      await tester.tap(find.text('offline.txt'));
      await tester.pumpAndSettle();
      fakeOffline.shouldThrowOnPrepare = false;

      // 5. Grid Cloud file: ResultType != done, then throwDownload
      await tester.tap(find.text('cloud.txt'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      throwDownload = true;
      await tester.tap(find.text('cloud.txt'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      throwDownload = false;

      // Switch back to Local (Grid View) -> ResultType != done
      await tester.tap(find.byTooltip('Local'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('local.txt'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();

      // 6. Not connected to OneDrive -> Connect Account button
      when(() => mockOneDrive.getDirectoryContents(any()))
          .thenThrow(Exception('Not connected to OneDrive'));
      when(() => mockOneDrive.authenticate(interactive: any(named: 'interactive')))
          .thenAnswer((_) async => false);
      await tester.tap(find.byTooltip('OneDrive'));
      await tester.pumpAndSettle();
      expect(find.text('Connect Account'), findsOneWidget);
      await tester.tap(find.text('Connect Account'));
      await tester.pumpAndSettle();
    });
  });
}
