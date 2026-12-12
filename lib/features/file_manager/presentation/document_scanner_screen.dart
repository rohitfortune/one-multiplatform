import 'dart:async';
import 'dart:io' show Platform;

import 'package:camera/camera.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';

import '../file_manager_provider.dart';
import '../services/document_image_processor.dart';
import '../services/pdf_document_service.dart';
import 'document_crop_view.dart';

/// Full-screen multi-page document scanner that captures or imports images,
/// lets the user reorder/rotate/delete pages, compiles them into a multi-page
/// PDF, and uploads to Files (local), Google Drive, or OneDrive.
class DocumentScannerScreen extends ConsumerStatefulWidget {
  final FileManagerTab initialTab;

  @visibleForTesting
  final bool? isCameraSupportedOverride;

  @visibleForTesting
  final List<ScannedPage>? initialPages;

  const DocumentScannerScreen({
    super.key,
    required this.initialTab,
    this.isCameraSupportedOverride,
    this.initialPages,
  });

  @override
  ConsumerState<DocumentScannerScreen> createState() =>
      _DocumentScannerScreenState();
}

class _PendingCrop {
  final Uint8List originalBytes;
  final DocumentQuad initialQuad;
  final DocumentFilter initialFilter;
  final int? replaceIndex;

  const _PendingCrop({
    required this.originalBytes,
    required this.initialQuad,
    this.initialFilter = DocumentFilter.original,
    this.replaceIndex,
  });
}

