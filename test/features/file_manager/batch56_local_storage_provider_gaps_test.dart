import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockCrashReportingService extends Mock
    implements CrashReportingService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalStorageService remaining edge cases', () {
    late Directory tempDir;
    late LocalStorageService service;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('local_svc_56_');
      service = LocalStorageService(customRootDirectory: tempDir.path);
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('extractArchive creates directory entries and handles recent files sort', () async {
      // Create a zip with an explicit directory entry + a file entry
      final archive = Archive();
      archive.addFile(ArchiveFile('folder/', 0, Uint8List(0))..isFile = false);
      archive.addFile(ArchiveFile('folder/hello.txt', 5, utf8.encode('hello')));
      final zipBytes = ZipEncoder().encode(archive)!;
      final zipFile = File(p.join(tempDir.path, 'with_dir.zip'))
        ..writeAsBytesSync(zipBytes);

      final extractDir = p.join(tempDir.path, 'out');
      await service.extractArchive(zipFile.path, extractDir);
      expect(Directory(p.join(extractDir, 'folder')).existsSync(), isTrue);
      expect(File(p.join(extractDir, 'folder', 'hello.txt')).existsSync(), isTrue);

      // Recent files sorting with >= 2 files
      final docsDir = Directory(p.join(tempDir.path, 'Documents'))..createSync();
      File(p.join(docsDir.path, 'a.txt')).writeAsStringSync('a');
      File(p.join(docsDir.path, 'b.txt')).writeAsStringSync('b');
      final recent = await service.getDirectoryContents('recent');
      expect(recent.length, greaterThanOrEqualTo(2));
    });

    test('trash metadata corruption, invalid trashedAt, and directory restore/delete', () async {
      final trashDir = Directory(p.join(tempDir.path, '.OneTrash'))..createSync();
      final metaFile = File(p.join(trashDir.path, 'metadata.json'));

      // 1. Non-Map root resets metadata.json to {}
      metaFile.writeAsStringSync('[1, 2, 3]');
      expect(await service.getTrashedItems(), isEmpty);
      expect(metaFile.readAsStringSync(), '{}');

      // 2. Invalid JSON returns {}
      metaFile.writeAsStringSync('not-json');
      expect(await service.getTrashedItems(), isEmpty);

      // 3. Trashed item with invalid trashedAt falls back to stat.modified
      final subDir = Directory(p.join(tempDir.path, 'my_folder'))..createSync();
      File(p.join(subDir.path, 'inner.txt')).writeAsStringSync('1');
      await service.trashItems([subDir.path]);

      final metaMap = jsonDecode(metaFile.readAsStringSync()) as Map<String, dynamic>;
      final trashKey = metaMap.keys.first;
      metaMap[trashKey]['trashedAt'] = 'not-a-date';
      metaFile.writeAsStringSync(jsonEncode(metaMap));

      final trashed = await service.getTrashedItems();
      expect(trashed.length, 1);

      // 4. Restore directory with missing metadata entry & missing parent dir
      final orphanDir = Directory(p.join(trashDir.path, 'orphan_dir'))..createSync();
      await service.restoreItem(orphanDir.path);
      expect(Directory(p.join(tempDir.path, 'orphan_dir')).existsSync(), isTrue);

      // 5. Permanently delete a trashed directory
      await service.permanentlyDelete(trashed.first.fileItem.path!);
      expect(Directory(trashed.first.fileItem.path!).existsSync(), isFalse);
    });
  });

  group('FileManagerNotifier remaining gaps', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;
    late MockCrashReportingService mockCrash;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('fm_prov_56_');
      mockLocal = MockLocalStorageService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();
      mockCrash = MockCrashReportingService();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );

      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(() => mockCrash.logError(any(), any())).thenAnswer((_) async {});
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('handles initLocalRoot, jumpToLocalPath, connectCloud, disconnectCloud, extractArchive, and share errors', () async {
      when(() => mockLocal.getRootDirectory()).thenThrow(Exception('no root'));

      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(mockLocal),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          crashReportingProvider.overrideWithValue(mockCrash),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(fileManagerProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        container.read(fileManagerProvider).tabStates[FileManagerTab.local]!.items.hasError,
        isTrue,
      );

      // Now stub valid root
      when(() => mockLocal.getRootDirectory())
          .thenAnswer((_) async => tempDir.path);
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => []);

      await notifier.switchTab(FileManagerTab.gDrive);
      await notifier.switchTab(FileManagerTab.local);
      await notifier.refreshCurrentDirectory();

      // jumpToLocalPath error
      when(() => mockLocal.getDirectoryContents(any()))
          .thenThrow(Exception('read err'));
      await notifier.jumpToLocalPath(p.join(tempDir.path, 'Sub'));
      expect(
        container.read(fileManagerProvider).tabStates[FileManagerTab.local]!.items.hasError,
        isTrue,
      );

      // connectCloud error
      when(
        () => mockGDrive.authenticate(
          interactive: true,
          screenName: any(named: 'screenName'),
        ),
      ).thenThrow(Exception('auth err'));
      await notifier.connectCloud(FileManagerTab.gDrive);
      expect(
        container.read(fileManagerProvider).tabStates[FileManagerTab.gDrive]!.items.hasError,
        isTrue,
      );

      // disconnectCloud error logs to crashReportingProvider
      when(() => mockOneDrive.logout()).thenThrow(Exception('logout err'));
      await notifier.disconnectCloud(FileManagerTab.oneDrive);
      verify(() => mockCrash.logError(any(), any())).called(1);

      // extractArchive non-zip name & failure cleanup
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => []);
      when(() => mockLocal.extractArchive(any(), any()))
          .thenThrow(Exception('bad archive'));
      final badArchive = FileItem(
        id: 'bad',
        name: 'data.tar',
        path: p.join(tempDir.path, 'data.tar'),
        isDirectory: false,
        size: 10,
        systemType: FileSystemType.local,
      );
      await expectLater(
        notifier.extractArchive(badArchive),
        throwsException,
      );

      // prepareItemsForSharing error cleanup
      when(
        () => mockGDrive.downloadFile(
          any(),
          any(),
          interactive: any(named: 'interactive'),
        ),
      ).thenThrow(Exception('dl fail'));
      await notifier.switchTab(FileManagerTab.gDrive);
      final cloudFile = FileItem(
        id: 'c1',
        name: 'c1.txt',
        isDirectory: false,
        size: 5,
        systemType: FileSystemType.gdrive,
      );
      await expectLater(
        notifier.shareItemsAsFiles([cloudFile]),
        throwsException,
      );
    });
  });
}
