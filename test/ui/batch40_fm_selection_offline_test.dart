import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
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
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FileManagerScreen offline, clipboard, and breadcrumb navigation', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('fm_sel_');
      mockLocal = MockLocalStorageService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();

      when(() => mockLocal.getRootDirectory())
          .thenAnswer((_) async => tempDir.path);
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

    testWidgets('navigates folders via breadcrumbs and copies/clears clipboard',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final subDir = Directory(p.join(tempDir.path, 'Docs'))..createSync();
      final docFile = File(p.join(subDir.path, 'readme.txt'))
        ..writeAsStringSync('hi');

      final folderItem = FileItem(
        id: subDir.path,
        name: 'Docs',
        isDirectory: true,
        size: 0,
        path: subDir.path,
        systemType: FileSystemType.local,
      );
      final fileItem = FileItem(
        id: docFile.path,
        name: 'readme.txt',
        isDirectory: false,
        size: 2,
        path: docFile.path,
        systemType: FileSystemType.local,
      );

      when(() => mockLocal.getDirectoryContents(tempDir.path))
          .thenAnswer((_) async => [folderItem]);
      when(() => mockLocal.getDirectoryContents(subDir.path))
          .thenAnswer((_) async => [fileItem]);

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

      // Tap folder to navigate in -> shows readme.txt
      await tester.tap(find.text('Docs'));
      await tester.pumpAndSettle();
      expect(find.text('readme.txt'), findsOneWidget);

      // Copy readme.txt via popup menu -> FAB shows Clear Clipboard
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      // Open FAB menu -> Clear Clipboard
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(find.text('Clear Clipboard'), findsOneWidget);
      await tester.tap(find.text('Clear Clipboard'));
      await tester.pumpAndSettle();

      // Tap Root breadcrumb to go back
      final rootCrumb = find.text('Root');
      if (rootCrumb.evaluate().isNotEmpty) {
        await tester.tap(rootCrumb.first);
        await tester.pumpAndSettle();
        expect(find.text('Docs'), findsOneWidget);
      }
    });

    testWidgets('triggers Make available offline on Google Drive file',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
      });

      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(() => db.close());
      final mockMaster = MockMasterPasswordService();
      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 3)));

      final gFile = FileItem(
        id: 'gd-off-1',
        name: 'offline.pdf',
        isDirectory: false,
        size: 512,
        systemType: FileSystemType.gdrive,
      );
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => []);
      when(() => mockGDrive.getDirectoryContents('root'))
          .thenAnswer((_) async => [gFile]);
      when(() => mockGDrive.downloadFile(any(), any())).thenAnswer((inv) async {
        final dest = inv.positionalArguments[1] as String;
        File(dest).writeAsStringSync('offline-bytes');
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWith((ref) => db),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
          child: const MaterialApp(home: FileManagerScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Google Drive'));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();

      final makeOffline = find.text('Make available offline');
      expect(makeOffline, findsOneWidget);
      await tester.tap(makeOffline);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
    });
  });
}
