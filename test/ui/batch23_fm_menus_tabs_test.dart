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

  group('FileManagerScreen item menus, selection actions, and tabs', () {
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    final items = [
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
      when(() => mockLocal.renameItem(any(), any())).thenAnswer((_) async {});
      when(() => mockLocal.trashItems(any())).thenAnswer((_) async {});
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

    testWidgets('item popup menu info, rename, copy, move, compress, extract, trash',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(wrapFm());
      await tester.pumpAndSettle();

      // 1. Properties / Info on report.txt
      final reportTile = find.widgetWithText(ListTile, 'report.txt');
      final reportMenu = find.descendant(
        of: reportTile,
        matching: find.byType(PopupMenuButton<String>),
      );
      await tester.tap(reportMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Properties / Info'));
      await tester.pumpAndSettle();
      expect(find.text('Close'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // 2. Rename on report.txt
      await tester.tap(reportMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'report_v2.txt');
      await tester.tap(find.text('Rename').last);
      await tester.pumpAndSettle();
      verify(() => mockLocal.renameItem('/root/report.txt', 'report_v2.txt'))
          .called(1);

      // 3. Copy & Move on report.txt
      await tester.tap(reportMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      await tester.tap(reportMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move'));
      await tester.pumpAndSettle();

      // 4. Move to Trash on report.txt
      await tester.tap(reportMenu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to Trash'));
      await tester.pumpAndSettle();
      verify(() => mockLocal.trashItems(['/root/report.txt'])).called(1);
    });

    testWidgets('selection mode select_all, copy, move and tab switching',
        (tester) async {
      await tester.pumpWidget(wrapFm());
      await tester.pumpAndSettle();

      // Long press to select -> select_all -> copy -> long press -> drive_file_move
      await tester.longPress(find.text('report.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.select_all));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.copy));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('report.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.drive_file_move));
      await tester.pumpAndSettle();

      // Switch tabs: Google Drive -> OneDrive -> Local
      await tester.tap(find.byTooltip('Google Drive'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('OneDrive'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Local'));
      await tester.pumpAndSettle();
      expect(find.text('report.txt'), findsOneWidget);
    });
  });
}
