import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../domain/scanned_card_data.dart';
import '../../services/card_scanner_service.dart';
import 'nfc_card_scanner_sheet.dart';

/// Modal screen / sheet for camera scanning of payment cards.
class CameraCardScannerSheet extends ConsumerStatefulWidget {
  const CameraCardScannerSheet({super.key});

  /// Helper static method to launch the scanner as a full-screen modal
  static Future<ScannedCardData?> show(BuildContext context) {
    return Navigator.of(context).push<ScannedCardData>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => const CameraCardScannerSheet(),
      ),
    );
  }

  @override
  ConsumerState<CameraCardScannerSheet> createState() =>
      _CameraCardScannerSheetState();
}

class _CameraCardScannerSheetState
    extends ConsumerState<CameraCardScannerSheet>
    with WidgetsBindingObserver {
  CameraController? _cameraController;
  List<CameraDescription> _cameras = [];
  int _selectedCameraIndex = 0;
  bool _isCameraInitialized = false;
  bool _isPermissionDenied = false;
  bool _isProcessing = false;
  bool _isFlashOn = false;
  String? _errorMessage;
  String? _statusMessage;
  Timer? _statusMessageTimer;

  final ImagePicker _imagePicker = ImagePicker();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initScanner();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _statusMessageTimer?.cancel();
    _cameraController?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final CameraController? cameraController = _cameraController;
    if (cameraController == null || !cameraController.value.isInitialized) {
      return;
    }

    if (state == AppLifecycleState.inactive) {
      cameraController.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _initCameraController();
    }
  }

  Future<void> _initScanner() async {
    final scannerService = ref.read(cardScannerServiceProvider);

    // If platform doesn't support camera/MLKit directly (e.g. desktop)
    if (!scannerService.isPlatformSupported) {
      setState(() {
        _errorMessage =
            'Direct camera scanning is only available on mobile devices (Android/iOS). You can pick a card photo from your files or enter details manually.';
      });
      return;
    }

    // Check camera permission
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
            _errorMessage = 'No camera found on this device.';
          });
        }
        return;
      }

      // Default to rear camera if available
      final backCameraIndex = _cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
      );
      _selectedCameraIndex = backCameraIndex != -1 ? backCameraIndex : 0;

      await _setupCameraController(_cameras[_selectedCameraIndex]);
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Failed to initialize camera: $e';
        });
      }
    }
  }

  Future<void> _setupCameraController(CameraDescription camera) async {
    final previousController = _cameraController;
    final controller = CameraController(
      camera,
      ResolutionPreset.high,
      enableAudio: false,
    );

    await previousController?.dispose();

    if (!mounted) return;

    try {
      await controller.initialize();
      if (!mounted) return;

      setState(() {
        _cameraController = controller;
        _isCameraInitialized = true;
        _isFlashOn = false;
        _errorMessage = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Camera initialization failed: $e';
        });
      }
    }
  }

  Future<void> _toggleFlash() async {
    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return;
    }
    try {
      if (_isFlashOn) {
        await _cameraController!.setFlashMode(FlashMode.off);
        setState(() => _isFlashOn = false);
      } else {
        await _cameraController!.setFlashMode(FlashMode.torch);
        setState(() => _isFlashOn = true);
      }
    } catch (e) {
      debugPrint('Failed to toggle flash: $e');
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length <= 1) return;
    _selectedCameraIndex = (_selectedCameraIndex + 1) % _cameras.length;
    setState(() {
      _isCameraInitialized = false;
    });
    await _setupCameraController(_cameras[_selectedCameraIndex]);
  }

  Future<void> _captureAndScan() async {
    if (_cameraController == null ||
        !_cameraController!.value.isInitialized ||
        _isProcessing) {
      return;
    }

    setState(() {
      _isProcessing = true;
    });

    try {
      final picture = await _cameraController!.takePicture();
      await _processImage(picture);
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
        _showStatusMessage('Failed to capture card: $e');
      }
    }
  }

  void _showStatusMessage(String message) {
    _statusMessageTimer?.cancel();
    setState(() {
      _statusMessage = message;
    });
    _statusMessageTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          _statusMessage = null;
        });
      }
    });
  }

  Future<void> _pickImageFromGallery() async {
    if (_isProcessing) return;

    try {
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
      );
      if (image == null) return;

      setState(() {
        _isProcessing = true;
      });

      await _processImage(image);
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
        _showStatusMessage('Failed to pick image: $e');
      }
    }
  }

  Future<void> _processImage(XFile imageFile) async {
    final scannerService = ref.read(cardScannerServiceProvider);
    final result = await scannerService.scanImage(imageFile);

    if (!mounted) return;

    setState(() {
      _isProcessing = false;
    });

    if (result.isNotEmpty && result.cardNumber != null) {
      // Haptic feedback
      try {
        HapticFeedback.mediumImpact();
      } catch (_) {}

      Navigator.of(context).pop(result);
    } else {
      _showStatusMessage(
        'Could not clearly read card. Hold steady and ensure good lighting.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            // Camera preview or fallback
            if (_isCameraInitialized && _cameraController != null)
              Positioned.fill(
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: _cameraController!.value.previewSize?.height ?? 1,
                    height: _cameraController!.value.previewSize?.width ?? 1,
                    child: CameraPreview(_cameraController!),
                  ),
                ),
              )
            else
              Positioned.fill(
                child: _buildFallbackView(theme),
              ),

            // Card overlay cutout and guide frame
            if (_isCameraInitialized && _cameraController != null)
              Positioned.fill(
                child: CustomPaint(
                  painter: _CardViewfinderPainter(
                    borderColor: theme.colorScheme.primary,
                  ),
                ),
              ),

            // Header bar
            Positioned(
              top: 8,
              left: 8,
              right: 8,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const Text(
                    'Scan Card',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      shadows: [Shadow(color: Colors.black, blurRadius: 4)],
                    ),
                  ),
                  if (_isCameraInitialized)
                    IconButton(
                      icon: Icon(
                        _isFlashOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                        color: _isFlashOn ? Colors.amber : Colors.white,
                        size: 26,
                      ),
                      tooltip: _isFlashOn ? 'Turn off flash' : 'Turn on flash',
                      onPressed: _toggleFlash,
                    )
                  else
                    const SizedBox(width: 48),
                ],
              ),
            ),

            // Instructional text
            Positioned(
              top: MediaQuery.of(context).size.height * 0.16,
              left: 24,
              right: 24,
              child: const Text(
                'Position payment card within the frame',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  shadows: [Shadow(color: Colors.black87, blurRadius: 8)],
                ),
              ),
            ),

            // Non-blocking in-place status message (auto-dismisses and never blocks controls)
            if (_statusMessage != null)
              Positioned(
                bottom: 116,
                left: 24,
                right: 24,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          color: Colors.amber,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            _statusMessage!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Bottom controls
            Positioned(
              bottom: 24,
              left: 16,
              right: 16,
              child: _buildBottomControls(theme),
            ),

            // Processing overlay
            if (_isProcessing)
              Positioned.fill(
                child: Container(
                  color: Colors.black.withValues(alpha: 0.7),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Scanning card details...',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Card image is processed locally and discarded',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFallbackView(ThemeData theme) {
    if (_isPermissionDenied) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.no_photography_rounded,
                size: 64,
                color: Colors.white70,
              ),
              const SizedBox(height: 16),
              const Text(
                'Camera Permission Needed',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Camera access is required to scan payment cards. You can grant permission in settings, or pick an existing image from your photos.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => openAppSettings(),
                icon: const Icon(Icons.settings_rounded),
                label: const Text('Open Settings'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                onPressed: _pickImageFromGallery,
                icon: const Icon(Icons.photo_library_rounded),
                label: const Text('Pick from Photos'),
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.camera_alt_outlined,
              size: 64,
              color: Colors.white70,
            ),
            const SizedBox(height: 16),
            Text(
              _errorMessage ?? 'Initializing camera...',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 15),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _pickImageFromGallery,
              icon: const Icon(Icons.photo_library_rounded),
              label: const Text('Pick Image from Files/Gallery'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomControls(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(32),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          // NFC Tap button
          IconButton(
            icon: const Icon(Icons.nfc_rounded, color: Colors.white, size: 28),
            tooltip: 'Tap Card via NFC',
            onPressed: () async {
              final nfcData = await NfcCardScannerSheet.show(context);
              if (nfcData != null && mounted) {
                Navigator.of(context).pop(nfcData);
              }
            },
          ),

          // Gallery pick button
          IconButton(
            icon: const Icon(Icons.photo_library_rounded, color: Colors.white, size: 28),
            tooltip: 'Pick from Gallery',
            onPressed: _pickImageFromGallery,
          ),

          // Main Shutter / Scan Button
          GestureDetector(
            onTap: _isCameraInitialized ? _captureAndScan : _pickImageFromGallery,
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 4),
                color: theme.colorScheme.primary,
              ),
              child: const Icon(
                Icons.document_scanner_rounded,
                color: Colors.white,
                size: 36,
              ),
            ),
          ),

          // Switch camera button
          if (_cameras.length > 1)
            IconButton(
              icon: const Icon(Icons.flip_camera_ios_rounded, color: Colors.white, size: 28),
              tooltip: 'Switch Camera',
              onPressed: _switchCamera,
            )
          else
            const SizedBox(width: 48),
        ],
      ),
    );
  }
}

