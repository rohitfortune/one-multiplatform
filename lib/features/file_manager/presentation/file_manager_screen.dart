import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../file_manager_provider.dart';
import '../domain/file_item.dart';
import '../offline_files_provider.dart';
import '../domain/file_manager_enums.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import 'package:path/path.dart' as p;

import 'package:go_router/go_router.dart';
import '../../../ui/widgets/cloud_icons.dart';
import '../../../core/providers.dart';

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'document_scanner_screen.dart';

class FileManagerScreen extends ConsumerStatefulWidget {
  final bool isPickerMode;
  final List<SharedMediaFile> sharedFiles;
  final VoidCallback? onSharedFilesConsumed;

  const FileManagerScreen({
    super.key,
    this.isPickerMode = false,
    this.sharedFiles = const [],
    this.onSharedFilesConsumed,
  });

  @override
  ConsumerState<FileManagerScreen> createState() => _FileManagerScreenState();
}

IconData _getIconForFile(String filename) {
  final ext = filename.split('.').last.toLowerCase();
  switch (ext) {
    case 'jpg':
    case 'jpeg':
    case 'png':
    case 'gif':
      return Icons.image;
    case 'mp4':
    case 'mov':
    case 'mkv':
      return Icons.video_file;
    case 'mp3':
    case 'wav':
      return Icons.audio_file;
    case 'pdf':
      return Icons.picture_as_pdf;
    case 'doc':
    case 'docx':
    case 'txt':
      return Icons.description;
    case 'xls':
    case 'xlsx':
    case 'csv':
      return Icons.table_chart;
    case 'ppt':
    case 'pptx':
      return Icons.slideshow;
    case 'zip':
    case 'rar':
    case 'tar':
    case 'gz':
      return Icons.folder_zip;
    case 'json':
    case 'xml':
    case 'html':
    case 'dart':
      return Icons.code;
    default:
      return Icons.insert_drive_file;
  }
}

class _FileIcon extends StatelessWidget {
  final FileItem item;
  final double size;
  final ThemeData theme;

  const _FileIcon({
    required this.item,
    required this.size,
    required this.theme,
  });

  bool _isLocalImage(FileItem item) {
    if (item.systemType != FileSystemType.local || item.path == null) {
      return false;
    }
    final ext = item.name.split('.').last.toLowerCase();
    return ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'].contains(ext);
  }

  @override
  Widget build(BuildContext context) {
    if (item.isDirectory) {
      return Icon(Icons.folder, size: size, color: theme.colorScheme.primary);
    }

    if (_isLocalImage(item)) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Image.file(
          File(item.path!),
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: (size * 2).toInt(),
          errorBuilder: (context, error, stackTrace) => Icon(
            _getIconForFile(item.name),
            size: size,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Icon(
      _getIconForFile(item.name),
      size: size,
      color: theme.colorScheme.onSurfaceVariant,
    );
  }
}

class _FileManagerScreenState extends ConsumerState<FileManagerScreen> {
  final Set<FileItem> _selectedItems = {};
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _breadcrumbsScrollController = ScrollController();
  String? _lastBreadcrumbPath;
  late bool _isPickerMode;

  @override
  void initState() {
    super.initState();
    _isPickerMode = widget.isPickerMode;
  }

  @override
  void didUpdateWidget(covariant FileManagerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPickerMode != oldWidget.isPickerMode) {
      _isPickerMode = widget.isPickerMode;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _breadcrumbsScrollController.dispose();
    super.dispose();
  }

  double _calculateTextWidth(String text, TextStyle style) {
    if (text.isEmpty) return 0;
    final TextPainter textPainter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: 0, maxWidth: double.infinity);
    return textPainter.size.width;
  }

  void _toggleSelection(FileItem item) {
    setState(() {
      if (_selectedItems.contains(item)) {
        _selectedItems.remove(item);
      } else {
        _selectedItems.add(item);
      }
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedItems.clear();
    });
  }

  void _showNewFolderDialog(FileManagerNotifier notifier) async {
    final text = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => const _FileManagerInputDialog(
        title: 'New Folder',
        hintText: 'Folder name',
        actionLabel: 'Create',
      ),
    );
    if (text != null && text.isNotEmpty) {
      notifier.createFolder(text);
    }
  }