class _DocumentScannerScreenState extends ConsumerState<DocumentScannerScreen>
    with WidgetsBindingObserver {
  CameraController? _cameraController;
  List<CameraDescription> _cameras = [];
  int _selectedCameraIndex = 0;
  bool _isCameraInitialized = false;
  bool _isFlashOn = false;
  bool _isCapturing = false;
  bool _isPermissionDenied = false;
  bool _isReviewMode = false;
  bool _isSaving = false;
  String? _cameraError;
  _PendingCrop? _pendingCrop;

  final List<ScannedPage> _pages = [];
  int _selectedPageIndex = 0;
  final ImagePicker _imagePicker = ImagePicker();
  final DocumentImageProcessor _imageProcessor = const DocumentImageProcessor();

  bool get _isCameraPlatformSupported {
    if (widget.isCameraSupportedOverride != null) {
      return widget.isCameraSupportedOverride!;
    }
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isIOS;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialPages != null && widget.initialPages!.isNotEmpty) {
      _pages.addAll(widget.initialPages!);
      _isReviewMode = true;
    }
    _initCameraFlow();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraController?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _cameraController;

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (controller != null) {
        _cameraController = null;
        if (mounted) {
          setState(() => _isCameraInitialized = false);
        }
        controller.dispose();
      }
    } else if (state == AppLifecycleState.resumed &&
        _isCameraPlatformSupported &&
        !_isReviewMode &&
        _pendingCrop == null) {
      _initCameraController();
    }
  }

  Future<void> _initCameraFlow() async {
    if (!_isCameraPlatformSupported) {
      if (mounted) {
        setState(() {
          _cameraError =
              'Live camera scanning is available on Android and iOS. '
              'You can add document images from your files to build a multi-page PDF.';
        });
      }
      return;
    }

    final status = await Permission.camera.status;
    if (!status.isGranted) {
      final requested = await Permission.camera.request();
      if (!requested.isGranted) {
        if (mounted) {
          setState(() {
            _isPermissionDenied = true;
          });
        }
        return;
      }
    }

    await _initCameraController();
  }

  Future<void> _initCameraController() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        if (mounted) {
          setState(() {
            _cameraError = 'No camera found on this device.';
          });
        }
        return;
      }

      final backIndex = _cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
      );
      _selectedCameraIndex = backIndex != -1 ? backIndex : 0;
      await _setupCameraController(_cameras[_selectedCameraIndex]);
    } catch (e) {
      if (mounted) {
        setState(() {
          _cameraError = 'Failed to initialize camera: $e';
        });
      }
    }
  }

  Future<void> _setupCameraController(CameraDescription camera) async {
    final previous = _cameraController;
    await previous?.dispose();
    if (!mounted) return;

    CameraController? initialized;
    for (final preset in [ResolutionPreset.max, ResolutionPreset.veryHigh]) {
      final candidate = CameraController(
        camera,
        preset,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      try {
        await candidate.initialize();
        try {
          await candidate.setFocusMode(FocusMode.auto);
          await candidate.setExposureMode(ExposureMode.auto);
        } catch (_) {}
        initialized = candidate;
        break;
      } catch (_) {
        await candidate.dispose();
      }
    }

    if (!mounted) {
      await initialized?.dispose();
      return;
    }

    if (initialized != null) {
      setState(() {
        _cameraController = initialized;
        _isCameraInitialized = true;
        _isFlashOn = false;
        _cameraError = null;
      });
    } else {
      setState(() {
        _cameraError = 'Camera initialization failed.';
      });
    }
  }

  Future<void> _onTapToFocus(
    TapDownDetails details,
    BoxConstraints constraints,
  ) async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    if (constraints.maxWidth <= 0 || constraints.maxHeight <= 0) return;

    final point = Offset(
      (details.localPosition.dx / constraints.maxWidth).clamp(0.0, 1.0),
      (details.localPosition.dy / constraints.maxHeight).clamp(0.0, 1.0),
    );
    try {
      await controller.setFocusPoint(point);
      await controller.setExposurePoint(point);
    } catch (_) {}
  }

  Future<void> _toggleFlash() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      final next = !_isFlashOn;
      await controller.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) {
        setState(() => _isFlashOn = next);
      }
    } catch (_) {}
  }

  Future<void> _switchCamera() async {
    if (_cameras.length <= 1) return;
    _selectedCameraIndex = (_selectedCameraIndex + 1) % _cameras.length;
    setState(() => _isCameraInitialized = false);
    await _setupCameraController(_cameras[_selectedCameraIndex]);
  }

  Future<void> _capturePage() async {
    final controller = _cameraController;
    if (controller == null ||
        !controller.value.isInitialized ||
        _isCapturing) {
      return;
    }

    setState(() => _isCapturing = true);
    try {
      final picture = await controller.takePicture();
      final rawBytes = await picture.readAsBytes();
      final normalizedBytes =
          await _imageProcessor.normalizeOrientation(rawBytes);
      final detectedQuad =
          await _imageProcessor.detectDocumentCorners(normalizedBytes);

      if (!mounted) return;
      setState(() {
        _isCapturing = false;
        _pendingCrop = _PendingCrop(
          originalBytes: normalizedBytes,
          initialQuad: detectedQuad,
        );
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isCapturing = false);
        _showSnackBar('Failed to capture page: $e');
      }
    }
  }

  Future<void> _importImages() async {
    if (_isCapturing) return;
    setState(() => _isCapturing = true);
    try {
      final importedRaw = <Uint8List>[];

      if (_isCameraPlatformSupported) {
        final images = await _imagePicker.pickMultiImage();
        for (final img in images) {
          final bytes = await img.readAsBytes();
          if (bytes.isNotEmpty) {
            importedRaw.add(bytes);
          }
        }
      } else {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.image,
          allowMultiple: true,
          withData: true,
        );
        if (result != null) {
          for (final file in result.files) {
            final bytes = file.bytes ??
                (file.path != null
                    ? await XFile(file.path!).readAsBytes()
                    : null);
            if (bytes != null && bytes.isNotEmpty) {
              importedRaw.add(bytes);
            }
          }
        }
      }

      if (importedRaw.isEmpty || !mounted) {
        if (mounted) setState(() => _isCapturing = false);
        return;
      }

      // Single image: open interactive 4-corner adjuster so user can fine-tune
      if (importedRaw.length == 1) {
        final normalized =
            await _imageProcessor.normalizeOrientation(importedRaw.first);
        final quad = await _imageProcessor.detectDocumentCorners(normalized);
        if (!mounted) return;
        setState(() {
          _isCapturing = false;
          _pendingCrop = _PendingCrop(
            originalBytes: normalized,
            initialQuad: quad,
          );
        });
        return;
      }

      // Multiple images: auto-detect & perspective-crop each page
      final newPages = <ScannedPage>[];
      for (final raw in importedRaw) {
        final normalized = await _imageProcessor.normalizeOrientation(raw);
        final quad = await _imageProcessor.detectDocumentCorners(normalized);
        final cropped =
            await _imageProcessor.warpAndEnhanceDocument(normalized, quad);
        newPages.add(
          ScannedPage(
            imageBytes: cropped,
            originalBytes: normalized,
            quad: quad,
          ),
        );
      }

      if (!mounted) return;
      setState(() {
        _isCapturing = false;
        _pages.addAll(newPages);
        _selectedPageIndex = _pages.length - 1;
        _isReviewMode = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isCapturing = false);
        _showSnackBar('Failed to import images: $e');
      }
    }
  }

  void _openCropForCurrentPage() {
    if (_pages.isEmpty) return;
    final current = _pages[_selectedPageIndex];
    final sourceBytes = current.originalBytes ?? current.imageBytes;
    setState(() {
      _pendingCrop = _PendingCrop(
        originalBytes: sourceBytes,
        initialQuad: current.originalBytes != null
            ? current.quad
            : DocumentQuad.defaultInset,
        initialFilter: current.filter,
        replaceIndex: _selectedPageIndex,
      );
    });
  }

  void _switchToCaptureMode() {
    setState(() {
      _isReviewMode = false;
      _pendingCrop = null;
    });
    if (_isCameraPlatformSupported &&
        (_cameraController == null ||
            !_cameraController!.value.isInitialized)) {
      _initCameraController();
    }
  }

  Future<void> _onAddPagePressed() async {
    if (_isSaving || _isCapturing) return;
    if (_isCameraPlatformSupported) {
      _switchToCaptureMode();
    } else {
      await _importImages();
    }
  }

  void _rotateCurrentPage() {
    if (_pages.isEmpty) return;
    setState(() {
      final current = _pages[_selectedPageIndex];
      _pages[_selectedPageIndex] = current.copyWith(
        quarterTurns: (current.quarterTurns + 1) % 4,
      );
    });
  }

  void _moveCurrentPage(int delta) {
    final target = _selectedPageIndex + delta;
    if (target < 0 || target >= _pages.length) return;
    setState(() {
      final item = _pages.removeAt(_selectedPageIndex);
      _pages.insert(target, item);
      _selectedPageIndex = target;
    });
  }

  void _deleteCurrentPage() {
    if (_pages.isEmpty) return;
    setState(() {
      _pages.removeAt(_selectedPageIndex);
      if (_pages.isEmpty) {
        _selectedPageIndex = 0;
        _isReviewMode = false;
      } else if (_selectedPageIndex >= _pages.length) {
        _selectedPageIndex = _pages.length - 1;
      }
    });
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String _defaultPdfName() {
    final stamp = DateFormat('yyyy-MM-dd_HH-mm-ss').format(DateTime.now());
    return 'Scan_$stamp.pdf';
  }

  String _tabDisplayName(FileManagerTab tab) {
    switch (tab) {
      case FileManagerTab.local:
        return 'Files';
      case FileManagerTab.gDrive:
        return 'Google Drive';
      case FileManagerTab.oneDrive:
        return 'OneDrive';
    }
  }

  Future<void> _openSaveDialog() async {
    if (_pages.isEmpty || _isSaving) return;

    final targetTab = widget.initialTab;
    final rawName = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => _SaveScannedPdfSheet(
        initialName: _defaultPdfName(),
        pageCount: _pages.length,
        destinationLabel: _tabDisplayName(targetTab),
      ),
    );

    if (rawName == null || !mounted) return;

    var filename = rawName.trim().isEmpty ? _defaultPdfName() : rawName.trim();
    if (!filename.toLowerCase().endsWith('.pdf')) {
      filename = '$filename.pdf';
    }

    setState(() => _isSaving = true);
    try {
      final pdfService = ref.read(pdfDocumentServiceProvider);
      final pdfBytes = await pdfService.createMultiPagePdf(_pages);

      await ref
          .read(fileManagerProvider.notifier)
          .uploadBytesToTab(targetTab, pdfBytes, filename);

      if (!mounted) return;
      Navigator.of(context).pop<String>(
        'Saved $filename (${_pages.length} '
        '${_pages.length == 1 ? 'page' : 'pages'}) to ${_tabDisplayName(targetTab)}',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        _showSnackBar('Failed to save PDF: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pendingCrop = _pendingCrop;
    final showCrop = pendingCrop != null;
    final showReview = !showCrop && _isReviewMode && _pages.isNotEmpty;

    return Scaffold(
      backgroundColor: showReview ? theme.colorScheme.surface : Colors.black,
      appBar: AppBar(
        backgroundColor: showReview ? null : Colors.black,
        foregroundColor: showReview ? null : Colors.white,
        title: Text(
          showCrop
              ? 'Adjust Corners'
              : showReview
                  ? 'Review Pages (${_pages.length})'
                  : 'Scan Document',
        ),
        actions: [
          if (!showCrop &&
              !showReview &&
              _isCameraInitialized &&
              _cameras.length > 1)
            IconButton(
              icon: const Icon(Icons.flip_camera_ios_rounded),
              tooltip: 'Switch Camera',
              onPressed: _switchCamera,
            ),
          if (!showCrop && !showReview && _isCameraInitialized)
            IconButton(
              icon: Icon(_isFlashOn ? Icons.flash_on : Icons.flash_off),
              tooltip: 'Toggle Flash',
              onPressed: _toggleFlash,
            ),
        ],
      ),
      body: Stack(
        children: [
          if (showCrop)
            DocumentCropView(
              key: ValueKey(pendingCrop.originalBytes.hashCode),
              imageBytes: pendingCrop.originalBytes,
              initialQuad: pendingCrop.initialQuad,
              initialFilter: pendingCrop.initialFilter,
              processor: _imageProcessor,
              onCancel: () {
                setState(() => _pendingCrop = null);
                if (!_isReviewMode &&
                    _isCameraPlatformSupported &&
                    (_cameraController == null ||
                        !_cameraController!.value.isInitialized)) {
                  _initCameraController();
                }
              },
              onConfirm: (result) {
                setState(() {
                  final replaceIdx = pendingCrop.replaceIndex;
                  if (replaceIdx != null &&
                      replaceIdx >= 0 &&
                      replaceIdx < _pages.length) {
                    _pages[replaceIdx] = _pages[replaceIdx].copyWith(
                      imageBytes: result.croppedBytes,
                      originalBytes: pendingCrop.originalBytes,
                      quad: result.quad,
                      filter: result.filter,
                    );
                    _selectedPageIndex = replaceIdx;
                  } else {
                    _pages.add(
                      ScannedPage(
                        imageBytes: result.croppedBytes,
                        originalBytes: pendingCrop.originalBytes,
                        quad: result.quad,
                        filter: result.filter,
                      ),
                    );
                    _selectedPageIndex = _pages.length - 1;
                  }
                  _pendingCrop = null;
                  _isReviewMode = true;
                });
              },
            )
          else if (showReview)
            _buildReviewBody(theme)
          else
            _buildCaptureBody(theme),
          if (_isCapturing)
            Container(
              color: Colors.black54,
              child: const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Colors.white),
                    SizedBox(height: 12),
                    Text(
                      'Detecting document edges...',
                      style: TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
          if (_isSaving)
            Container(
              color: Colors.black54,
              child: Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 16),
                        Text(
                          'Creating & uploading PDF...',
                          style: theme.textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCaptureBody(ThemeData theme) {
    return Column(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_isCameraInitialized &&
                  _cameraController != null &&
                  _cameraController!.value.isInitialized)
                LayoutBuilder(
                  builder: (context, constraints) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) => _onTapToFocus(details, constraints),
                    child: Center(
                      child: CameraPreview(_cameraController!),
                    ),
                  ),
                )
              else
                _buildCameraFallback(theme),
              if (_isCameraInitialized &&
                  _cameraController != null &&
                  _cameraController!.value.isInitialized)
                IgnorePointer(
                  child: Center(
                    child: Container(
                      margin: const EdgeInsets.all(32),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.65),
                          width: 2,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            color: Colors.black,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Import from Gallery / Files
                IconButton(
                  onPressed: _isCapturing ? null : _importImages,
                  icon: const Icon(
                    Icons.photo_library_outlined,
                    color: Colors.white,
                    size: 28,
                  ),
                  tooltip: 'Add Pages from Photos/Files',
                ),

                // Shutter button
                if (_isCameraInitialized)
                  GestureDetector(
                    onTap: _isCapturing ? null : _capturePage,
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 4),
                        color: _isCapturing
                            ? Colors.white38
                            : Colors.white.withValues(alpha: 0.2),
                      ),
                      child: Center(
                        child: Container(
                          width: 56,
                          height: 56,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  FilledButton.icon(
                    onPressed: _importImages,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: const Text('Add Images'),
                  ),

                // Review / Done button
                if (_pages.isNotEmpty)
                  FilledButton.tonal(
                    onPressed: () => setState(() => _isReviewMode = true),
                    child: Text('Review (${_pages.length})'),
                  )
                else
                  const SizedBox(width: 48),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCameraFallback(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.document_scanner_outlined,
              size: 64,
              color: Colors.white70,
            ),
            const SizedBox(height: 16),
            Text(
              _isPermissionDenied
                  ? 'Camera permission is required to scan documents.'
                  : (_cameraError ?? 'Initializing camera...'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(color: Colors.white),
            ),
            if (_isPermissionDenied) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: openAppSettings,
                child: const Text('Open Settings'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildReviewBody(ThemeData theme) {
    final currentPage = _pages[_selectedPageIndex];

    return Column(
      children: [
        // Main page preview
        Expanded(
          child: Container(
            width: double.infinity,
            color: theme.colorScheme.surfaceContainerLowest,
            padding: const EdgeInsets.all(16),
            child: Center(
              child: RotatedBox(
                quarterTurns: currentPage.quarterTurns,
                child: Image.memory(
                  currentPage.imageBytes,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
        ),

        // Page editing toolbar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainer,
            border: Border(
              top: BorderSide(color: theme.dividerColor),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Move Left',
                onPressed: _selectedPageIndex > 0
                    ? () => _moveCurrentPage(-1)
                    : null,
              ),
              IconButton(
                icon: const Icon(Icons.crop),
                tooltip: 'Adjust Corners & Filter',
                onPressed: _openCropForCurrentPage,
              ),
              IconButton(
                icon: const Icon(Icons.rotate_right),
                tooltip: 'Rotate 90°',
                onPressed: _rotateCurrentPage,
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Delete Page',
                onPressed: _deleteCurrentPage,
              ),
              IconButton(
                icon: const Icon(Icons.arrow_forward),
                tooltip: 'Move Right',
                onPressed: _selectedPageIndex < _pages.length - 1
                    ? () => _moveCurrentPage(1)
                    : null,
              ),
            ],
          ),
        ),

        // Thumbnail strip + Add Page
        SizedBox(
          height: 92,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            itemCount: _pages.length + 1,
            itemBuilder: (context, index) {
              if (index == _pages.length) {
                return Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: InkWell(
                    onTap: _onAddPagePressed,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: 64,
                      decoration: BoxDecoration(
                        border: Border.all(color: theme.colorScheme.outline),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add),
                          SizedBox(height: 2),
                          Text('Add', style: TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                  ),
                );
              }

              final page = _pages[index];
              final isSelected = index == _selectedPageIndex;
              return GestureDetector(
                onTap: () => setState(() => _selectedPageIndex = index),
                child: Container(
                  width: 64,
                  margin: const EdgeInsets.only(right: 8),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: isSelected
                          ? theme.colorScheme.primary
                          : theme.dividerColor,
                      width: isSelected ? 2.5 : 1,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: RotatedBox(
                          quarterTurns: page.quarterTurns,
                          child: Image.memory(
                            page.imageBytes,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                      Positioned(
                        left: 4,
                        bottom: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '${index + 1}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),

        // Bottom primary save button
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _isSaving ? null : _openSaveDialog,
                icon: const Icon(Icons.picture_as_pdf),
                label: Text(
                  'Create PDF (${_pages.length} '
                  '${_pages.length == 1 ? 'page' : 'pages'}) & Upload',
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SaveScannedPdfSheet extends StatefulWidget {
  final String initialName;
  final int pageCount;
  final String destinationLabel;

  const _SaveScannedPdfSheet({
    required this.initialName,
    required this.pageCount,
    required this.destinationLabel,
  });

  @override
  State<_SaveScannedPdfSheet> createState() => _SaveScannedPdfSheetState();
}

class _SaveScannedPdfSheetState extends State<_SaveScannedPdfSheet> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop(_nameController.text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Save Scanned PDF',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              '${widget.pageCount} ${widget.pageCount == 1 ? 'page' : 'pages'}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'PDF File Name',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.picture_as_pdf_outlined),
              ),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _submit,
              icon: const Icon(Icons.upload_file),
              label: Text('Upload to ${widget.destinationLabel}'),
            ),
          ],
        ),
      ),
    );
  }
}
