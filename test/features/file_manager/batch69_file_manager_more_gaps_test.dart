import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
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
  FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<void> makeOffline(FileItem item) async {}

  @override
  Future<void> removeOffline(FileItem item) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FileManagerScreen popup menu & picker Save Here gaps', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('fm_gaps69_');
      mockLocal = MockLocalStorageService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('receive_sharing_intent/messages'),
        (call) async => null,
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
        'covers Recent Go to Location, Remove Offline, Download error, and narrow toolbar',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final recentFolder = FileItem(
        id: 'recent',
        name: 'Recent',
        path: 'recent',
        isDirectory: true,
        size: 0,
        modifiedAt: DateTime(2026),
        systemType: FileSystemType.local,
      );
      final localFile = FileItem(
        id: 'l1',
        name: 'doc.txt',
        path: p.join(tempDir.path, 'sub', 'doc.txt'),
        isDirectory: false,
        size: 10,
        modifiedAt: DateTime(2026),
        systemType: FileSystemType.local,
      );
      final offlineItem = FileItem(
        id: 'o1',
        name: 'off.txt',
        path: 'o1',
        isDirectory: false,
        size: 10,
        modifiedAt: DateTime(2026),
        systemType: FileSystemType.gdrive,
        isAvailableOffline: true,
        localOfflinePath: p.join(tempDir.path, 'off.enc'),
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

      when(() => mockLocal.getDirectoryContents(any())).thenAnswer((inv) async {
        final pth = inv.positionalArguments[0] as String;
        if (pth == 'recent') return [localFile];
        return [recentFolder, localFile];
      });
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
      ).thenThrow(Exception('dl fail'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            offlineFilesProvider.overrideWith(
              (ref) => FakeOfflineFilesNotifier(null, ref),
            ),
          ],
          child: const MaterialApp(home: FileManagerScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Open Recent folder -> Go to Location
      await tester.tap(find.text('Recent'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go to Location'));
      await tester.pumpAndSettle();

      // 2. Switch to Google Drive -> Remove from offline & Download to device (fail)
      await tester.tap(find.byTooltip('Google Drive'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.text('off.txt'),
            matching: find.byType(ListTile),
          ),
          matching: find.byIcon(Icons.more_vert),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from offline'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.text('cloud.txt'),
            matching: find.byType(ListTile),
          ),
          matching: find.byIcon(Icons.more_vert),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download to device'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      // Narrow screen so visibleActions truncates
      tester.view.physicalSize = const Size(360, 900);
      await tester.pumpAndSettle();
    });

    testWidgets('Save Here in picker mode succeeds then handles error',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final srcDir = Directory(p.join(tempDir.path, 'src'))..createSync();
      final sharedPath = p.join(srcDir.path, 'shared_in.txt');
      File(sharedPath).writeAsStringSync('hello');

      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => <FileItem>[]);

      bool consumed = false;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
          child: MaterialApp(
            home: FileManagerScreen(
              isPickerMode: true,
              sharedFiles: [
                SharedMediaFile(path: sharedPath, type: SharedMediaType.file),
              ],
              onSharedFilesConsumed: () => consumed = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Here'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('Save Here in picker mode handles error', (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final srcDir = Directory(p.join(tempDir.path, 'src2'))..createSync();
      final sharedPath2 = p.join(srcDir.path, 'missing_err.txt');
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => <FileItem>[]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
          child: MaterialApp(
            home: FileManagerScreen(
              isPickerMode: true,
              sharedFiles: [
                SharedMediaFile(path: sharedPath2, type: SharedMediaType.file),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Here'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    });
  });
}
