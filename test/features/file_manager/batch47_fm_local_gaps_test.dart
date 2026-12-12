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

  group('LocalStorageService edge cases', () {
    late Directory tempDir;
    late LocalStorageService service;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('local_svc_gaps_');
      service = LocalStorageService();
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('createFolder, renameItem (including case-only), moveItems guard, and getStorageSpace', () async {
      await expectLater(
        service.createFolder(tempDir.path, '..'),
        throwsArgumentError,
      );
      final folderPath = await service.createFolder(tempDir.path, 'sub');
      expect(Directory(folderPath).existsSync(), isTrue);

      await expectLater(
        service.renameItem(folderPath, '.'),
        throwsArgumentError,
      );

      final filePath = p.join(tempDir.path, 'case.txt');
      File(filePath).writeAsStringSync('hello');
      await service.renameItem(filePath, 'Case.txt');
      expect(
        Directory(tempDir.path)
            .listSync()
            .any((e) => p.basename(e.path) == 'Case.txt'),
        isTrue,
      );

      final subChild = p.join(folderPath, 'nested');
      Directory(subChild).createSync();
      await expectLater(
        service.moveItems([folderPath], subChild),
        throwsArgumentError,
      );

      final space = await service.getStorageSpace();
      expect(space.containsKey('total'), isTrue);
    });
  });

  group('FileManagerScreen rename, single-item compress, and extract', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('fm_local_gaps_');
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

    testWidgets('renames item, single-compresses, and extracts zip archive',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final zipFile = File(p.join(tempDir.path, 'bundle.zip'))
        ..writeAsBytesSync([1, 2, 3]);
      final txtFile = File(p.join(tempDir.path, 'note.txt'))
        ..writeAsStringSync('hi');
      final items = <FileItem>[
        FileItem(
          id: zipFile.path,
          name: 'bundle.zip',
          isDirectory: false,
          size: 3,
          path: zipFile.path,
          systemType: FileSystemType.local,
        ),
        FileItem(
          id: txtFile.path,
          name: 'note.txt',
          isDirectory: false,
          size: 2,
          path: txtFile.path,
          systemType: FileSystemType.local,
        ),
      ];

      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => items);
      when(() => mockLocal.renameItem(any(), any())).thenAnswer((_) async {});
      when(() => mockLocal.compressItems(any(), any()))
          .thenAnswer((_) async {});
      when(() => mockLocal.extractArchive(any(), any()))
          .thenAnswer((_) async {});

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

      // 1. Rename
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'renamed.zip');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Rename'));
      await tester.pumpAndSettle();
      verify(() => mockLocal.renameItem(zipFile.path, 'renamed.zip')).called(1);

      // 2. Single-item Compress on note.txt (immediate branch)
      await tester.tap(find.byIcon(Icons.more_vert).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compress'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      verify(
        () => mockLocal.compressItems(
          [txtFile.path],
          p.join(tempDir.path, 'note.zip'),
        ),
      ).called(1);
      ScaffoldMessenger.of(tester.element(find.byType(FileManagerScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // 3. Extract
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Extract'));
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
      await tester.pumpAndSettle();
      verify(
        () => mockLocal.extractArchive(
          zipFile.path,
          p.join(tempDir.path, 'bundle'),
        ),
      ).called(1);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Extracted successfully'), findsOneWidget);
    });
  });
}