/// Custom painter that creates the card viewfinder overlay
class _CardViewfinderPainter extends CustomPainter {
  final Color borderColor;

  _CardViewfinderPainter({required this.borderColor});

  @override
  void paint(Canvas canvas, Size size) {
    // Credit card ratio is 85.60 mm × 53.98 mm = ~1.586
    const double cardAspectRatio = 1.586;
    final double cardWidth = size.width * 0.88;
    final double cardHeight = cardWidth / cardAspectRatio;

    final double left = (size.width - cardWidth) / 2;
    final double top = (size.height - cardHeight) / 2 - (size.height * 0.05);

    final cardRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, cardWidth, cardHeight),
      const Radius.circular(16),
    );

    // 1. Draw darkened overlay with transparent card window
    final backgroundPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    final cardHolePath = Path()..addRRect(cardRect);
    final overlayPath = Path.combine(
      PathOperation.difference,
      backgroundPath,
      cardHolePath,
    );

    final overlayPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.65)
      ..style = PaintingStyle.fill;
    canvas.drawPath(overlayPath, overlayPaint);

    // 2. Draw card border outline
    final borderPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRRect(cardRect, borderPaint);

    // 3. Draw high-visibility corner accents
    final cornerPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round;

    const cornerLength = 26.0;

    // Top-Left
    canvas.drawLine(Offset(left, top + 16), Offset(left, top + 16 + cornerLength), cornerPaint);
    canvas.drawLine(Offset(left + 16, top), Offset(left + 16 + cornerLength, top), cornerPaint);

    // Top-Right
    canvas.drawLine(Offset(left + cardWidth, top + 16), Offset(left + cardWidth, top + 16 + cornerLength), cornerPaint);
    canvas.drawLine(Offset(left + cardWidth - 16, top), Offset(left + cardWidth - 16 - cornerLength, top), cornerPaint);

    // Bottom-Left
    canvas.drawLine(Offset(left, top + cardHeight - 16), Offset(left, top + cardHeight - 16 - cornerLength), cornerPaint);
    canvas.drawLine(Offset(left + 16, top + cardHeight), Offset(left + 16 + cornerLength, top + cardHeight), cornerPaint);

    // Bottom-Right
    canvas.drawLine(Offset(left + cardWidth, top + cardHeight - 16), Offset(left + cardWidth, top + cardHeight - 16 - cornerLength), cornerPaint);
    canvas.drawLine(Offset(left + cardWidth - 16, top + cardHeight), Offset(left + cardWidth - 16 - cornerLength, top + cardHeight), cornerPaint);
  }

  @override
  bool shouldRepaint(covariant _CardViewfinderPainter oldDelegate) =>
      oldDelegate.borderColor != borderColor;
}
