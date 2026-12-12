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

  group('FileManagerScreen open file, grid/list tap, and download', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;
    late FakeOfflineFilesNotifier fakeOffline;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('fm_open55_');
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
        'opens local, offline, and cloud files in list & grid views and downloads cloud file',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final localFile = File(p.join(tempDir.path, 'local.txt'))
        ..writeAsStringSync('hello');
      final offlineFile = File(p.join(tempDir.path, 'offline_dec.txt'))
        ..writeAsStringSync('offline');

      // Mock open_filex to return ResultType.error (-1) first, then done (0)
      int openCalls = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('open_filex'),
        (call) async {
          openCalls++;
          if (openCalls == 1) {
            return jsonEncode({'type': -1, 'message': 'No app found'});
          }
          return jsonEncode({'type': 0, 'message': 'done'});
        },
      );

      final localItem = FileItem(
        id: 'f-local',
        name: 'local.txt',
        path: localFile.path,
        isDirectory: false,
        size: 5,
        modifiedAt: DateTime(2026),
        systemType: FileSystemType.local,
      );

      final offlineItem = FileItem(
        id: 'f-offline',
        name: 'offline.pdf',
        path: 'offline_id',
        isDirectory: false,
        size: 100,
        modifiedAt: DateTime(2026),
        systemType: FileSystemType.gdrive,
        isAvailableOffline: true,
        localOfflinePath: offlineFile.path,
      );

      final cloudItem = FileItem(
        id: 'f-cloud',
        name: 'cloud.txt',
        path: 'f-cloud',
        isDirectory: false,
        size: 200,
        modifiedAt: DateTime(2026),
        systemType: FileSystemType.gdrive,
      );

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
        final savePath = inv.positionalArguments[1] as String;
        File(savePath).writeAsStringSync('downloaded');
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            offlineFilesProvider.overrideWith((ref) {
              fakeOffline =
                  FakeOfflineFilesNotifier(null, ref, offlineFile.path);
              return fakeOffline;
            }),
          ],
          child: const MaterialApp(home: FileManagerScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Tap local file in List view -> OpenFilex.open
      await tester.tap(find.text('local.txt'));
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(tester.element(find.byType(FileManagerScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // 2. Switch to Grid view and tap local file
      await tester.tap(find.byIcon(Icons.grid_view_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('local.txt'));
      await tester.pumpAndSettle();

      // 3. Switch to Google Drive tab
      await tester.tap(find.byTooltip('Google Drive'));
      await tester.pumpAndSettle();

      // Tap offline item in Grid view
      await tester.tap(find.text('offline.pdf'));
      await tester.pumpAndSettle();

      // Tap cloud item in Grid view -> downloads & opens
      await tester.tap(find.text('cloud.txt'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(tester.element(find.byType(FileManagerScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // 4. Switch back to List view and tap offline & cloud items
      await tester.tap(find.byIcon(Icons.view_list_rounded));
      await tester.pumpAndSettle();
      fakeOffline.shouldThrowOnPrepare = true;
      await tester.tap(find.text('offline.pdf'));
      await tester.pumpAndSettle();
      ScaffoldMessenger.of(tester.element(find.byType(FileManagerScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      await tester.tap(find.text('cloud.txt'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      // 5. Popup menu -> Download on cloud.txt
      await tester.tap(find.byIcon(Icons.more_vert).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download to device'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      verify(
        () => mockGDrive.downloadFile(
          any(),
          any(),
          interactive: any(named: 'interactive'),
        ),
      ).called(greaterThanOrEqualTo(1));
      ScaffoldMessenger.of(tester.element(find.byType(FileManagerScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // 6. Popup menu -> Make available offline
      final moreIcons = find.byIcon(Icons.more_vert);
      await tester.tap(moreIcons.at(moreIcons.evaluate().length - 2));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make available offline'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('available offline...'),
        findsOneWidget,
      );
    });
  });
}
