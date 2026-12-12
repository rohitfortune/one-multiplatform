import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../services/document_image_processor.dart';

class DocumentCropResult {
  final Uint8List croppedBytes;
  final DocumentQuad quad;
  final DocumentFilter filter;

  const DocumentCropResult({
    required this.croppedBytes,
    required this.quad,
    required this.filter,
  });
}

/// Interactive 4-corner perspective crop & enhancement view for a scanned page.
class DocumentCropView extends StatefulWidget {
  final Uint8List imageBytes;
  final DocumentQuad initialQuad;
  final DocumentFilter initialFilter;
  final DocumentImageProcessor processor;
  final VoidCallback onCancel;
  final ValueChanged<DocumentCropResult> onConfirm;

  const DocumentCropView({
    super.key,
    required this.imageBytes,
    required this.initialQuad,
    this.initialFilter = DocumentFilter.original,
    this.processor = const DocumentImageProcessor(),
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  State<DocumentCropView> createState() => _DocumentCropViewState();
}

class _DocumentCropViewState extends State<DocumentCropView> {
  late DocumentQuad _quad;
  late DocumentFilter _filter;
  int? _activeCornerIndex;
  double? _imageAspectRatio;
  bool _isProcessing = false;

  @override
  void initState() {
    super.initState();
    _quad = widget.initialQuad;
    _filter = widget.initialFilter;
    _resolveImageDimensions();
  }

  Future<void> _resolveImageDimensions() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.imageBytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final ratio = img.width / img.height;
      img.dispose();
      if (mounted) {
        setState(() => _imageAspectRatio = ratio);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _imageAspectRatio = 3 / 4);
      }
    }
  }

  Future<void> _runAutoDetect() async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);
    try {
      final detected =
          await widget.processor.detectDocumentCorners(widget.imageBytes);
      if (mounted) {
        setState(() {
          _quad = detected;
          _isProcessing = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  void _cycleFilter() {
    setState(() {
      const values = DocumentFilter.values;
      _filter = values[(_filter.index + 1) % values.length];
    });
  }

  String _filterLabel(DocumentFilter f) {
    switch (f) {
      case DocumentFilter.original:
        return 'Original';
      case DocumentFilter.enhanced:
        return 'Enhanced';
      case DocumentFilter.blackAndWhite:
        return 'B&W';
    }
  }

  Future<void> _applyCrop() async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);
    try {
      final cropped = await widget.processor.warpAndEnhanceDocument(
        widget.imageBytes,
        _quad,
        filter: _filter,
      );
      if (!mounted) return;
      widget.onConfirm(
        DocumentCropResult(
          croppedBytes: cropped,
          quad: _quad,
          filter: _filter,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isProcessing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Crop failed: $e')),
        );
      }
    }
  }

  int? _findNearestCorner(Offset localPos, Size size, double hitRadius) {
    final corners = _quad.corners;
    int? bestIdx;
    var bestDist = hitRadius;
    for (var i = 0; i < corners.length; i++) {
      final pt = Offset(corners[i].dx * size.width, corners[i].dy * size.height);
      final d = (pt - localPos).distance;
      if (d <= bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  Widget _buildMagnifierLoupe({
    required Offset corner,
    required Size imageSize,
    required Color accentColor,
  }) {
    const loupeSize = 112.0;
    const zoom = 2.5;
    final placeOnLeft = corner.dx > 0.5;
    final scaledW = imageSize.width * zoom;
    final scaledH = imageSize.height * zoom;
    final offsetX = loupeSize * 0.5 - corner.dx * scaledW;
    final offsetY = loupeSize * 0.5 - corner.dy * scaledH;

    return Positioned(
      top: 8,
      left: placeOnLeft ? 8 : null,
      right: placeOnLeft ? null : 8,
      child: IgnorePointer(
        child: Container(
          key: const ValueKey('crop_magnifier_loupe'),
          width: loupeSize,
          height: loupeSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: const [
              BoxShadow(
                color: Colors.black54,
                blurRadius: 10,
                spreadRadius: 2,
              ),
            ],
          ),
          child: ClipOval(
            child: Container(
              color: Colors.black,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned(
                    left: offsetX,
                    top: offsetY,
                    width: scaledW,
                    height: scaledH,
                    child: Image.memory(
                      widget.imageBytes,
                      fit: BoxFit.fill,
                      gaplessPlayback: true,
                    ),
                  ),
                  CustomPaint(
                    size: const Size(loupeSize, loupeSize),
                    painter: _LoupeCrosshairPainter(accentColor: accentColor),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ratio = _imageAspectRatio;

    return Column(
      children: [
        Expanded(
          child: Container(
            color: Colors.black,
            padding: const EdgeInsets.all(20),
            child: ratio == null
                ? const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  )
                : LayoutBuilder(
                    builder: (context, outerConstraints) {
                      final outerW = outerConstraints.maxWidth;
                      final outerH = outerConstraints.maxHeight;
                      final double renderW;
                      final double renderH;
                      if (outerW / outerH > ratio) {
                        renderH = outerH;
                        renderW = renderH * ratio;
                      } else {
                        renderW = outerW;
                        renderH = renderW / ratio;
                      }
                      final size = Size(renderW, renderH);

                      return Stack(
                        children: [
                          Center(
                            child: SizedBox(
                              width: renderW,
                              height: renderH,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onPanStart: (details) {
                                  final idx = _findNearestCorner(
                                    details.localPosition,
                                    size,
                                    44,
                                  );
                                  setState(() => _activeCornerIndex = idx);
                                },
                                onPanUpdate: (details) {
                                  final idx = _activeCornerIndex;
                                  if (idx == null ||
                                      size.width <= 0 ||
                                      size.height <= 0) {
                                    return;
                                  }
                                  final norm = Offset(
                                    details.localPosition.dx / size.width,
                                    details.localPosition.dy / size.height,
                                  );
                                  setState(() {
                                    _quad = _quad.copyWithCorner(idx, norm);
                                  });
                                },
                                onPanEnd: (_) {
                                  setState(() => _activeCornerIndex = null);
                                },
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Image.memory(
                                      widget.imageBytes,
                                      fit: BoxFit.fill,
                                      gaplessPlayback: true,
                                    ),
                                    CustomPaint(
                                      painter: _QuadOverlayPainter(
                                        quad: _quad,
                                        activeCornerIndex: _activeCornerIndex,
                                        accentColor: theme.colorScheme.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (_activeCornerIndex != null)
                            _buildMagnifierLoupe(
                              corner: _quad.corners[_activeCornerIndex!],
                              imageSize: size,
                              accentColor: theme.colorScheme.primary,
                            ),
                        ],
                      );
                    },
                  ),
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            color: theme.colorScheme.surface,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    TextButton.icon(
                      onPressed: _isProcessing ? null : _runAutoDetect,
                      icon: const Icon(Icons.auto_fix_high, size: 18),
                      label: const Text('Auto'),
                    ),
                    TextButton.icon(
                      onPressed: _isProcessing
                          ? null
                          : () => setState(() => _quad = DocumentQuad.full),
                      icon: const Icon(Icons.crop_free, size: 18),
                      label: const Text('Full'),
                    ),
                    TextButton.icon(
                      onPressed: _isProcessing ? null : _cycleFilter,
                      icon: const Icon(Icons.tune, size: 18),
                      label: Text(_filterLabel(_filter)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isProcessing ? null : widget.onCancel,
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton.icon(
                        onPressed: _isProcessing ? null : _applyCrop,
                        icon: _isProcessing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.check),
                        label: Text(_isProcessing ? 'Cropping...' : 'Apply Crop'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _QuadOverlayPainter extends CustomPainter {
  final DocumentQuad quad;
  final int? activeCornerIndex;
  final Color accentColor;

  _QuadOverlayPainter({
    required this.quad,
    required this.activeCornerIndex,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pts = quad.corners
        .map((c) => Offset(c.dx * size.width, c.dy * size.height))
        .toList();

    final quadPath = Path()
      ..moveTo(pts[0].dx, pts[0].dy)
      ..lineTo(pts[1].dx, pts[1].dy)
      ..lineTo(pts[2].dx, pts[2].dy)
      ..lineTo(pts[3].dx, pts[3].dy)
      ..close();

    // Dark scrim outside the selected document quad
    final outerPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    final scrimPath =
        Path.combine(PathOperation.difference, outerPath, quadPath);
    canvas.drawPath(
      scrimPath,
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );

    // Polygon border
    canvas.drawPath(
      quadPath,
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );

    // Corner handles
    for (var i = 0; i < pts.length; i++) {
      final isActive = i == activeCornerIndex;
      final radius = isActive ? 16.0 : 12.0;

      canvas.drawCircle(
        pts[i],
        radius,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        pts[i],
        radius,
        Paint()
          ..color = accentColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = isActive ? 3.5 : 2.5,
      );
      canvas.drawCircle(
        pts[i],
        3.5,
        Paint()..color = accentColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _QuadOverlayPainter oldDelegate) {
    return oldDelegate.quad != quad ||
        oldDelegate.activeCornerIndex != activeCornerIndex ||
        oldDelegate.accentColor != accentColor;
  }
}

class _LoupeCrosshairPainter extends CustomPainter {
  final Color accentColor;

  _LoupeCrosshairPainter({required this.accentColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final linePaint = Paint()
      ..color = accentColor.withValues(alpha: 0.85)
      ..strokeWidth = 1.5;

    canvas.drawLine(
      Offset(center.dx - 16, center.dy),
      Offset(center.dx + 16, center.dy),
      linePaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - 16),
      Offset(center.dx, center.dy + 16),
      linePaint,
    );
    canvas.drawCircle(
      center,
      4,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawCircle(center, 2.5, Paint()..color = accentColor);
  }

  @override
  bool shouldRepaint(covariant _LoupeCrosshairPainter oldDelegate) {
    return oldDelegate.accentColor != accentColor;
  }
}
