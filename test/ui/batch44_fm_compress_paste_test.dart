import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

  group('FileManagerScreen multi-select compress & paste', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('fm_comp_');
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
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('multi-selects items, compresses with custom name, and pastes',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final f1 = File(p.join(tempDir.path, 'a.txt'))..writeAsStringSync('a');
      final f2 = File(p.join(tempDir.path, 'b.txt'))..writeAsStringSync('b');

      final items = <FileItem>[
        FileItem(
          id: f1.path,
          name: 'a.txt',
          isDirectory: false,
          size: 1,
          path: f1.path,
          systemType: FileSystemType.local,
        ),
        FileItem(
          id: f2.path,
          name: 'b.txt',
          isDirectory: false,
          size: 1,
          path: f2.path,
          systemType: FileSystemType.local,
        ),
      ];
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => items);
      when(() => mockLocal.compressItems(any(), any()))
          .thenAnswer((_) async {});
      when(() => mockLocal.copyItems(any(), any())).thenAnswer((_) async {});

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

      // Long-press a.txt, tap b.txt
      await tester.longPress(find.text('a.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('b.txt'));
      await tester.pumpAndSettle();

      // Tap Compress icon in selection AppBar
      await tester.tap(find.byIcon(Icons.archive));
      await tester.pumpAndSettle();
      expect(find.text('Compress Items'), findsOneWidget);

      await tester.enterText(find.byType(TextField).last, 'custom_zip');
      await tester.tap(find.text('Compress'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      verify(
        () => mockLocal.compressItems(
          [f1.path, f2.path],
          p.join(tempDir.path, 'custom_zip.zip'),
        ),
      ).called(1);

      // Copy a.txt and paste via FAB
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Paste'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      verify(() => mockLocal.copyItems([f1.path], tempDir.path)).called(1);
    });
  });
}
