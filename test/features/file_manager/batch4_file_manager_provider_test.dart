import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:one/core/providers.dart';
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/domain/file_manager_enums.dart';
import 'package:one/features/file_manager/domain/trashed_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';

class _MockLocalStorageService extends Mock implements LocalStorageService {}

class _MockGDriveService extends Mock implements GDriveService {}

class _MockOneDriveService extends Mock implements OneDriveService {}

class _MockCrashReportingService extends Mock
    implements CrashReportingService {}

class _FakeOfflineFilesNotifier
    extends StateNotifier<AsyncValue<Map<String, OfflineFile>>>
    implements OfflineFilesNotifier {
  _FakeOfflineFilesNotifier(Map<String, OfflineFile> initial)
      : super(AsyncValue.data(initial));

  @override
  Future<void> clearAllOfflineFiles() async {}
  @override
  void clearOnLock() {}
  @override
  Future<void> makeOffline(FileItem item) async {}
  @override
  Future<String> prepareOfflineFileForOpening(String localPath) async =>
      localPath;
  @override
  Future<void> removeOffline(FileItem item) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempRoot;
  late _MockLocalStorageService mockLocal;
  late _MockGDriveService mockGDrive;
  late _MockOneDriveService mockOneDrive;
  late _MockCrashReportingService mockCrash;

  setUpAll(() {
    registerFallbackValue(File(''));
    registerFallbackValue(StackTrace.empty);
  });

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('fm_provider_test_');
    mockLocal = _MockLocalStorageService();
    mockGDrive = _MockGDriveService();
    mockOneDrive = _MockOneDriveService();
    mockCrash = _MockCrashReportingService();

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tempRoot.path,
    );

    when(() => mockLocal.getRootDirectory())
        .thenAnswer((_) async => tempRoot.path);
    when(() => mockLocal.getDirectoryContents(any()))
        .thenAnswer((_) async => []);
    when(() => mockLocal.getStorageSpace())
        .thenAnswer((_) async => {'total': 100, 'used': 20, 'available': 80});

    when(() => mockGDrive.onCurrentUserChanged)
        .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
    when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
        .thenAnswer((_) async => true);
    when(() => mockGDrive.logout()).thenAnswer((_) async {});
    when(() => mockGDrive.getDirectoryContents(any()))
        .thenAnswer((_) async => []);
    when(() => mockGDrive.getStorageSpace())
        .thenAnswer((_) async => {'total': 200, 'used': 50, 'available': 150});

    when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => true);
    when(() => mockOneDrive.logout()).thenAnswer((_) async {});
    when(() => mockOneDrive.getDirectoryContents(any()))
        .thenAnswer((_) async => []);
    when(() => mockOneDrive.getStorageSpace())
        .thenAnswer((_) async => {'total': 300, 'used': 60, 'available': 240});
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  ProviderContainer makeContainer({
    Map<String, OfflineFile> offline = const {},
  }) {
    return ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(mockLocal),
        gDriveServiceProvider.overrideWithValue(mockGDrive),
        oneDriveServiceProvider.overrideWithValue(mockOneDrive),
        crashReportingProvider.overrideWithValue(mockCrash),
        offlineFilesProvider
            .overrideWith((ref) => _FakeOfflineFilesNotifier(offline)),
      ],
    );
  }

  group('TrashNotifier', () {
    test('load, restore, permanentlyDelete, emptyTrash, and error handling', () async {
      final trashed = TrashedItem(
        fileItem: FileItem(
          id: 't1',
          name: 'old.txt',
          isDirectory: false,
          size: 10,
          systemType: FileSystemType.local,
          path: '/trash/t1',
        ),
        originalPath: '/orig/old.txt',
        trashedAt: DateTime(2026),
      );
      when(() => mockLocal.getTrashedItems()).thenAnswer((_) async => [trashed]);
      when(() => mockLocal.restoreItem(any())).thenAnswer((_) async {});
      when(() => mockLocal.permanentlyDelete(any())).thenAnswer((_) async {});
      when(() => mockLocal.emptyTrash()).thenAnswer((_) async {});

      final container = makeContainer();
      addTearDown(container.dispose);

      final sub = container.listen(trashNotifierProvider, (_, __) {});
      addTearDown(sub.close);
      final notifier = container.read(trashNotifierProvider.notifier);
      await notifier.load();
      expect(container.read(trashNotifierProvider).value, [trashed]);

      await notifier.restore('/trash/t1');
      await notifier.permanentlyDelete('/trash/t1');
      await notifier.emptyTrash();
      verify(() => mockLocal.restoreItem('/trash/t1')).called(1);
      verify(() => mockLocal.permanentlyDelete('/trash/t1')).called(1);
      verify(() => mockLocal.emptyTrash()).called(1);

      when(() => mockLocal.getTrashedItems()).thenThrow(Exception('err'));
      await notifier.load();
      expect(container.read(trashNotifierProvider), isA<AsyncError<List<TrashedItem>>>());
    });
  });

  group('FileManagerState & FileManagerNotifier', () {
    test('processedItems sorts by name, date, size, type, recent, and search', () {
      final dir = FileItem(
        id: 'd1',
        name: 'Folder',
        isDirectory: true,
        size: 0,
        systemType: FileSystemType.local,
      );
      final recent = FileItem(
        id: 'recent',
        name: 'Recent Files',
        isDirectory: true,
        size: 0,
        systemType: FileSystemType.local,
      );
      final fA = FileItem(
        id: 'f1',
        name: 'a.txt',
        isDirectory: false,
        size: 200,
        modifiedAt: DateTime(2026, 1, 2),
        systemType: FileSystemType.local,
      );
      final fB = FileItem(
        id: 'f2',
        name: 'b.pdf',
        isDirectory: false,
        size: 100,
        modifiedAt: DateTime(2026, 1, 1),
        systemType: FileSystemType.local,
      );

      var state = FileManagerState(
        currentTab: FileManagerTab.local,
        tabStates: {
          FileManagerTab.local: TabState(
            currentPath: [],
            items: AsyncValue.data([fB, fA, dir, recent]),
          ),
        },
      );

      expect(state.processedItems.value!.first.id, 'recent');
      expect(state.processedItems.value![1].id, 'd1');

      state = state.copyWith(sortOption: FileManagerSortOption.size, sortAscending: true);
      expect(state.processedItems.value![2].id, 'f2');

      state = state.copyWith(sortOption: FileManagerSortOption.date, sortAscending: false);
      expect(state.processedItems.value![2].id, 'f1');

      state = state.copyWith(sortOption: FileManagerSortOption.type, sortAscending: true);
      expect(state.processedItems.value![2].id, 'f2'); // .pdf < .txt

      state = state.copyWith(searchQuery: 'b.pdf');
      expect(state.processedItems.value!.length, 1);

      // In recent folder, preserves original order
      state = state.copyWith(
        searchQuery: '',
        tabStates: {
          FileManagerTab.local: TabState(
            currentPath: [recent],
            items: AsyncValue.data([fB, fA]),
          ),
        },
      );
      expect(state.processedItems.value!.first.id, 'fB'.replaceFirst('fB', 'f2'));
    });

    test('tabs, navigation, storage space, item size, connect/disconnect', () async {
      final subDir = Directory(p.join(tempRoot.path, 'sub'))..createSync();
      await File(p.join(subDir.path, 'x.bin')).writeAsBytes([1, 2, 3, 4, 5]);

      final offlineFile = OfflineFile(
        id: 'gd1',
        systemType: 'gdrive',
        localPath: '/offline/gd1.enc',
        name: 'gd.txt',
        createdAt: DateTime(2026),
      );
      when(() => mockGDrive.getDirectoryContents('root')).thenAnswer((_) async => [
        FileItem(
          id: 'gd1',
          name: 'gd.txt',
          isDirectory: false,
          size: 10,
          systemType: FileSystemType.gdrive,
        ),
      ]);

      final container = makeContainer(offline: {'gd1': offlineFile});
      addTearDown(container.dispose);

      final notifier = container.read(fileManagerProvider.notifier);
      await Future.delayed(Duration.zero);

      notifier.setViewMode(FileManagerViewMode.grid);
      notifier.setSortOption(FileManagerSortOption.size);
      notifier.setSortOption(FileManagerSortOption.size);
      notifier.setSearchQuery('abc');
      expect(container.read(fileManagerProvider).searchQuery, 'abc');

      expect(await notifier.getStorageSpace(), {'total': 100, 'used': 20, 'available': 80});

      expect(
        await notifier.calculateItemSize(FileItem(
          id: subDir.path,
          name: 'sub',
          isDirectory: true,
          size: 0,
          systemType: FileSystemType.local,
          path: subDir.path,
        )),
        5,
      );
      expect(
        await notifier.calculateItemSize(FileItem(
          id: 'gd1',
          name: 'gd_dir',
          isDirectory: true,
          size: 0,
          systemType: FileSystemType.gdrive,
        )),
        -1,
      );

      await notifier.jumpToLocalPath(subDir.path);
      await notifier.navigateUp(container.read(fileManagerProvider).currentPath.first);

      // Switch to gDrive (injects offline status) and oneDrive
      await notifier.switchTab(FileManagerTab.gDrive);
      expect(container.read(fileManagerProvider).items.value!.first.isAvailableOffline, isTrue);
      expect(await notifier.getStorageSpace(), {'total': 200, 'used': 50, 'available': 150});

      await notifier.switchTab(FileManagerTab.oneDrive);
      expect(await notifier.getStorageSpace(), {'total': 300, 'used': 60, 'available': 240});

      // Switch back to cached local tab
      await notifier.switchTab(FileManagerTab.local);

      // Connect & disconnect cloud
      when(() => mockGDrive.authenticate(
        interactive: any(named: 'interactive'),
        screenName: any(named: 'screenName'),
      )).thenAnswer((_) async => true);
      await notifier.connectCloud(FileManagerTab.gDrive);

      when(() => mockOneDrive.authenticate(interactive: any(named: 'interactive')))
          .thenAnswer((_) async => true);
      await notifier.connectCloud(FileManagerTab.oneDrive);

      await notifier.disconnectCloud(FileManagerTab.oneDrive);
      await notifier.disconnectCloud(FileManagerTab.gDrive);
    });

    test('CRUD, compress, extract, share, clipboard paste, upload, download', () async {
      final fPath = p.join(tempRoot.path, 'doc.txt');
      await File(fPath).writeAsString('data');
      final zipPath = p.join(tempRoot.path, 'arc.zip');
      await File(zipPath).writeAsBytes([1, 2]);

      when(() => mockLocal.createFolder(any(), any()))
          .thenAnswer((inv) async => p.join(tempRoot.path, inv.positionalArguments[1] as String));
      when(() => mockLocal.renameItem(any(), any())).thenAnswer((_) async {});
      when(() => mockLocal.trashItems(any())).thenAnswer((_) async {});
      when(() => mockLocal.moveItems(any(), any())).thenAnswer((_) async {});
      when(() => mockLocal.copyItems(any(), any())).thenAnswer((_) async {});
      when(() => mockLocal.compressItems(any(), any())).thenAnswer((_) async {});
      when(() => mockLocal.extractArchive(any(), any())).thenAnswer((_) async {});

      when(() => mockGDrive.createFolder(any(), any()))
          .thenAnswer((_) async => 'gd_new_folder');
      when(() => mockGDrive.renameItem(any(), any())).thenAnswer((_) async {});
      when(() => mockGDrive.trashItems(any())).thenAnswer((_) async {});
      when(() => mockGDrive.moveItems(any(), any())).thenAnswer((_) async {});
      when(() => mockGDrive.copyItems(any(), any())).thenAnswer((_) async {});
      when(() => mockGDrive.shareItems(any())).thenAnswer((_) async => ['https://gd/1']);
      when(() => mockGDrive.downloadFile(any(), any())).thenAnswer((inv) async {
        await File(inv.positionalArguments[1] as String).writeAsString('gd_bytes');
      });
      when(() => mockGDrive.uploadFile(any(), any())).thenAnswer((_) async {});

      when(() => mockOneDrive.createFolder(any(), any()))
          .thenAnswer((_) async => 'od_new_folder');
      when(() => mockOneDrive.renameItem(any(), any())).thenAnswer((_) async {});
      when(() => mockOneDrive.trashItems(any())).thenAnswer((_) async {});
      when(() => mockOneDrive.moveItems(any(), any())).thenAnswer((_) async {});
      when(() => mockOneDrive.copyItems(any(), any())).thenAnswer((_) async {});
      when(() => mockOneDrive.shareItems(any())).thenAnswer((_) async => ['https://od/1']);
      when(() => mockOneDrive.downloadFile(any(), any())).thenAnswer((inv) async {
        await File(inv.positionalArguments[1] as String).writeAsString('od_bytes');
      });
      when(() => mockOneDrive.uploadFile(any(), any())).thenAnswer((_) async {});

      final container = makeContainer();
      addTearDown(container.dispose);

      final notifier = container.read(fileManagerProvider.notifier);
      await Future.delayed(Duration.zero);

      final localFile = FileItem(
        id: fPath,
        name: 'doc.txt',
        isDirectory: false,
        size: 4,
        systemType: FileSystemType.local,
        path: fPath,
      );
      final localZip = FileItem(
        id: zipPath,
        name: 'arc.zip',
        isDirectory: false,
        size: 2,
        systemType: FileSystemType.local,
        path: zipPath,
      );

      // Invalid folder / rename names throw ArgumentError
      await expectLater(() => notifier.createFolder('..'), throwsArgumentError);
      await expectLater(() => notifier.renameItem(localFile, '.'), throwsArgumentError);

      await notifier.createFolder('NewDir');
      await notifier.renameItem(localFile, 'doc2.txt');
      await notifier.trashItems([localFile]);
      await notifier.compressSelectedItems([localFile], customArchiveName: 'custom');
      await notifier.extractArchive(localZip);

      expect(await notifier.shareItemsAsLinks([localFile]), isEmpty);
      expect(await notifier.shareItemsAsFiles([localFile]), [fPath]);

      // Same-provider local copy & move
      notifier.setClipboard([localFile], isMove: false);
      await notifier.pasteClipboard();
      notifier.setClipboard([localFile], isMove: true);
      await notifier.pasteClipboard();

      // Upload local -> local
      final uploadSrc = File(p.join(tempRoot.path, 'up_src.txt'))..writeAsStringSync('u');
      final destSub = Directory(p.join(tempRoot.path, 'dest_sub'))..createSync();
      await notifier.jumpToLocalPath(destSub.path);
      await notifier.uploadFileFromDevice(uploadSrc.path);
      expect(File(p.join(destSub.path, 'up_src.txt')).existsSync(), isTrue);

      // Switch to gDrive: CRUD, share, same-provider paste, cross-cloud paste (local -> gDrive)
      await notifier.switchTab(FileManagerTab.gDrive);
      final gdFile = FileItem(
        id: 'gd_f1',
        name: 'gd.txt',
        isDirectory: false,
        size: 5,
        systemType: FileSystemType.gdrive,
      );
      await notifier.createFolder('GDDir');
      await notifier.renameItem(gdFile, 'gd2.txt');
      await notifier.trashItems([gdFile]);
      expect(await notifier.shareItemsAsLinks([gdFile]), ['https://gd/1']);
      expect((await notifier.shareItemsAsFiles([gdFile])).length, 1);

      notifier.setClipboard([gdFile], isMove: false);
      await notifier.pasteClipboard();
      notifier.setClipboard([gdFile], isMove: true);
      await notifier.pasteClipboard();

      // Cross-cloud move: local file -> gDrive
      notifier.setClipboard([localFile], isMove: true);
      await notifier.pasteClipboard();
      await notifier.uploadFileFromDevice(fPath);
      await notifier.downloadFileToDevice(gdFile, p.join(tempRoot.path, 'dl_gd.txt'));

      // Switch to oneDrive: CRUD, share, same-provider paste, cross-cloud dir+file paste
      await notifier.switchTab(FileManagerTab.oneDrive);
      final odFile = FileItem(
        id: 'od_f1',
        name: 'od.txt',
        isDirectory: false,
        size: 5,
        systemType: FileSystemType.onedrive,
      );
      await notifier.createFolder('ODDir');
      await notifier.renameItem(odFile, 'od2.txt');
      await notifier.trashItems([odFile]);
      expect(await notifier.shareItemsAsLinks([odFile]), ['https://od/1']);
      expect((await notifier.shareItemsAsFiles([odFile])).length, 1);

      notifier.setClipboard([odFile], isMove: false);
      await notifier.pasteClipboard();
      notifier.setClipboard([odFile], isMove: true);
      await notifier.pasteClipboard();

      // Cross-cloud folder from gDrive -> oneDrive
      final gdDir = FileItem(
        id: 'gd_d1',
        name: 'GDFolder',
        isDirectory: true,
        size: 0,
        systemType: FileSystemType.gdrive,
      );
      when(() => mockGDrive.getDirectoryContents('gd_d1'))
          .thenAnswer((_) async => [gdFile]);
      notifier.setClipboard([gdDir], isMove: true);
      await notifier.pasteClipboard();

      await notifier.uploadFileFromDevice(fPath);
      await notifier.downloadFileToDevice(odFile, p.join(tempRoot.path, 'dl_od.txt'));
    });
  });
}
