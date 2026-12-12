import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers.dart';
import 'domain/trashed_item.dart';
import 'domain/file_item.dart';
import 'domain/file_manager_enums.dart';
import 'services/local_storage_service.dart';
import 'services/gdrive_service.dart';
import 'services/onedrive_service.dart';
import 'services/wifi_transfer_service.dart';
import 'services/pdf_document_service.dart';
import 'offline_files_provider.dart';
import '../../core/io_compat.dart' as io;
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

final localStorageServiceProvider = Provider((ref) => LocalStorageService());
final gDriveServiceProvider = Provider((ref) {
  final settings = ref.watch(settingsServiceProvider);
  final crashReporting = ref.watch(crashReportingProvider);
  return GDriveService(settings, crashReporting);
});
final oneDriveServiceProvider = Provider((ref) => OneDriveService());
final wifiTransferServiceProvider = Provider((ref) => WifiTransferService());
final pdfDocumentServiceProvider = Provider((ref) => PdfDocumentService());

class TrashNotifier extends StateNotifier<AsyncValue<List<TrashedItem>>> {
  final Ref ref;
  LocalStorageService get storage => ref.read(localStorageServiceProvider);

  TrashNotifier(this.ref) : super(const AsyncValue.loading()) {
    load();
  }

  Future<void> load() async {
    try {
      state = const AsyncValue.loading();
      final items = await storage.getTrashedItems();
      state = AsyncValue.data(items);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> restore(String trashPath) async {
    await storage.restoreItem(trashPath);
    await load();
    ref.read(fileManagerProvider.notifier).refreshCurrentDirectory();
  }

  Future<void> permanentlyDelete(String trashPath) async {
    await storage.permanentlyDelete(trashPath);
    await load();
  }

  Future<void> emptyTrash() async {
    await storage.emptyTrash();
    await load();
  }
}

final trashNotifierProvider =
    StateNotifierProvider.autoDispose<
      TrashNotifier,
      AsyncValue<List<TrashedItem>>
    >((ref) {
      return TrashNotifier(ref);
    });

enum FileManagerTab { local, gDrive, oneDrive }

class TabState {
  final List<FileItem> currentPath;
  final AsyncValue<List<FileItem>> items;

  const TabState({required this.currentPath, required this.items});

  TabState copyWith({
    List<FileItem>? currentPath,
    AsyncValue<List<FileItem>>? items,
  }) {
    return TabState(
      currentPath: currentPath ?? this.currentPath,
      items: items ?? this.items,
    );
  }
}

class FileManagerState {
  final FileManagerTab currentTab;
  final Map<FileManagerTab, TabState> tabStates;
  final List<FileItem> clipboard;
  final bool isMove;
  final FileManagerViewMode viewMode;
  final FileManagerSortOption sortOption;
  final bool sortAscending;
  final String searchQuery;
  final Set<String> processingPaths;

  FileManagerState({
    required this.currentTab,
    required this.tabStates,
    this.clipboard = const [],
    this.isMove = false,
    this.viewMode = FileManagerViewMode.list,
    this.sortOption = FileManagerSortOption.name,
    this.sortAscending = true,
    this.searchQuery = '',
    this.processingPaths = const {},
  });

  FileManagerState copyWith({
    FileManagerTab? currentTab,
    Map<FileManagerTab, TabState>? tabStates,
    List<FileItem>? clipboard,
    bool? isMove,
    FileManagerViewMode? viewMode,
    FileManagerSortOption? sortOption,
    bool? sortAscending,
    String? searchQuery,
    Set<String>? processingPaths,
  }) {
    return FileManagerState(
      currentTab: currentTab ?? this.currentTab,
      tabStates: tabStates ?? this.tabStates,
      clipboard: clipboard ?? this.clipboard,
      isMove: isMove ?? this.isMove,
      viewMode: viewMode ?? this.viewMode,
      sortOption: sortOption ?? this.sortOption,
      sortAscending: sortAscending ?? this.sortAscending,
      searchQuery: searchQuery ?? this.searchQuery,
      processingPaths: processingPaths ?? this.processingPaths,
    );
  }

  // Helper getters for current tab
  List<FileItem> get currentPath => tabStates[currentTab]?.currentPath ?? [];
  AsyncValue<List<FileItem>> get items =>
      tabStates[currentTab]?.items ?? const AsyncValue.loading();

  AsyncValue<List<FileItem>> get processedItems {
    return items.whenData((list) {
      var result = list;

      // Search
      if (searchQuery.isNotEmpty) {
        final query = searchQuery.toLowerCase();
        result = result
            .where((item) => item.name.toLowerCase().contains(query))
            .toList();
      }

      // Sort
      final isInRecent =
          currentPath.isNotEmpty && currentPath.last.id == 'recent';

      if (isInRecent) {
        // If in 'recent' folder, preserve the date-descending sort provided by LocalStorageService
        return result;
      }

      result = List.from(result);
      result.sort((a, b) {
        // Always pin 'recent' virtual folder to the absolute top
        if (a.id == 'recent' && b.id != 'recent') return -1;
        if (b.id == 'recent' && a.id != 'recent') return 1;

        // Always put directories first
        if (a.isDirectory && !b.isDirectory) return -1;
        if (!a.isDirectory && b.isDirectory) return 1;

        int comparison = 0;
        switch (sortOption) {
          case FileManagerSortOption.name:
            comparison = a.name.toLowerCase().compareTo(b.name.toLowerCase());
            break;
          case FileManagerSortOption.date:
            final dateA =
                a.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            final dateB =
                b.modifiedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
            comparison = dateA.compareTo(dateB);
            break;
          case FileManagerSortOption.size:
            comparison = a.size.compareTo(b.size);
            break;
          case FileManagerSortOption.type:
            final typeA = p.extension(a.name).toLowerCase();
            final typeB = p.extension(b.name).toLowerCase();
            comparison = typeA.compareTo(typeB);
            break;
        }
        if (comparison == 0) {
          comparison = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        }
        return sortAscending ? comparison : -comparison;
      });

      return result;
    });
  }
}

class FileManagerNotifier extends StateNotifier<FileManagerState> {
  final Ref ref;
  final Map<String, List<FileItem>> _directoryCache = {};

  FileManagerNotifier(this.ref)
    : super(
        FileManagerState(
          currentTab: FileManagerTab.local,
          tabStates: {
            FileManagerTab.local: const TabState(
              currentPath: [],
              items: AsyncValue.loading(),
            ),
            FileManagerTab.gDrive: const TabState(
              currentPath: [],
              items: AsyncValue.loading(),
            ),
            FileManagerTab.oneDrive: const TabState(
              currentPath: [],
              items: AsyncValue.loading(),
            ),
          },
        ),
      ) {
    _initLocalRoot();
  }

  void _updateTabState(FileManagerTab tab, TabState Function(TabState) update) {
    final currentTabState =
        state.tabStates[tab] ??
        const TabState(currentPath: [], items: AsyncValue.loading());
    state = state.copyWith(
      tabStates: {...state.tabStates, tab: update(currentTabState)},
    );
  }

  Future<void> _initLocalRoot() async {
    try {
      final svc = ref.read(localStorageServiceProvider);
      final rootPath = await svc.getRootDirectory();

      final rootItem = FileItem(
        id: rootPath,
        name: 'Internal Storage',
        isDirectory: true,
        size: 0,
        systemType: FileSystemType.local,
        path: rootPath,
      );

      _updateTabState(
        FileManagerTab.local,
        (s) => s.copyWith(currentPath: [rootItem]),
      );
      await loadDirectory(rootItem, targetTab: FileManagerTab.local);
    } catch (e, st) {
      _updateTabState(
        FileManagerTab.local,
        (s) => s.copyWith(items: AsyncValue.error(e, st)),
      );
    }
  }

  void setViewMode(FileManagerViewMode mode) {
    state = state.copyWith(viewMode: mode);
  }

  void setSortOption(FileManagerSortOption option) {
    if (state.sortOption == option) {
      state = state.copyWith(sortAscending: !state.sortAscending);
    } else {
      state = state.copyWith(sortOption: option, sortAscending: true);
    }
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  Future<void> refreshCurrentDirectory() async {
    if (state.currentPath.isNotEmpty) {
      await loadDirectory(state.currentPath.last);
    }
  }

  Future<int> calculateItemSize(FileItem item) async {
    if (!item.isDirectory) return item.size;

    if (item.systemType == FileSystemType.local && item.path != null) {
      int total = 0;
      try {
        final dir = io.Directory(item.path!);
        if (await dir.exists()) {
          await for (final entity in dir.list(
            recursive: true,
            followLinks: false,
          )) {
            if (entity is io.File) {
              total += await entity.length();
            }
          }
        }
      } catch (e) {
        // Ignore permission or access errors during traversal
      }
      return total;
    }

    // For cloud providers, recursive calculation can be extremely slow and hit rate limits.
    // For now, return -1 to indicate it's unsupported or too expensive.
    return -1;
  }

  Future<Map<String, int>> getStorageSpace() async {
    final tab = state.currentTab;
    if (tab == FileManagerTab.local) {
      return await ref.read(localStorageServiceProvider).getStorageSpace();
    } else if (tab == FileManagerTab.gDrive) {
      return await ref.read(gDriveServiceProvider).getStorageSpace();
    } else if (tab == FileManagerTab.oneDrive) {
      return await ref.read(oneDriveServiceProvider).getStorageSpace();
    }
    return {'total': 0, 'used': 0, 'available': 0};
  }

  Future<void> switchTab(FileManagerTab tab) async {
    if (state.currentTab == tab) return;
    state = state.copyWith(currentTab: tab);

    // If the tab hasn't been loaded yet, initialize its root
    final tabState = state.tabStates[tab]!;
    if (tabState.currentPath.isEmpty) {
      if (tab == FileManagerTab.local) {
        await _initLocalRoot();
      } else if (tab == FileManagerTab.gDrive) {
        final rootItem = FileItem(
          id: 'root',
          name: 'Google Drive',
          isDirectory: true,
          size: 0,
          systemType: FileSystemType.gdrive,
        );
        _updateTabState(tab, (s) => s.copyWith(currentPath: [rootItem]));
        await loadDirectory(rootItem, targetTab: tab);
      } else if (tab == FileManagerTab.oneDrive) {
        final rootItem = FileItem(
          id: 'root',
          name: 'OneDrive',
          isDirectory: true,
          size: 0,
          systemType: FileSystemType.onedrive,
        );
        _updateTabState(tab, (s) => s.copyWith(currentPath: [rootItem]));
        await loadDirectory(rootItem, targetTab: tab);
      }
    } else {
      await loadDirectory(
        tabState.currentPath.last,
        targetTab: tab,
        forceRefresh: false,
      );
    }
  }

  String _getCacheKey(FileItem item) {
    return '${item.systemType.name}_${item.id}';
  }

  Future<void> loadDirectory(
    FileItem dirItem, {
    FileManagerTab? targetTab,
    bool forceRefresh = false,
  }) async {
    final tab = targetTab ?? state.currentTab;
    final cacheKey = _getCacheKey(dirItem);

    if (state.searchQuery.isNotEmpty) {
      state = state.copyWith(searchQuery: '');
    }

    if (!forceRefresh && _directoryCache.containsKey(cacheKey)) {
      final currentTabState = state.tabStates[tab]!;
      final pathIndex = currentTabState.currentPath.indexWhere(
        (i) => i.id == dirItem.id,
      );
      List<FileItem> newPath;
      if (pathIndex != -1) {
        newPath = currentTabState.currentPath.sublist(0, pathIndex + 1);
      } else {
        newPath = List.from(currentTabState.currentPath)..add(dirItem);
      }

      _updateTabState(
        tab,
        (s) => s.copyWith(
          items: AsyncValue.data(_directoryCache[cacheKey]!),
          currentPath: newPath,
        ),
      );
      return;
    }

    _updateTabState(tab, (s) => s.copyWith(items: const AsyncValue.loading()));

    try {
      List<FileItem> newItems = [];
      if (dirItem.systemType == FileSystemType.local) {
        newItems = await ref
            .read(localStorageServiceProvider)
            .getDirectoryContents(dirItem.path!);
      } else if (dirItem.systemType == FileSystemType.gdrive) {
        newItems = await ref
            .read(gDriveServiceProvider)
            .getDirectoryContents(dirItem.id);
      } else if (dirItem.systemType == FileSystemType.onedrive) {
        newItems = await ref
            .read(oneDriveServiceProvider)
            .getDirectoryContents(dirItem.id);
      }

      // Inject offline status
      if (dirItem.systemType != FileSystemType.local) {
        final offlineFiles = ref.read(offlineFilesProvider).valueOrNull ?? {};
        newItems = newItems.map((item) {
          if (offlineFiles.containsKey(item.id)) {
            return item.copyWith(
              isAvailableOffline: true,
              localOfflinePath: offlineFiles[item.id]!.localPath,
            );
          }
          return item;
        }).toList();
      }

      _directoryCache[cacheKey] = newItems;

      final currentTabState = state.tabStates[tab]!;
      final pathIndex = currentTabState.currentPath.indexWhere(
        (i) => i.id == dirItem.id,
      );
      List<FileItem> newPath;
      if (pathIndex != -1) {
        newPath = currentTabState.currentPath.sublist(0, pathIndex + 1);
      } else {
        newPath = List.from(currentTabState.currentPath)..add(dirItem);
      }

      _updateTabState(
        tab,
        (s) =>
            s.copyWith(items: AsyncValue.data(newItems), currentPath: newPath),
      );
    } catch (e, st) {
      _updateTabState(tab, (s) => s.copyWith(items: AsyncValue.error(e, st)));
    }
  }

  Future<void> navigateUp(FileItem targetBreadcrumb) async {
    await loadDirectory(targetBreadcrumb);
  }

  Future<void> refresh() async {
    _directoryCache.clear();
    if (state.currentPath.isNotEmpty) {
      await loadDirectory(state.currentPath.last, forceRefresh: true);
    }
  }

  Future<void> jumpToLocalPath(String path) async {
    try {
      final rootPath = await ref
          .read(localStorageServiceProvider)
          .getRootDirectory();
      if (!path.startsWith(rootPath)) return; // Invalid path

      // Build breadcrumbs
      final relativePath = path.substring(rootPath.length);
      final segments = relativePath
          .split('/')
          .where((s) => s.isNotEmpty)
          .toList();

      final newPath = <FileItem>[
        FileItem(
          id: rootPath,
          name: 'Internal Storage',
          isDirectory: true,
          size: 0,
          systemType: FileSystemType.local,
          path: rootPath,
        ),
      ];

      String currentPath = rootPath;
      for (final segment in segments) {
        currentPath = '$currentPath/$segment';
        newPath.add(
          FileItem(
            id: currentPath,
            name: segment,
            isDirectory: true,
            size: 0,
            systemType: FileSystemType.local,
            path: currentPath,
          ),
        );
      }

      _updateTabState(
        FileManagerTab.local,
        (s) => s.copyWith(currentPath: newPath),
      );
      await loadDirectory(newPath.last, targetTab: FileManagerTab.local);
    } catch (e, st) {
      _updateTabState(
        FileManagerTab.local,
        (s) => s.copyWith(items: AsyncValue.error(e, st)),
      );
    }
  }

  Future<void> connectCloud(FileManagerTab tab) async {
    try {
      bool success = false;
      if (tab == FileManagerTab.gDrive) {
        success = await ref
            .read(gDriveServiceProvider)
            .authenticate(interactive: true, screenName: 'FileManagerScreen');
      } else if (tab == FileManagerTab.oneDrive) {
        success = await ref
            .read(oneDriveServiceProvider)
            .authenticate(interactive: true);
      }
      if (success) {
        await refresh();
      }
    } catch (e, st) {
      _updateTabState(tab, (s) => s.copyWith(items: AsyncValue.error(e, st)));
    }
  }

  Future<void> disconnectCloud(FileManagerTab tab) async {
    try {
      if (tab == FileManagerTab.oneDrive) {
        await ref.read(oneDriveServiceProvider).logout();
        try {
          ref.read(oneDriveAuthStateProvider.notifier).checkStatus();
        } catch (_) {}
        await refresh();
      } else if (tab == FileManagerTab.gDrive) {
        await ref.read(gDriveAuthStateProvider.notifier).logout();
        await refresh();
      }
    } catch (e, st) {
      ref.read(crashReportingProvider).logError(e, st);
    }
  }

  Future<String> _getCurrentFolderId() async {
    final tab = state.currentTab;
    final tabState = state.tabStates[tab]!;
    if (tab == FileManagerTab.local) {
      final rootPath = await ref.read(localStorageServiceProvider).getRootDirectory();
      if (tabState.currentPath.isEmpty || tabState.currentPath.last.id == 'recent') {
        return rootPath;
      }
      return tabState.currentPath.last.id;
    }
    if (tabState.currentPath.isEmpty) return 'root';
    return tabState.currentPath.last.id;
  }

  Future<void> compressSelectedItems(
    List<FileItem> selectedItems, {
    String? customArchiveName,
  }) async {
    if (state.currentTab != FileManagerTab.local || selectedItems.isEmpty) {
      return;
    }

    final selectedPaths = selectedItems
        .map((e) => e.path)
        .whereType<String>()
        .toList();
    if (selectedPaths.isEmpty) return;

    final destFolder = await _getCurrentFolderId();

    String finalArchiveName;
    if (customArchiveName != null && customArchiveName.isNotEmpty) {
      finalArchiveName = customArchiveName.endsWith('.zip')
          ? customArchiveName
          : '$customArchiveName.zip';
    } else {
      if (selectedItems.length == 1) {
        final name = selectedItems.first.name;
        final lastDotIndex = name.lastIndexOf('.');
        final nameWithoutExt = lastDotIndex > 0
            ? name.substring(0, lastDotIndex)
            : name;
        finalArchiveName = '$nameWithoutExt.zip';
      } else {
        finalArchiveName = 'Archive.zip';
      }
    }

    String destinationZipPath = '$destFolder/$finalArchiveName';

    int counter = 1;
    final originalNameWithoutExt = finalArchiveName.substring(
      0,
      finalArchiveName.length - 4,
    );
    while (await io.FileSystemEntity.type(destinationZipPath) !=
        io.FileSystemEntityType.notFound) {
      destinationZipPath = '$destFolder/${originalNameWithoutExt}_$counter.zip';
      counter++;
    }

    finalArchiveName = p.basename(destinationZipPath);

    // Add to processing paths
    state = state.copyWith(
      processingPaths: {...state.processingPaths, destinationZipPath},
    );

    // Inject a placeholder item into the current list so the user sees it immediately
    final currentItems =
        state.tabStates[state.currentTab]?.items.valueOrNull ?? [];
    if (!currentItems.any((e) => e.path == destinationZipPath)) {
      final placeholder = FileItem(
        id: destinationZipPath,
        name: finalArchiveName,
        isDirectory: false,
        size: 0,
        systemType: FileSystemType.local,
        path: destinationZipPath,
        modifiedAt: DateTime.now(),
      );
      _updateTabState(
        state.currentTab,
        (s) =>
            s.copyWith(items: AsyncValue.data([...currentItems, placeholder])),
      );
    }

    try {
      await ref
          .read(localStorageServiceProvider)
          .compressItems(selectedPaths, destinationZipPath);
    } catch (e, st) {
      debugPrint('COMPRESSION ERROR: $e\n$st');
      final zipFile = io.File(destinationZipPath);
      if (await zipFile.exists()) {
        try {
          await zipFile.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      state = state.copyWith(
        processingPaths: state.processingPaths
            .where((p) => p != destinationZipPath)
            .toSet(),
      );
      await refresh();
    }
  }

  Future<void> extractArchive(FileItem item) async {
    if (state.currentTab != FileManagerTab.local || item.path == null) return;

    final destFolder = await _getCurrentFolderId();
    String folderName = item.name.toLowerCase().endsWith('.zip')
        ? item.name.substring(0, item.name.length - 4)
        : '${item.name}_extracted';

    String extractionPath = '$destFolder/$folderName';
    int counter = 1;
    while (await io.FileSystemEntity.type(extractionPath) !=
        io.FileSystemEntityType.notFound) {
      extractionPath = '$destFolder/${folderName}_$counter';
      counter++;
    }

    // Add to processing paths
    state = state.copyWith(
      processingPaths: {...state.processingPaths, extractionPath},
    );

    // Inject a placeholder folder
    final currentItems =
        state.tabStates[state.currentTab]?.items.valueOrNull ?? [];
    if (!currentItems.any((e) => e.path == extractionPath)) {
      final placeholder = FileItem(
        id: extractionPath,
        name: p.basename(extractionPath),
        isDirectory: true,
        size: 0,
        systemType: FileSystemType.local,
        path: extractionPath,
        modifiedAt: DateTime.now(),
      );
      _updateTabState(
        state.currentTab,
        (s) =>
            s.copyWith(items: AsyncValue.data([...currentItems, placeholder])),
      );
    }

    try {
      await io.Directory(extractionPath).create(recursive: true);
      await ref
          .read(localStorageServiceProvider)
          .extractArchive(item.path!, extractionPath);
    } catch (e, st) {
      debugPrint('EXTRACTION ERROR: $e\n$st');
      final extractDir = io.Directory(extractionPath);
      if (await extractDir.exists()) {
        try {
          await extractDir.delete(recursive: true);
        } catch (_) {}
      }
      rethrow;
    } finally {
      state = state.copyWith(
        processingPaths: state.processingPaths
            .where((p) => p != extractionPath)
            .toSet(),
      );
      await refresh();
    }
  }

  Future<void> createFolder(String name) async {
    final cleanName = p.basename(name.trim().replaceAll('\\', '/'));
    if (cleanName.isEmpty || cleanName == '.' || cleanName == '..') {
      throw ArgumentError('Invalid folder name: $name');
    }

    final parentId = await _getCurrentFolderId();
    final tab = state.currentTab;

    if (tab == FileManagerTab.local) {
      await ref.read(localStorageServiceProvider).createFolder(parentId, cleanName);
    } else if (tab == FileManagerTab.gDrive) {
      await ref.read(gDriveServiceProvider).createFolder(parentId, cleanName);
    } else if (tab == FileManagerTab.oneDrive) {
      await ref.read(oneDriveServiceProvider).createFolder(parentId, cleanName);
    }

    // Refresh current folder
    await refresh();
  }

  Future<void> renameItem(FileItem item, String newName) async {
    final cleanName = p.basename(newName.trim().replaceAll('\\', '/'));
    if (cleanName.isEmpty || cleanName == '.' || cleanName == '..') {
      throw ArgumentError('Invalid item name: $newName');
    }

    final tab = state.currentTab;

    if (tab == FileManagerTab.local) {
      await ref.read(localStorageServiceProvider).renameItem(item.id, cleanName);
    } else if (tab == FileManagerTab.gDrive) {
      await ref.read(gDriveServiceProvider).renameItem(item.id, cleanName);
    } else if (tab == FileManagerTab.oneDrive) {
      await ref.read(oneDriveServiceProvider).renameItem(item.id, cleanName);
    }

    // Refresh current folder
    await refresh();
  }

  Future<void> trashItems(List<FileItem> items) async {
    if (items.isEmpty) return;

    final tab = state.currentTab;
    final ids = items.map((e) => e.id).toList();

    if (tab == FileManagerTab.local) {
      await ref.read(localStorageServiceProvider).trashItems(ids);
    } else if (tab == FileManagerTab.gDrive) {
      await ref.read(gDriveServiceProvider).trashItems(ids);
    } else if (tab == FileManagerTab.oneDrive) {
      await ref.read(oneDriveServiceProvider).trashItems(ids);
    }

    // Refresh current folder
    await refresh();
  }

  Future<List<String>> shareItemsAsLinks(List<FileItem> items) async {
    if (items.isEmpty) return [];

    final tab = state.currentTab;
    final ids = items.map((e) => e.id).toList();

    if (tab == FileManagerTab.gDrive) {
      return await ref.read(gDriveServiceProvider).shareItems(ids);
    } else if (tab == FileManagerTab.oneDrive) {
      return await ref.read(oneDriveServiceProvider).shareItems(ids);
    }
    return []; // Local files don't have shareable web links
  }

  Future<List<String>> shareItemsAsFiles(List<FileItem> items) async {
    if (items.isEmpty) return [];

    final tab = state.currentTab;

    if (tab == FileManagerTab.local) {
      // Local files are already on disk
      return items.map((e) => e.path).whereType<String>().toList();
    }

    // For cloud files, download them to a temporary directory first
    final baseTempDir = await getTemporaryDirectory();
    final tempDir = await io.Directory(
      '${baseTempDir.path}/share_${DateTime.now().millisecondsSinceEpoch}',
    ).create();

    List<String> downloadedPaths = [];

    try {
      for (final item in items) {
        if (item.isDirectory) continue; // Skip folders for sharing via XFiles

        final cleanName = p.basename(item.name.replaceAll('\\', '/'));
        final localTempPath = p.join(tempDir.path, cleanName);

        if (tab == FileManagerTab.gDrive) {
          await ref
              .read(gDriveServiceProvider)
              .downloadFile(item.id, localTempPath);
          downloadedPaths.add(localTempPath);
        } else if (tab == FileManagerTab.oneDrive) {
          await ref
              .read(oneDriveServiceProvider)
              .downloadFile(item.id, localTempPath);
          downloadedPaths.add(localTempPath);
        }
      }

      return downloadedPaths;
    } catch (_) {
      if (await tempDir.exists()) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
      rethrow;
    }
  }

  // Cross-Cloud / Local Transfers
  void setClipboard(List<FileItem> items, {bool isMove = false}) {
    state = state.copyWith(clipboard: items, isMove: isMove);
  }

  Future<void> pasteClipboard() async {
    if (state.clipboard.isEmpty) return;

    final destFolderId = await _getCurrentFolderId();
    final destTab = state.currentTab;
    final destSystemType = destTab == FileManagerTab.local
        ? FileSystemType.local
        : destTab == FileManagerTab.gDrive
        ? FileSystemType.gdrive
        : FileSystemType.onedrive;

    // Temporarily setting the items to loading while pasting
    _updateTabState(
      destTab,
      (s) => s.copyWith(items: const AsyncValue.loading()),
    );

    try {
      final sourceTab = state.clipboard.first.systemType;

      // 1. If it is a Move or Copy operation within the same cloud/local storage, use fast native API
      if (sourceTab == destSystemType) {
        final ids = state.clipboard.map((e) => e.id).toList();
        if (state.isMove) {
          if (destSystemType == FileSystemType.local) {
            await ref
                .read(localStorageServiceProvider)
                .moveItems(ids, destFolderId);
          } else if (destSystemType == FileSystemType.gdrive) {
            await ref.read(gDriveServiceProvider).moveItems(ids, destFolderId);
          } else if (destSystemType == FileSystemType.onedrive) {
            await ref
                .read(oneDriveServiceProvider)
                .moveItems(ids, destFolderId);
          }
        } else {
          if (destSystemType == FileSystemType.local) {
            await ref
                .read(localStorageServiceProvider)
                .copyItems(ids, destFolderId);
          } else if (destSystemType == FileSystemType.gdrive) {
            await ref.read(gDriveServiceProvider).copyItems(ids, destFolderId);
          } else if (destSystemType == FileSystemType.onedrive) {
            await ref
                .read(oneDriveServiceProvider)
                .copyItems(ids, destFolderId);
          }
        }
        state = state.copyWith(clipboard: [], isMove: false);
        return;
      }

      // 2. Otherwise, fall back to slow copy (recursive download/upload)
      for (final item in state.clipboard) {
        await _transferItemCrossCloud(item, destFolderId, destTab);
      }

      // 3. Handle Cross-Cloud "Move" operation (delete original)
      if (state.isMove) {
        final ids = state.clipboard.map((e) => e.id).toList();

        if (sourceTab == FileSystemType.local) {
          await ref.read(localStorageServiceProvider).trashItems(ids);
        } else if (sourceTab == FileSystemType.gdrive) {
          await ref.read(gDriveServiceProvider).trashItems(ids);
        } else if (sourceTab == FileSystemType.onedrive) {
          await ref.read(oneDriveServiceProvider).trashItems(ids);
        }
      }

      // Clear clipboard after paste
      state = state.copyWith(clipboard: [], isMove: false);
    } finally {
      // Refresh destination folder
      await refresh();
    }
  }

  Future<void> _transferItemCrossCloud(
    FileItem item,
    String destFolderId,
    FileManagerTab destTab,
  ) async {
    if (item.isDirectory) {
      String newFolderId;
      if (destTab == FileManagerTab.local) {
        newFolderId = await ref
            .read(localStorageServiceProvider)
            .createFolder(destFolderId, item.name);
      } else if (destTab == FileManagerTab.gDrive) {
        newFolderId = await ref
            .read(gDriveServiceProvider)
            .createFolder(destFolderId, item.name);
      } else {
        newFolderId = await ref
            .read(oneDriveServiceProvider)
            .createFolder(destFolderId, item.name);
      }

      List<FileItem> children = [];
      if (item.systemType == FileSystemType.local) {
        children = await ref
            .read(localStorageServiceProvider)
            .getDirectoryContents(item.id);
      } else if (item.systemType == FileSystemType.gdrive) {
        children = await ref
            .read(gDriveServiceProvider)
            .getDirectoryContents(item.id);
      } else {
        children = await ref
            .read(oneDriveServiceProvider)
            .getDirectoryContents(item.id);
      }

      for (final child in children) {
        await _transferItemCrossCloud(child, newFolderId, destTab);
      }
    } else {
      String? localTempPath;
      io.Directory? tempDir;

      try {
        if (item.systemType == FileSystemType.local) {
          localTempPath = item.path;
        } else {
          final baseTempDir = await getTemporaryDirectory();
          tempDir = await io.Directory(
            '${baseTempDir.path}/one_multiplatform_${DateTime.now().millisecondsSinceEpoch}',
          ).create();
          final cleanName = p.basename(item.name.replaceAll('\\', '/'));
          localTempPath = p.join(tempDir.path, cleanName);

          if (item.systemType == FileSystemType.gdrive) {
            await ref
                .read(gDriveServiceProvider)
                .downloadFile(item.id, localTempPath);
          } else if (item.systemType == FileSystemType.onedrive) {
            await ref
                .read(oneDriveServiceProvider)
                .downloadFile(item.id, localTempPath);
          }
        }

        if (localTempPath == null) return;

        if (destTab == FileManagerTab.local) {
          final sourceFile = io.File(localTempPath);
          final cleanName = p.basename(item.name.replaceAll('\\', '/'));
          await sourceFile.copy(p.join(destFolderId, cleanName));
        } else if (destTab == FileManagerTab.gDrive) {
          await ref
              .read(gDriveServiceProvider)
              .uploadFile(io.File(localTempPath), destFolderId);
        } else if (destTab == FileManagerTab.oneDrive) {
          await ref
              .read(oneDriveServiceProvider)
              .uploadFile(localTempPath, destFolderId);
        }
      } finally {
        if (tempDir != null && await tempDir.exists()) {
          try {
            await tempDir.delete(recursive: true);
          } catch (_) {}
        }
      }
    }
  }

  Future<void> uploadFileFromDevice(String localPath) async {
    await uploadFilesFromDevice([localPath]);
  }

  Future<void> uploadFilesFromDevice(List<String> localPaths) async {
    if (localPaths.isEmpty) return;
    final destFolderId = await _getCurrentFolderId();
    final tab = state.currentTab;

    _updateTabState(tab, (s) => s.copyWith(items: const AsyncValue.loading()));

    try {
      for (final localPath in localPaths) {
        if (tab == FileManagerTab.gDrive) {
          await ref
              .read(gDriveServiceProvider)
              .uploadFile(io.File(localPath), destFolderId);
        } else if (tab == FileManagerTab.oneDrive) {
          await ref
              .read(oneDriveServiceProvider)
              .uploadFile(localPath, destFolderId);
        } else if (tab == FileManagerTab.local) {
          final sourceFile = io.File(localPath);
          final filename = p.basename(localPath);
          await sourceFile.copy(p.join(destFolderId, filename));
        }
      }
    } finally {
      await refresh();
    }
  }

  /// Resolves the current destination folder ID/path for [targetTab].
  Future<String> _getFolderIdForTab(FileManagerTab targetTab) async {
    final tabState = state.tabStates[targetTab];
    if (targetTab == FileManagerTab.local) {
      final rootPath = await ref
          .read(localStorageServiceProvider)
          .getRootDirectory();
      if (tabState == null ||
          tabState.currentPath.isEmpty ||
          tabState.currentPath.last.id == 'recent') {
        return rootPath;
      }
      return tabState.currentPath.last.id;
    }
    if (tabState == null || tabState.currentPath.isEmpty) return 'root';
    return tabState.currentPath.last.id;
  }

  /// Uploads raw [bytes] as [filename] to the specified [targetTab]
  /// (Files/local, Google Drive, or OneDrive).
  Future<void> uploadBytesToTab(
    FileManagerTab targetTab,
    Uint8List bytes,
    String filename,
  ) async {
    final cleanName = p.basename(filename.replaceAll('\\', '/')).trim();
    if (cleanName.isEmpty || cleanName == '.' || cleanName == '..') {
      throw ArgumentError('Invalid filename.');
    }

    final destFolderId = await _getFolderIdForTab(targetTab);
    _updateTabState(
      targetTab,
      (s) => s.copyWith(items: const AsyncValue.loading()),
    );

    try {
      if (targetTab == FileManagerTab.gDrive) {
        await ref.read(gDriveServiceProvider).uploadFileAsBytes(
              bytes,
              cleanName,
              destFolderId,
              interactive: true,
            );
      } else if (targetTab == FileManagerTab.oneDrive) {
        await ref.read(oneDriveServiceProvider).uploadFileAsBytes(
              bytes,
              cleanName,
              destFolderId,
              interactive: true,
            );
      } else {
        if (kIsWeb) {
          throw UnsupportedError('Local file saving is not supported on Web.');
        }
        var targetPath = p.join(destFolderId, cleanName);
        var file = io.File(targetPath);
        if (await file.exists()) {
          final base = p.basenameWithoutExtension(cleanName);
          final ext = p.extension(cleanName);
          var counter = 1;
          while (await file.exists()) {
            targetPath = p.join(destFolderId, '$base ($counter)$ext');
            file = io.File(targetPath);
            counter++;
          }
        }
        await file.writeAsBytes(bytes, flush: true);
      }
    } finally {
      _directoryCache.clear();
      final targetPathList = state.tabStates[targetTab]?.currentPath ?? [];
      if (targetPathList.isNotEmpty) {
        await loadDirectory(
          targetPathList.last,
          targetTab: targetTab,
          forceRefresh: true,
        );
      } else if (state.currentTab == targetTab) {
        await refresh();
      }
    }
  }

  Future<void> downloadFileToDevice(FileItem item, String savePath) async {
    if (item.systemType == FileSystemType.local) return; // Already on device

    if (item.systemType == FileSystemType.gdrive) {
      await ref.read(gDriveServiceProvider).downloadFile(item.id, savePath);
    } else if (item.systemType == FileSystemType.onedrive) {
      await ref.read(oneDriveServiceProvider).downloadFile(item.id, savePath);
    }
  }
}

final fileManagerProvider =
    StateNotifierProvider<FileManagerNotifier, FileManagerState>((ref) {
      return FileManagerNotifier(ref);
    });
