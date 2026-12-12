import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(FileSystemType.local);
    registerFallbackValue(
      FileItem(
        id: 'fb',
        name: 'fb',
        isDirectory: false,
        size: 0,
        systemType: FileSystemType.local,
      ),
    );
  });

  group('FileManagerScreen sort, action sheet, grid view, compress, extract', () {
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    final items = [
      FileItem(
        id: '/root/Docs',
        name: 'Docs',
        isDirectory: true,
        size: 0,
        modifiedAt: DateTime(2026, 1, 10),
        path: '/root/Docs',
        systemType: FileSystemType.local,
      ),
      FileItem(
        id: '/root/report.txt',
        name: 'report.txt',
        isDirectory: false,
        size: 1024,
        modifiedAt: DateTime(2026, 2, 1),
        path: '/root/report.txt',
        systemType: FileSystemType.local,
      ),
      FileItem(
        id: '/root/archive.zip',
        name: 'archive.zip',
        isDirectory: false,
        size: 2048,
        modifiedAt: DateTime(2026, 2, 2),
        path: '/root/archive.zip',
        systemType: FileSystemType.local,
      ),
    ];

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockLocal = MockLocalStorageService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();

      when(() => mockLocal.getRootDirectory()).thenAnswer((_) async => '/root');
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => items);
      when(() => mockLocal.createFolder(any(), any()))
          .thenAnswer((_) async => '/root/Music');
      when(() => mockLocal.compressItems(any(), any()))
          .thenAnswer((_) async => '/root/report.txt.zip');
      when(() => mockLocal.extractArchive(any(), any())).thenAnswer((_) async {});
      when(() => mockLocal.getStorageSpace()).thenAnswer(
        (_) async => {'total': 1000000, 'used': 250000, 'available': 750000},
      );
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
    });

    Widget wrapFm() {
      return ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWithValue(mockLocal),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
        ],
        child: const MaterialApp(home: FileManagerScreen()),
      );
    }

    testWidgets('sort menu, action sheet, storage space, and grid view toggle',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(wrapFm());
      await tester.pumpAndSettle();

      // 1. Sort menu -> Size & Date
      await tester.tap(find.byIcon(Icons.sort));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Size').first);
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.sort));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Date').first);
      await tester.pumpAndSettle();

      // 2. Toggle Grid View if icon present, or open FAB action sheet
      final fab = find.byType(FloatingActionButton);
      if (fab.evaluate().isNotEmpty) {
        await tester.tap(fab.first);
        await tester.pumpAndSettle();
        if (find.text('Storage Space').evaluate().isNotEmpty) {
          await tester.tap(find.text('Storage Space'));
          await tester.pumpAndSettle();
          expect(find.text('Close'), findsOneWidget);
          await tester.tap(find.text('Close'));
          await tester.pumpAndSettle();
        }
      }

      // 3. Switch to GridView if grid icon exists
      final gridBtn = find.byIcon(Icons.grid_view);
      if (gridBtn.evaluate().isNotEmpty) {
        await tester.tap(gridBtn.first);
        await tester.pumpAndSettle();
        expect(find.byType(GridView), findsOneWidget);
        // Long press in GridView
        await tester.longPress(find.text('report.txt'));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.close).first);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('compress and extract menu items', (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(wrapFm());
      await tester.pumpAndSettle();

      // Compress report.txt
      final reportTile = find.widgetWithText(ListTile, 'report.txt');
      await tester.tap(
        find.descendant(
          of: reportTile,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compress'));
      await tester.pumpAndSettle();

      ScaffoldMessenger.of(tester.element(find.text('archive.zip')))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // Extract archive.zip
      final zipTile = find.widgetWithText(ListTile, 'archive.zip');
      await tester.tap(
        find.descendant(
          of: zipTile,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Extract'));
      await tester.pumpAndSettle();
    });
  });
}
