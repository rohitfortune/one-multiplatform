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
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FileManagerScreen multi-compress, share actual file, and didUpdateWidget', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('fm_sel62_');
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
        const MethodChannel('dev.fluttercommunity.plus/share'),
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
        'compresses multiple local items with error, shares cloud file as actual file, and handles didUpdateWidget',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final f1 = FileItem(
        id: '1',
        name: 'a.txt',
        path: p.join(tempDir.path, 'a.txt'),
        isDirectory: false,
        size: 10,
        modifiedAt: DateTime(2026),
        systemType: FileSystemType.local,
      );
      final f2 = FileItem(
        id: '2',
        name: 'b.txt',
        path: p.join(tempDir.path, 'b.txt'),
        isDirectory: false,
        size: 10,
        modifiedAt: DateTime(2026),
        systemType: FileSystemType.local,
      );
      final cloudItem = FileItem(
        id: 'c1',
        name: 'cloud.txt',
        path: 'c1',
        isDirectory: false,
        size: 20,
        modifiedAt: DateTime(2026),
        systemType: FileSystemType.gdrive,
      );

      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => [f1, f2]);
      when(() => mockLocal.compressItems(any(), any()))
          .thenThrow(Exception('zip fail'));
      when(
        () => mockGDrive.getDirectoryContents(
          any(),
          interactive: any(named: 'interactive'),
          isRetry: any(named: 'isRetry'),
          spaces: any(named: 'spaces'),
        ),
      ).thenAnswer((_) async => [cloudItem]);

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

      // 1. Long press a.txt, tap b.txt -> multi-select -> Compress -> fails
      await tester.longPress(find.text('a.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('b.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.archive));
      await tester.pumpAndSettle();
      expect(find.text('Compress Items'), findsOneWidget);
      await tester.tap(find.text('Compress'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      verify(() => mockLocal.compressItems(any(), any())).called(1);
      ScaffoldMessenger.of(tester.element(find.byType(FileManagerScreen)))
          .clearSnackBars();
      await tester.pump(const Duration(milliseconds: 300));

      // 2. Switch to Google Drive -> long press cloud.txt -> Share -> Share Actual File (success then fail)
      await tester.tap(find.byTooltip('Google Drive'));
      await tester.pumpAndSettle();

      when(
        () => mockGDrive.downloadFile(
          any(),
          any(),
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((inv) async {
        File(inv.positionalArguments[1] as String).writeAsStringSync('data');
      });

      await tester.longPress(find.text('cloud.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share Actual File'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      // Now fail downloadFile -> 'Share failed:'
      for (final e in tempDir.listSync(recursive: true)) {
        if (e is File && e.path.endsWith('cloud.txt')) e.deleteSync();
      }
      when(
        () => mockGDrive.downloadFile(
          any(),
          any(),
          interactive: any(named: 'interactive'),
        ),
      ).thenThrow(Exception('net fail'));
      await tester.longPress(find.text('cloud.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share Actual File'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      verify(
        () => mockGDrive.downloadFile(
          any(),
          any(),
          interactive: any(named: 'interactive'),
        ),
      ).called(2);

      // 3. Trigger didUpdateWidget with new sharedFiles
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
                SharedMediaFile(
                  path: p.join(tempDir.path, 'new.txt'),
                  type: SharedMediaType.file,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Save Here'), findsOneWidget);
    });
  });
}
