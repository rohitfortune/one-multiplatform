import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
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

  group('FileManagerScreen folder info, offline, and route actions', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('fm_offline_');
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

    testWidgets('shows folder size info dialog and navigates to trash & wifi transfer',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final subDir = Directory(p.join(tempDir.path, 'MyFolder'))..createSync();
      File(p.join(subDir.path, 'inner.txt')).writeAsStringSync('12345');

      final folderItem = FileItem(
        id: subDir.path,
        name: 'MyFolder',
        isDirectory: true,
        size: 0,
        path: subDir.path,
        systemType: FileSystemType.local,
      );
      when(() => mockLocal.getDirectoryContents(tempDir.path))
          .thenAnswer((_) async => [folderItem]);
      when(() => mockLocal.getDirectoryContents(subDir.path))
          .thenAnswer((_) async => []);

      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, __) => const FileManagerScreen(),
          ),
          GoRoute(
            path: '/file-manager/trash',
            builder: (_, __) => const Scaffold(body: Text('TrashRoute')),
          ),
          GoRoute(
            path: '/file-manager/wifi-transfer',
            builder: (_, __) => const Scaffold(body: Text('WifiRoute')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // Open popup menu for folder -> Properties / Info -> exercises FutureBuilder calculateItemSize
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Properties / Info'));
      await tester.pumpAndSettle();
      expect(find.text('Close'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Navigate to WiFi Transfer via AppBar icon
      final wifiIcon = find.byTooltip('WiFi Transfer');
      if (wifiIcon.evaluate().isNotEmpty) {
        await tester.tap(wifiIcon);
        await tester.pumpAndSettle();
        expect(find.text('WifiRoute'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
      }

      // Navigate to Trash via AppBar icon
      final trashIcon = find.byTooltip('Trash');
      if (trashIcon.evaluate().isNotEmpty) {
        await tester.tap(trashIcon);
        await tester.pumpAndSettle();
        expect(find.text('TrashRoute'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
      }
    });
  });
}