  void _showRenameDialog(FileManagerNotifier notifier, FileItem item) async {
    final text = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => _FileManagerInputDialog(
        title: 'Rename',
        hintText: 'New name',
        initialValue: item.name,
        actionLabel: 'Rename',
      ),
    );
    if (text != null && text.isNotEmpty && text != item.name) {
      notifier.renameItem(item, text);
    }
  }

  void _showCompressDialog(FileManagerNotifier notifier, List<FileItem> items) async {
    if (items.length == 1) {
      // Single item: compress immediately
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text('Compressing ${items.first.name}...'),
        ),
      );
      notifier.compressSelectedItems(items).then((_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              duration: Duration(seconds: 2),
              content: Text('Compressed successfully'),
            ),
          );
        }
      }).catchError((err) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 3),
              backgroundColor: Colors.red,
              content: Text('Compression failed: $err'),
            ),
          );
        }
      });
      _clearSelection();
      return;
    }

    // Multiple items: ask for name
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => const _FileManagerInputDialog(
        title: 'Compress Items',
        hintText: 'Archive name',
        initialValue: 'Archive',
        suffixText: '.zip',
        actionLabel: 'Compress',
      ),
    );
    if (name != null && name.isNotEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 2),
            content: Text('Compressing...'),
          ),
        );
      }
      notifier
          .compressSelectedItems(items, customArchiveName: name)
          .then((_) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  duration: Duration(seconds: 2),
                  content: Text('Compressed successfully'),
                ),
              );
            }
          })
          .catchError((err) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  duration: const Duration(seconds: 3),
                  backgroundColor: Colors.red,
                  content: Text('Compression failed: $err'),
                ),
              );
            }
          });
      _clearSelection();
    }
  }

  Future<void> _handleScanDocument(FileManagerTab currentTab) async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => DocumentScannerScreen(initialTab: currentTab),
      ),
    );
    if (result != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result)),
      );
    }
  }

  Future<void> _handleUpload(FileManagerNotifier notifier) async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (!mounted) return;
    if (result != null && result.files.isNotEmpty) {
      final validPaths = result.files
          .map((f) => f.path)
          .whereType<String>()
          .where((path) => path.isNotEmpty)
          .toList();

      if (validPaths.isEmpty) return;

      final count = validPaths.length;
      final uploadMsg = count == 1 ? 'Uploading file...' : 'Uploading $count files...';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(uploadMsg),
        ),
      );
      try {
        await notifier.uploadFilesFromDevice(validPaths);
        if (!mounted) return;
        final completeMsg =
            count == 1 ? 'Upload complete' : 'Uploaded $count files successfully';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text(completeMsg),
          ),
        );
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 3),
            content: Text('Upload failed: $e'),
          ),
        );
      }
    }
  }

  Future<void> _handleShare(
    FileManagerNotifier notifier,
    List<FileItem> items,
  ) async {
    if (items.isEmpty) return;

    final bool isLocal = items.first.systemType == FileSystemType.local;

    if (isLocal) {
      // Local files don't have links, just share them directly
      _executeShare(notifier, items, asLink: false);
      return;
    }

    // Cloud files: ask user how to share
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(16.0),
                child: Text(
                  'Share Options',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.link),
                title: const Text('Share Web Link'),
                subtitle: const Text('Anyone with the link can view'),
                onTap: () {
                  Navigator.pop(context);
                  _executeShare(notifier, items, asLink: true);
                },
              ),
              ListTile(
                leading: const Icon(Icons.file_copy),
                title: const Text('Share Actual File'),
                subtitle: const Text('Downloads the file first'),
                onTap: () {
                  Navigator.pop(context);
                  _executeShare(notifier, items, asLink: false);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _executeShare(
    FileManagerNotifier notifier,
    List<FileItem> items, {
    required bool asLink,
  }) async {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(
          asLink ? 'Generating links...' : 'Preparing files for sharing...',
        ),
      ),
    );
    try {
      if (asLink) {
        final links = await notifier.shareItemsAsLinks(items);
        if (!mounted) return;
        if (links.isNotEmpty) {
          await Share.share(links.join('\n'));
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              duration: Duration(seconds: 2),
              content: Text('No links could be generated.'),
            ),
          );
        }
      } else {
        final filePaths = await notifier.shareItemsAsFiles(items);
        if (!mounted) return;
        if (filePaths.isNotEmpty) {
          final xFiles = filePaths.map((path) => XFile(path)).toList();
          await Share.shareXFiles(xFiles);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              duration: Duration(seconds: 2),
              content: Text('No files to share.'),
            ),
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text('Share failed: $e'),
        ),
      );
    }
  }

  void _showFileInfo(BuildContext context, FileItem item) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _FileIcon(item: item, size: 32, theme: Theme.of(context)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'File Properties',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _buildInfoRow('Name', item.name),
                _buildInfoRow(
                  'Type',
                  item.isDirectory
                      ? 'Folder'
                      : ('${item.name.split('.').last.toUpperCase()} File'),
                ),

                if (!item.isDirectory)
                  _buildInfoRow(
                    'Size',
                    '${item.size} bytes (${(item.size / 1024).toStringAsFixed(2)} KB)',
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12.0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(
                          width: 100,
                          child: Text(
                            'Size',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        Expanded(
                          child: FutureBuilder<int>(
                            future: ref
                                .read(fileManagerProvider.notifier)
                                .calculateItemSize(item),
                            builder: (context, snapshot) {
                              if (snapshot.connectionState ==
                                  ConnectionState.waiting) {
                                return const Text('Calculating...');
                              }
                              if (snapshot.hasData) {
                                if (snapshot.data == -1) {
                                  return const Text(
                                    'Not available for cloud folders',
                                  );
                                }
                                return Text(
                                  '${snapshot.data} bytes (${(snapshot.data! / 1024).toStringAsFixed(2)} KB)',
                                );
                              }
                              return const Text('Error calculating size');
                            },
                          ),
                        ),
                      ],
                    ),
                  ),

                _buildInfoRow(
                  'Modified',
                  item.modifiedAt?.toString() ?? 'Unknown',
                ),
                _buildInfoRow('Storage', item.systemType.name.toUpperCase()),
                if (item.path != null) _buildInfoRow('Path', item.path!),
                if (item.isAvailableOffline)
                  _buildInfoRow('Offline Path', item.localOfflinePath ?? ''),
                const SizedBox(height: 16),
                Center(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  void _showStorageSpaceDialog(
    BuildContext context,
    FileManagerNotifier notifier,
    FileManagerTab tab,
  ) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text('Storage Space (${tab.name.toUpperCase()})'),
          content: FutureBuilder<Map<String, int>>(
            future: notifier.getStorageSpace(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                  height: 100,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return Text('Failed to load storage space: ${snapshot.error}');
              }
              final data = snapshot.data;
              if (data == null || data['total'] == 0) {
                return const Text('Storage space info not available.');
              }
              final total = data['total']!;
              final used = data['used']!;
              final available = data['available']!;

              String formatBytes(int bytes) {
                if (bytes < 1024) return '$bytes B';
                if (bytes < 1024 * 1024) {
                  return '${(bytes / 1024).toStringAsFixed(2)} KB';
                }
                if (bytes < 1024 * 1024 * 1024) {
                  return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
                }
                return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
              }

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Total: ${formatBytes(total)}'),
                  const SizedBox(height: 8),
                  Text('Used: ${formatBytes(used)}'),
                  const SizedBox(height: 8),
                  Text('Available: ${formatBytes(available)}'),
                  const SizedBox(height: 16),
                  LinearProgressIndicator(value: total == 0 ? 0 : used / total),
                ],
              );
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  void _showActionBottomSheet(
    BuildContext context,
    FileManagerState state,
    FileManagerNotifier notifier,
  ) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (state.clipboard.isNotEmpty)
                ListTile(
                  leading: Icon(
                    state.isMove ? Icons.drive_file_move : Icons.paste,
                  ),
                  title: Text(
                    state.isMove
                        ? 'Move Here (${state.clipboard.length})'
                        : 'Paste (${state.clipboard.length})',
                  ),
                  onTap: () async {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        duration: const Duration(seconds: 2),
                        content: Text(
                          state.isMove ? 'Moving...' : 'Pasting...',
                        ),
                      ),
                    );
                    await notifier.pasteClipboard();
                  },
                ),
              if (state.clipboard.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.clear),
                  title: const Text('Clear Clipboard'),
                  onTap: () {
                    Navigator.pop(context);
                    notifier.setClipboard([]);
                  },
                ),
              if (state.clipboard.isNotEmpty) const Divider(),
              ListTile(
                leading: const Icon(Icons.document_scanner_outlined),
                title: const Text('Scan Document'),
                onTap: () {
                  Navigator.pop(context);
                  _handleScanDocument(state.currentTab);
                },
              ),
              ListTile(
                leading: const Icon(Icons.upload_file),
                title: const Text('Upload File'),
                onTap: () {
                  Navigator.pop(context);
                  _handleUpload(notifier);
                },
              ),
              ListTile(
                leading: const Icon(Icons.create_new_folder),
                title: const Text('New Folder'),
                onTap: () {
                  Navigator.pop(context);
                  _showNewFolderDialog(notifier);
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.storage),
                title: const Text('Storage Space'),
                onTap: () {
                  Navigator.pop(context);
                  _showStorageSpaceDialog(context, notifier, state.currentTab);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fileManagerProvider);
    final notifier = ref.read(fileManagerProvider.notifier);
    final theme = Theme.of(context);
    final isSelectionMode = _selectedItems.isNotEmpty;

    return PopScope(
      canPop: state.currentPath.length <= 1,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (state.currentPath.length > 1) {
          final target = state.currentPath[state.currentPath.length - 2];
          notifier.navigateUp(target);
        }
      },
      child: Scaffold(
        floatingActionButton: isSelectionMode || _isPickerMode
            ? null
            : FloatingActionButton(
                heroTag: 'main_fab',
                onPressed: () =>
                    _showActionBottomSheet(context, state, notifier),
                child: const Icon(Icons.add, size: 28, weight: 700),
              ),
        bottomNavigationBar: _isPickerMode
            ? _buildPickerBottomBar(context, notifier)
            : null,
        body: SafeArea(
          bottom: false,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (velocity.abs() > 300) {
                final currentTab = state.currentTab;
                const tabs = [
                  FileManagerTab.local,
                  FileManagerTab.gDrive,
                  FileManagerTab.oneDrive,
                ];
                final currentIndex = tabs.indexOf(currentTab);

                if (velocity < 0) {
                  // swipe left -> next tab
                  if (currentIndex < tabs.length - 1) {
                    notifier.switchTab(tabs[currentIndex + 1]);
                  }
                } else {
                  // swipe right -> previous tab
                  if (currentIndex > 0) {
                    notifier.switchTab(tabs[currentIndex - 1]);
                  } else {
                    // if at the first tab (local), swipe right pops to home screen
                    if (Navigator.of(context).canPop()) {
                      Navigator.of(context).pop();
                    }
                  }
                }
              }
            },
            child: Column(
              children: [
                // Custom top bar
                Container(
                  height: kToolbarHeight,
                  color: isSelectionMode
                      ? theme.colorScheme.primaryContainer
                      : null,
                  child: isSelectionMode
                      ? Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.close),
                              onPressed: _clearSelection,
                            ),
                            Text(
                              '${_selectedItems.length}',
                              style: theme.textTheme.titleMedium,
                            ),
                            Expanded(
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                reverse: true,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.select_all),
                                      onPressed: () {
                                        final items =
                                            state
                                                .tabStates[state.currentTab]
                                                ?.items
                                                .valueOrNull ??
                                            [];
                                        setState(() {
                                          _selectedItems.addAll(items);
                                        });
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.copy),
                                      onPressed: () {
                                        notifier.setClipboard(
                                          _selectedItems.toList(),
                                          isMove: false,
                                        );
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            duration: const Duration(
                                              seconds: 2,
                                            ),
                                            content: Text(
                                              'Copied ${_selectedItems.length} items',
                                            ),
                                          ),
                                        );
                                        _clearSelection();
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.drive_file_move),
                                      onPressed: () {
                                        notifier.setClipboard(
                                          _selectedItems.toList(),
                                          isMove: true,
                                        );
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            duration: const Duration(
                                              seconds: 2,
                                            ),
                                            content: Text(
                                              'Added ${_selectedItems.length} items to Move clipboard',
                                            ),
                                          ),
                                        );
                                        _clearSelection();
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.share),
                                      onPressed: () {
                                        _handleShare(
                                          notifier,
                                          _selectedItems.toList(),
                                        );
                                        _clearSelection();
                                      },
                                    ),
                                    if (state.currentTab ==
                                        FileManagerTab.local)
                                      IconButton(
                                        icon: const Icon(Icons.archive),
                                        onPressed: () {
                                          _showCompressDialog(
                                            notifier,
                                            _selectedItems.toList(),
                                          );
                                        },
                                      ),
                                    IconButton(
                                      icon: const Icon(Icons.delete),
                                      onPressed: () {
                                        notifier.trashItems(
                                          _selectedItems.toList(),
                                        );
                                        _clearSelection();
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        )
                      : SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minWidth: MediaQuery.of(context).size.width,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                if (Navigator.of(context).canPop())
                                  IconButton(
                                    iconSize: 26,
                                    icon: const Icon(Icons.arrow_back),
                                    color: theme.colorScheme.primary,
                                    tooltip: 'Back',
                                    onPressed: () =>
                                        Navigator.of(context).pop(),
                                  ),
                                _TabButton(
                                  title: 'Local',
                                  icon: const Icon(Icons.smartphone),
                                  isSelected:
                                      state.currentTab == FileManagerTab.local,
                                  onTap: () =>
                                      notifier.switchTab(FileManagerTab.local),
                                ),
                                _TabButton(
                                  title: 'Google Drive',
                                  icon: const GDriveIcon(),
                                  isSelected:
                                      state.currentTab == FileManagerTab.gDrive,
                                  onTap: () =>
                                      notifier.switchTab(FileManagerTab.gDrive),
                                ),
                                _TabButton(
                                  title: 'OneDrive',
                                  icon: const OneDriveIcon(size: 30),
                                  isSelected:
                                      state.currentTab ==
                                      FileManagerTab.oneDrive,
                                  onTap: () => notifier.switchTab(
                                    FileManagerTab.oneDrive,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: 8.0,
                  ),
                  color: theme.colorScheme.surface,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final textStyle =
                          theme.textTheme.bodyLarge ??
                          const TextStyle(fontSize: 16);
                      final textWidth = _calculateTextWidth(
                        _searchController.text,
                        textStyle,
                      );

                      // Base padding for TextField: prefixIcon (~48) + contentPadding (~32) + extra buffer (~16) = ~96
                      const searchBarPadding = 96.0;
                      final requiredSearchWidth = textWidth + searchBarPadding;

                      // Gap between search bar and actions
                      const gapWidth = 8.0;
                      final availableForIcons =
                          constraints.maxWidth - requiredSearchWidth - gapWidth;

                      // Each icon button is roughly 48 pixels wide
                      const iconWidth = 48.0;
                      final maxIcons = (availableForIcons / iconWidth).floor();

                      final actions = <Widget>[];

                      if (state.currentTab == FileManagerTab.local) {
                        if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
                          final wifiService =
                              ref.watch(wifiTransferServiceProvider);
                          actions.add(
                            ValueListenableBuilder<int>(
                              valueListenable: wifiService.sessionVersion,
                              builder: (context, _, _) {
                                final active = wifiService.isRunning;
                                return IconButton(
                                  icon: Icon(
                                    Icons.wifi_tethering,
                                    color: active ? Colors.green : null,
                                  ),
                                  tooltip: active
                                      ? 'WiFi Transfer (Running)'
                                      : 'WiFi Transfer',
                                  onPressed: () => context
                                      .push('/file-manager/wifi-transfer'),
                                );
                              },
                            ),
                          );
                        }
                        actions.add(
                          IconButton(
                            icon: const Icon(Icons.recycling),
                            tooltip: 'Recycle Bin',
                            onPressed: () => context.push('/file-manager/trash'),
                          ),
                        );
                      }
                      actions.add(
                        PopupMenuButton<FileManagerSortOption>(
                          icon: const Icon(Icons.sort),
                          onSelected: (val) => notifier.setSortOption(val),
                          itemBuilder: (context) => [
                            PopupMenuItem(
                              value: FileManagerSortOption.name,
                              child: Text(
                                'Name ${state.sortOption == FileManagerSortOption.name ? (state.sortAscending ? "↑" : "↓") : ""}',
                              ),
                            ),
                            PopupMenuItem(
                              value: FileManagerSortOption.date,
                              child: Text(
                                'Date ${state.sortOption == FileManagerSortOption.date ? (state.sortAscending ? "↑" : "↓") : ""}',
                              ),
                            ),
                            PopupMenuItem(
                              value: FileManagerSortOption.size,
                              child: Text(
                                'Size ${state.sortOption == FileManagerSortOption.size ? (state.sortAscending ? "↑" : "↓") : ""}',
                              ),
                            ),
                            PopupMenuItem(
                              value: FileManagerSortOption.type,
                              child: Text(
                                'Type ${state.sortOption == FileManagerSortOption.type ? (state.sortAscending ? "↑" : "↓") : ""}',
                              ),
                            ),
                          ],
                        ),
                      );

                      final visibleActions = actions.length <= maxIcons
                          ? actions
                          : actions.sublist(
                              actions.length -
                                  maxIcons.clamp(0, actions.length),
                            );

                      // Ensure search controller has the latest query if it was reset externally
                      if (_searchController.text != state.searchQuery) {
                        // Updating text causes cursor reset, so we only do it if they differ
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (_searchController.text != state.searchQuery) {
                            _searchController.text = state.searchQuery;
                          }
                        });
                      }

                      return Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              decoration: InputDecoration(
                                hintText: 'Search files...',
                                prefixIcon: const Icon(Icons.search),
                                isDense: true,
                                filled: true,
                                fillColor:
                                    theme.colorScheme.surfaceContainerHigh,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: BorderSide.none,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                  horizontal: 16,
                                ),
                              ),
                              onChanged: (val) {
                                notifier.setSearchQuery(val);
                                // Trigger rebuild to recalculate width
                                setState(() {});
                              },
                            ),
                          ),
                          if (visibleActions.isNotEmpty)
                            const SizedBox(width: 8),
                          ...visibleActions,
                        ],
                      );
                    },
                  ),
                ),
                _buildBreadcrumbs(state, notifier, theme),
                Expanded(
                  child: state.processedItems.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (err, st) {
                      final errorMsg = err.toString();
                      if (errorMsg.contains("Not connected to")) {
                        return Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.cloud_off,
                                size: 64,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                errorMsg,
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 24),
                              FilledButton.icon(
                                onPressed: () =>
                                    notifier.connectCloud(state.currentTab),
                                icon: const Icon(Icons.link),
                                label: const Text("Connect Account"),
                              ),
                            ],
                          ),
                        );
                      }
                      ref.read(crashReportingProvider).logError(err, st);
                      return Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Text("Failed to load data", textAlign: TextAlign.center),
                            const SizedBox(height: 16),
                            ElevatedButton(
                              onPressed: () => notifier.refresh(),
                              child: const Text("Retry"),
                            ),
                          ],
                        ),
                      );
                    },
                    data: (items) {
                      if (items.isEmpty) {
                        return const Center(child: Text("Empty Folder"));
                      }
                      if (state.viewMode == FileManagerViewMode.grid) {
                        return RefreshIndicator(
                          onRefresh: () => notifier.refresh(),
                          child: GridView.builder(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.only(
                              left: 8.0,
                              right: 8.0,
                              top: 8.0,
                              bottom: 88.0 + MediaQuery.paddingOf(context).bottom,
                            ),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  crossAxisSpacing: 8,
                                  mainAxisSpacing: 8,
                                  childAspectRatio: 0.8,
                                ),
                            itemCount: items.length,
                            itemBuilder: (context, index) {
                              final item = items[index];
                              final isSelected = _selectedItems.contains(item);
                              final isProcessing =
                                  item.path != null &&
                                  state.processingPaths.contains(item.path);

                              return Opacity(
                                opacity: isProcessing ? 0.5 : 1.0,
                                child: GestureDetector(
                                  onLongPress: isProcessing
                                      ? null
                                      : () => _toggleSelection(item),
                                  onTap: isProcessing
                                      ? null
                                      : () async {
                                          if (isSelectionMode) {
                                            _toggleSelection(item);
                                          } else if (item.isDirectory) {
                                            notifier.loadDirectory(item);
                                          } else {
                                            if (item.systemType ==
                                                    FileSystemType.local &&
                                                item.path != null) {
                                              try {
                                                final result =
                                                    await OpenFilex.open(
                                                      item.path!,
                                                    );
                                                if (result.type !=
                                                        ResultType.done &&
                                                    context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      duration: const Duration(
                                                        seconds: 2,
                                                      ),
                                                      content: Text(
                                                        result.message,
                                                      ),
                                                    ),
                                                  );
                                                }
                                              } catch (e) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      duration: const Duration(
                                                        seconds: 2,
                                                      ),
                                                      content: Text(
                                                        'Failed to open file: $e',
                                                      ),
                                                    ),
                                                  );
                                                }
                                              }
                                            } else if (item
                                                    .isAvailableOffline &&
                                                item.localOfflinePath != null) {
                                              try {
                                                final openPath = await ref
                                                    .read(offlineFilesProvider.notifier)
                                                    .prepareOfflineFileForOpening(
                                                      item.localOfflinePath!,
                                                    );
                                                final result =
                                                    await OpenFilex.open(
                                                      openPath,
                                                    );
                                                if (result.type !=
                                                        ResultType.done &&
                                                    context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      duration: const Duration(
                                                        seconds: 2,
                                                      ),
                                                      content: Text(
                                                        result.message,
                                                      ),
                                                    ),
                                                  );
                                                }
                                              } catch (e) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      duration: const Duration(
                                                        seconds: 2,
                                                      ),
                                                      content: Text(
                                                        'Failed to prepare offline file: $e',
                                                      ),
                                                    ),
                                                  );
                                                }
                                              }
                                            } else {
                                              try {
                                                final tempDir =
                                                    await getTemporaryDirectory();
                                                final tempPath =
                                                    '${tempDir.path}/${item.id}_${item.name}';
                                                final file = File(tempPath);
                                                if (!await file.exists()) {
                                                  if (context.mounted) {
                                                    ScaffoldMessenger.of(
                                                      context,
                                                    ).showSnackBar(
                                                      SnackBar(
                                                        duration:
                                                            const Duration(
                                                              seconds: 2,
                                                            ),
                                                        content: Text(
                                                          'Downloading ${item.name}...',
                                                        ),
                                                      ),
                                                    );
                                                  }
                                                  await notifier
                                                      .downloadFileToDevice(
                                                        item,
                                                        tempPath,
                                                      );
                                                }
                                                final result =
                                                    await OpenFilex.open(
                                                      tempPath,
                                                    );
                                                if (result.type !=
                                                        ResultType.done &&
                                                    context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      duration: const Duration(
                                                        seconds: 2,
                                                      ),
                                                      content: Text(
                                                        result.message,
                                                      ),
                                                    ),
                                                  );
                                                }
                                              } catch (e) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      duration: const Duration(
                                                        seconds: 2,
                                                      ),
                                                      content: Text(
                                                        'Failed to open: $e',
                                                      ),
                                                    ),
                                                  );
                                                }
                                              }
                                            }
                                          }
                                        },
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? theme.colorScheme.primaryContainer
                                          : theme
                                                .colorScheme
                                                .surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(12),
                                      border: isSelected
                                          ? Border.all(
                                              color: theme.colorScheme.primary,
                                              width: 2,
                                            )
                                          : null,
                                    ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Stack(
                                          children: [
                                            _FileIcon(
                                              item: item,
                                              size: 48,
                                              theme: theme,
                                            ),
                                            if (isProcessing)
                                              const Positioned.fill(
                                                child: Center(
                                                  child: SizedBox(
                                                    width: 24,
                                                    height: 24,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                            if (item.isAvailableOffline)
                                              Positioned(
                                                right: 0,
                                                bottom: 0,
                                                child: Icon(
                                                  Icons.offline_pin,
                                                  size: 16,
                                                  color:
                                                      theme.colorScheme.primary,
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4.0,
                                          ),
                                          child: Text(
                                            item.name,
                                            textAlign: TextAlign.center,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        );
                      }

                      return RefreshIndicator(
                        onRefresh: () => notifier.refresh(),
                        child: ListView.builder(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.only(
                            bottom: 88.0 + MediaQuery.paddingOf(context).bottom,
                          ),
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final item = items[index];
                            final isSelected = _selectedItems.contains(item);
                            final isProcessing =
                                item.path != null &&
                                state.processingPaths.contains(item.path);
                            final inRecent =
                                state.currentPath.isNotEmpty &&
                                state.currentPath.last.id == 'recent';

                            return Opacity(
                              opacity: isProcessing ? 0.5 : 1.0,
                              child: ListTile(
                                selected: isSelected,
                                selectedTileColor: theme
                                    .colorScheme
                                    .primaryContainer
                                    .withValues(alpha: 0.3),
                                leading: isSelectionMode
                                    ? Checkbox(
                                        value: isSelected,
                                        onChanged: (_) =>
                                            _toggleSelection(item),
                                      )
                                    : _FileIcon(
                                        item: item,
                                        size: 24,
                                        theme: theme,
                                      ),
                                title: Text(item.name),
                                subtitle: item.isDirectory
                                    ? null
                                    : Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            '${(item.size / 1024).toStringAsFixed(2)} KB',
                                          ),
                                          if (item.isAvailableOffline) ...[
                                            const SizedBox(width: 8),
                                            Icon(
                                              Icons.offline_pin,
                                              size: 14,
                                              color: theme.colorScheme.primary,
                                            ),
                                          ],
                                        ],
                                      ),
                                trailing: isProcessing
                                    ? const SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : isSelectionMode
                                    ? null
                                    : PopupMenuButton<String>(
                                        onSelected: (value) async {
                                          switch (value) {
                                            case 'rename':
                                              _showRenameDialog(notifier, item);
                                              break;
                                            case 'trash':
                                              notifier.trashItems([item]);
                                              break;
                                            case 'share':
                                              _handleShare(notifier, [item]);
                                              break;
                                            case 'copy':
                                              notifier.setClipboard([
                                                item,
                                              ], isMove: false);
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(
                                                  duration: const Duration(
                                                    seconds: 2,
                                                  ),
                                                  content: Text(
                                                    'Copied ${item.name}',
                                                  ),
                                                ),
                                              );
                                              break;
                                            case 'move':
                                              notifier.setClipboard([
                                                item,
                                              ], isMove: true);
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(
                                                  duration: const Duration(
                                                    seconds: 2,
                                                  ),
                                                  content: Text(
                                                    'Added ${item.name} to Move clipboard',
                                                  ),
                                                ),
                                              );
                                              break;
                                            case 'download':
                                              try {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      duration: const Duration(
                                                        seconds: 2,
                                                      ),
                                                      content: Text(
                                                        'Downloading ${item.name}...',
                                                      ),
                                                    ),
                                                  );
                                                }
                                                Directory? downloadDir;
                                                if (Platform.isAndroid) {
                                                  downloadDir = Directory(
                                                    '/storage/emulated/0/Download',
                                                  );
                                                  if (!await downloadDir
                                                      .exists()) {
                                                    downloadDir =
                                                        await getExternalStorageDirectory() ??
                                                        await getApplicationDocumentsDirectory();
                                                  }
                                                } else {
                                                  downloadDir =
                                                      await getDownloadsDirectory() ??
                                                      await getApplicationDocumentsDirectory();
                                                }
                                                final safeName = p.basename(
                                                  item.name.replaceAll(
                                                    '\\',
                                                    '/',
                                                  ),
                                                );
                                                final targetPath = p.join(
                                                  downloadDir.path,
                                                  safeName,
                                                );
                                                await notifier
                                                    .downloadFileToDevice(
                                                      item,
                                                      targetPath,
                                                    );
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      duration: const Duration(
                                                        seconds: 2,
                                                      ),
                                                      content: Text(
                                                        'Downloaded to ${p.basename(targetPath)}',
                                                      ),
                                                    ),
                                                  );
                                                }
                                              } catch (e) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      duration: const Duration(
                                                        seconds: 3,
                                                      ),
                                                      backgroundColor:
                                                          Colors.red,
                                                      content: Text(
                                                        'Download failed: $e',
                                                      ),
                                                    ),
                                                  );
                                                }
                                              }
                                              break;
                                            case 'make_offline':
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(
                                                  duration: const Duration(
                                                    seconds: 2,
                                                  ),
                                                  content: Text(
                                                    'Making ${item.name} available offline...',
                                                  ),
                                                ),
                                              );
                                              ref
                                                  .read(
                                                    offlineFilesProvider
                                                        .notifier,
                                                  )
                                                  .makeOffline(item);
                                              break;
                                            case 'remove_offline':
                                              ref
                                                  .read(
                                                    offlineFilesProvider
                                                        .notifier,
                                                  )
                                                  .removeOffline(item);
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(
                                                  duration: const Duration(
                                                    seconds: 2,
                                                  ),
                                                  content: Text(
                                                    'Removed ${item.name} from offline files.',
                                                  ),
                                                ),
                                              );
                                              break;
                                            case 'compress':
                                              _showCompressDialog(notifier, [
                                                item,
                                              ]);
                                              break;
                                            case 'extract':
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(
                                                  duration: const Duration(
                                                    seconds: 2,
                                                  ),
                                                  content: Text(
                                                    'Extracting ${item.name}...',
                                                  ),
                                                ),
                                              );
                                              await notifier.extractArchive(
                                                item,
                                              );
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  const SnackBar(
                                                    duration: Duration(
                                                      seconds: 2,
                                                    ),
                                                    content: Text(
                                                      'Extracted successfully',
                                                    ),
                                                  ),
                                                );
                                              }
                                              break;
                                            case 'info':
                                              _showFileInfo(context, item);
                                              break;
                                            case 'go_to_location':
                                              if (item.path != null) {
                                                notifier.jumpToLocalPath(
                                                  p.dirname(item.path!),
                                                );
                                              }
                                              break;
                                          }
                                        },
                                        itemBuilder: (context) => [
                                          if (inRecent &&
                                              item.systemType ==
                                                  FileSystemType.local)
                                            const PopupMenuItem(
                                              value: 'go_to_location',
                                              child: Text('Go to Location'),
                                            ),
                                          const PopupMenuItem(
                                            value: 'info',
                                            child: Text('Properties / Info'),
                                          ),
                                          const PopupMenuItem(
                                            value: 'rename',
                                            child: Text('Rename'),
                                          ),
                                          const PopupMenuItem(
                                            value: 'copy',
                                            child: Text('Copy'),
                                          ),
                                          const PopupMenuItem(
                                            value: 'move',
                                            child: Text('Move'),
                                          ),
                                          if (!item.isDirectory &&
                                              item.systemType !=
                                                  FileSystemType.local)
                                            const PopupMenuItem(
                                              value: 'download',
                                              child: Text('Download to device'),
                                            ),
                                          if (!item.isDirectory &&
                                              item.systemType !=
                                                  FileSystemType.local)
                                            PopupMenuItem(
                                              value: item.isAvailableOffline
                                                  ? 'remove_offline'
                                                  : 'make_offline',
                                              child: Text(
                                                item.isAvailableOffline
                                                    ? 'Remove from offline'
                                                    : 'Make available offline',
                                              ),
                                            ),
                                          if (item.systemType ==
                                                  FileSystemType.local &&
                                              (item.isDirectory ||
                                                  !item.name
                                                      .toLowerCase()
                                                      .endsWith('.zip')))
                                            const PopupMenuItem(
                                              value: 'compress',
                                              child: Text('Compress'),
                                            ),
                                          if (item.systemType ==
                                                  FileSystemType.local &&
                                              item.name.toLowerCase().endsWith(
                                                '.zip',
                                              ))
                                            const PopupMenuItem(
                                              value: 'extract',
                                              child: Text('Extract'),
                                            ),
                                          const PopupMenuItem(
                                            value: 'share',
                                            child: Text('Share'),
                                          ),
                                          const PopupMenuItem(
                                            value: 'trash',
                                            child: Text(
                                              'Move to Trash',
                                              style: TextStyle(
                                                color: Colors.red,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                onLongPress: isProcessing
                                    ? null
                                    : () {
                                        _toggleSelection(item);
                                      },
                                onTap: isProcessing
                                    ? null
                                    : () async {
                                        if (isSelectionMode) {
                                          _toggleSelection(item);
                                        } else if (item.isDirectory) {
                                          notifier.loadDirectory(item);
                                        } else {
                                          if (item.systemType ==
                                                  FileSystemType.local &&
                                              item.path != null) {
                                            try {
                                              final result = await OpenFilex.open(
                                                item.path!,
                                              );
                                              if (result.type !=
                                                  ResultType.done) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      duration: const Duration(
                                                        seconds: 2,
                                                      ),
                                                      content: Text(
                                                        result.message,
                                                      ),
                                                    ),
                                                  );
                                                }
                                              }
                                            } catch (e) {
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  SnackBar(
                                                    duration: const Duration(
                                                      seconds: 2,
                                                    ),
                                                    content: Text(
                                                      'Failed to open file: $e',
                                                    ),
                                                  ),
                                                );
                                              }
                                            }
                                          } else if (item.isAvailableOffline &&
                                              item.localOfflinePath != null) {
                                            try {
                                              final openPath = await ref
                                                  .read(offlineFilesProvider.notifier)
                                                  .prepareOfflineFileForOpening(
                                                    item.localOfflinePath!,
                                                  );
                                              final result = await OpenFilex.open(
                                                openPath,
                                              );
                                              if (result.type !=
                                                  ResultType.done) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      duration: const Duration(
                                                        seconds: 2,
                                                      ),
                                                      content: Text(
                                                        result.message,
                                                      ),
                                                    ),
                                                  );
                                                }
                                              }
                                            } catch (e) {
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  SnackBar(
                                                    duration: const Duration(
                                                      seconds: 2,
                                                    ),
                                                    content: Text(
                                                      'Failed to prepare offline file: $e',
                                                    ),
                                                  ),
                                                );
                                              }
                                            }
                                          } else {
                                            try {
                                              final tempDir =
                                                  await getTemporaryDirectory();
                                              final tempPath =
                                                  '${tempDir.path}/${item.id}_${item.name}';
                                              final file = File(tempPath);
                                              if (!await file.exists()) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      duration: const Duration(
                                                        seconds: 2,
                                                      ),
                                                      content: Text(
                                                        'Downloading ${item.name}...',
                                                      ),
                                                    ),
                                                  );
                                                }
                                                await notifier
                                                    .downloadFileToDevice(
                                                      item,
                                                      tempPath,
                                                    );
                                              }
                                              final result =
                                                  await OpenFilex.open(
                                                    tempPath,
                                                  );
                                              if (result.type !=
                                                  ResultType.done) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      duration: const Duration(
                                                        seconds: 2,
                                                      ),
                                                      content: Text(
                                                        result.message,
                                                      ),
                                                    ),
                                                  );
                                                }
                                              }
                                            } catch (e) {
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(
                                                  context,
                                                ).showSnackBar(
                                                  SnackBar(
                                                    duration: const Duration(
                                                      seconds: 2,
                                                    ),
                                                    content: Text(
                                                      'Failed to open: $e',
                                                    ),
                                                  ),
                                                );
                                              }
                                            }
                                          }
                                        }
                                      },
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPickerBottomBar(
    BuildContext context,
    FileManagerNotifier notifier,
  ) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(top: BorderSide(color: theme.dividerColor)),
        ),
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.create_new_folder),
              tooltip: 'New Folder',
              onPressed: () => _showNewFolderDialog(notifier),
            ),
            const Spacer(),
            TextButton(
              onPressed: () {
                ReceiveSharingIntent.instance.reset();
                setState(() {
                  _isPickerMode = false;
                });
                widget.onSharedFilesConsumed?.call();
                if (Navigator.of(context).canPop()) {
                  context.pop();
                }
              },
              child: const Text('Cancel'),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: () async {
                if (widget.sharedFiles.isEmpty) return;

                showDialog(
                  context: context,
                  barrierDismissible: false,
                  useSafeArea: false,
                  builder: (_) => Scaffold(
                    body: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: 24),
                          Text(
                            'Saving files...',
                            style: theme.textTheme.titleLarge,
                          ),
                        ],
                      ),
                    ),
                  ),
                );

                try {
                  for (final file in widget.sharedFiles) {
                    await notifier.uploadFileFromDevice(file.path);

                    // Cleanup cached shared file to free space
                    final ioFile = File(file.path);
                    if (await ioFile.exists()) {
                      await ioFile.delete();
                    }
                  }
                  ReceiveSharingIntent.instance.reset(); // clear intent

                  if (context.mounted) {
                    Navigator.of(context).pop(); // dismiss loading
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Files saved successfully!'),
                      ),
                    );
                    setState(() {
                      _isPickerMode = false;
                    });
                    widget.onSharedFilesConsumed?.call();
                  }
                } catch (e) {
                  if (context.mounted) {
                    Navigator.of(context).pop();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Failed to save: $e')),
                    );
                  }
                }
              },
              icon: const Icon(Icons.save_alt),
              label: const Text('Save Here'),
            ),
          ],
        ),
      ),
    );
  }

  IconData _getRootIcon(FileManagerTab tab) {
    switch (tab) {
      case FileManagerTab.local:
        return Icons.smartphone_rounded;
      case FileManagerTab.gDrive:
        return Icons.cloud_rounded;
      case FileManagerTab.oneDrive:
        return Icons.cloud_queue_rounded;
    }
  }

  Widget _buildBreadcrumbs(
    FileManagerState state,
    FileManagerNotifier notifier,
    ThemeData theme,
  ) {
    final currentPathStr = state.currentPath.map((e) => e.id).join('/');
    if (state.currentPath.isNotEmpty && currentPathStr != _lastBreadcrumbPath) {
      _lastBreadcrumbPath = currentPathStr;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_breadcrumbsScrollController.hasClients &&
            _breadcrumbsScrollController.position.hasContentDimensions) {
          _breadcrumbsScrollController.animateTo(
            _breadcrumbsScrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      });
    }

    final rootIcon = _getRootIcon(state.currentTab);

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      height: 42,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
          width: 1,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Row(
        children: [
          Tooltip(
            message: state.viewMode == FileManagerViewMode.list
                ? 'Switch to Grid View'
                : 'Switch to List View',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () {
                  notifier.setViewMode(
                    state.viewMode == FileManagerViewMode.list
                        ? FileManagerViewMode.grid
                        : FileManagerViewMode.list,
                  );
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.all(5.0),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    state.viewMode == FileManagerViewMode.list
                        ? Icons.grid_view_rounded
                        : Icons.view_list_rounded,
                    size: 17,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ),
          ),
          Container(
            width: 1,
            height: 18,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
          if (state.currentPath.isNotEmpty)
            Expanded(
              child: ListView.separated(
                controller: _breadcrumbsScrollController,
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: state.currentPath.length,
                separatorBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.0),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                  ),
                ),
                itemBuilder: (context, index) {
                  final item = state.currentPath[index];
                  final isLast = index == state.currentPath.length - 1;

                  if (isLast) {
                    return Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: theme.colorScheme.primary.withValues(alpha: 0.22),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            index == 0 ? rootIcon : Icons.folder_open_rounded,
                            size: 14,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            item.name,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: theme.colorScheme.primary,
                              letterSpacing: 0.1,
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  return Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => notifier.navigateUp(item),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (index == 0) ...[
                              Icon(
                                rootIcon,
                                size: 14,
                                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                              ),
                              const SizedBox(width: 4),
                            ],
                            Text(
                              item.name,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  final String title;
  final Widget icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _TabButton({
    required this.title,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isSelected
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;

    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: isSelected
                  ? theme.colorScheme.primary
                  : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: Tooltip(
          message: title,
          child: IconTheme(
            data: IconThemeData(color: color, size: 24),
            child: icon,
          ),
        ),
      ),
    );
  }
}

class _FileManagerInputDialog extends StatefulWidget {
  final String title;
  final String hintText;
  final String? initialValue;
  final String? suffixText;
  final String actionLabel;

  const _FileManagerInputDialog({
    required this.title,
    required this.hintText,
    this.initialValue,
    this.suffixText,
    required this.actionLabel,
  });

  @override
  State<_FileManagerInputDialog> createState() => _FileManagerInputDialogState();
}

class _FileManagerInputDialogState extends State<_FileManagerInputDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isNotEmpty) {
      Navigator.pop(context, text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: TextField(
          controller: _controller,
          decoration: InputDecoration(
            hintText: widget.hintText,
            suffixText: widget.suffixText,
          ),
          autofocus: true,
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _submit,
          child: Text(widget.actionLabel),
        ),
      ],
    );
  }
}
