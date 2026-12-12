import 'dart:convert';
import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';

enum ToolMode { pen, highlighter, eraser }

class Stroke {
  final List<Offset> points;
  final Color color;
  final double strokeWidth;

  Stroke({
    required this.points,
    required this.color,
    required this.strokeWidth,
  });

  Map<String, dynamic> toJson() {
    return {
      'points': points.map((p) => {'x': p.dx, 'y': p.dy}).toList(),
      'color': color.toARGB32(),
      'strokeWidth': strokeWidth,
    };
  }

  static double _parseDouble(dynamic val, [double defaultValue = 0.0]) {
    if (val is num) return val.toDouble();
    if (val is String) return double.tryParse(val) ?? defaultValue;
    return defaultValue;
  }

  factory Stroke.fromJson(Map<String, dynamic> json) {
    final rawPoints = json['points'];
    final pointsList = <Offset>[];
    if (rawPoints is List) {
      for (final p in rawPoints) {
        if (p is Map) {
          final x = _parseDouble(p['x'], 0.0);
          final y = _parseDouble(p['y'], 0.0);
          pointsList.add(Offset(x, y));
        }
      }
    }
    final rawColor = json['color'];
    final colorVal = rawColor is int
        ? rawColor
        : (int.tryParse(rawColor?.toString() ?? '') ?? 0xFF000000);
    final widthVal = _parseDouble(json['strokeWidth'], 4.0);
    return Stroke(
      points: pointsList,
      color: Color(colorVal),
      strokeWidth: widthVal,
    );
  }
}

class DrawingScreen extends StatefulWidget {
  final List<Stroke>? initialStrokes;
  const DrawingScreen({super.key, this.initialStrokes});

  @override
  State<DrawingScreen> createState() => _DrawingScreenState();
}

class _DrawingScreenState extends State<DrawingScreen> {
  List<Stroke> _strokes = [];
  final List<Stroke> _undoneStrokes = [];
  List<Offset> _currentPoints = [];
  Color _currentColor = Colors.black;
  double _currentStrokeWidth = 4.0;
  ToolMode? _toolMode = ToolMode.pen;
  bool _showSizeSlider = false;

  /// Maximum number of strokes retained in the undo and redo histories
  /// to prevent unbounded RAM growth on memory-constrained devices.
  static const int _maxUndoHistory = 200;

  // The size of our scrollable canvas workspace (virtually infinite)
  final double _canvasWidth = 100000;
  final double _canvasHeight = 100000;
  final TransformationController _transformationController =
      TransformationController();

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialStrokes != null && widget.initialStrokes!.isNotEmpty) {
      _strokes = List.from(widget.initialStrokes!);
      
      double minX = double.infinity;
      double minY = double.infinity;
      double maxX = 0;
      double maxY = 0;
      
      for (var stroke in _strokes) {
        if (stroke.color == Colors.white) continue; // Ignore eraser for bounding box
        for (var point in stroke.points) {
          if (point.dx < minX) minX = point.dx;
          if (point.dy < minY) minY = point.dy;
          if (point.dx > maxX) maxX = point.dx;
          if (point.dy > maxY) maxY = point.dy;
        }
      }

      if (minX == double.infinity) {
        // No visible strokes
        minX = _canvasWidth / 2;
        maxX = _canvasWidth / 2;
        minY = _canvasHeight / 2;
        maxY = _canvasHeight / 2;
      }
      
      double cx = (minX + maxX) / 2;
      double cy = (minY + maxY) / 2;
      
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final size = MediaQuery.of(context).size;
        _transformationController.value = Matrix4.identity()
          ..translateByDouble(size.width / 2 - cx, size.height / 2 - cy, 0.0, 1.0);
      });
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final size = MediaQuery.of(context).size;
        _transformationController.value = Matrix4.identity()
          ..translateByDouble(size.width / 2 - _canvasWidth / 2, size.height / 2 - _canvasHeight / 2, 0.0, 1.0);
      });
    }
  }

  Color get _activeColor {
    switch (_toolMode) {
      case ToolMode.eraser:
        return Colors.white;
      case ToolMode.highlighter:
        return _currentColor.withAlpha(76); // ~0.3 opacity
      case ToolMode.pen:
        return _currentColor;
      case null:
        return Colors.transparent;
    }
  }

  void _onPanStart(DragStartDetails details) {
    setState(() {
      _currentPoints = [details.localPosition];
    });
  }

  void _onPanUpdate(DragUpdateDetails details) {
    setState(() {
      _currentPoints.add(details.localPosition);
    });
  }

  void _onPanEnd(DragEndDetails details) {
    setState(() {
      if (_currentPoints.isNotEmpty) {
        _strokes.add(
          Stroke(
            points: List.from(_currentPoints),
            color: _activeColor,
            strokeWidth: _currentStrokeWidth,
          ),
        );
        // Cap undo history to prevent unbounded RAM growth on long drawing sessions
        if (_strokes.length > _maxUndoHistory) {
          _strokes.removeAt(0);
        }
        _undoneStrokes.clear();
      }
      _currentPoints = [];
    });
  }

  void _undo() {
    if (_strokes.isNotEmpty) {
      setState(() {
        _undoneStrokes.add(_strokes.removeLast());
      });
    }
  }

  void _redo() {
    if (_undoneStrokes.isNotEmpty) {
      setState(() {
        _strokes.add(_undoneStrokes.removeLast());
      });
    }
  }

  void _clearCanvas() {
    setState(() {
      if (_strokes.isNotEmpty) {
        _undoneStrokes.addAll(_strokes.reversed);
        // Cap redo stack to prevent unbounded RAM growth after a full clear
        if (_undoneStrokes.length > _maxUndoHistory) {
          _undoneStrokes.removeRange(0, _undoneStrokes.length - _maxUndoHistory);
        }
      }
      _strokes.clear();
      _currentPoints.clear();
    });
  }

  Future<void> _saveAndReturn() async {
    if (_strokes.isEmpty && _currentPoints.isEmpty) {
      Navigator.pop(context);
      return;
    }

    // Calculate bounding box of all strokes
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = 0;
    double maxY = 0;

    for (var stroke in _strokes) {
      if (stroke.color == Colors.white) continue; // Ignore eraser
      for (var point in stroke.points) {
        if (point.dx < minX) minX = point.dx;
        if (point.dy < minY) minY = point.dy;
        if (point.dx > maxX) maxX = point.dx;
        if (point.dy > maxY) maxY = point.dy;
      }
    }

    if (minX == double.infinity) {
      Navigator.pop(context);
      return;
    }

    // Add padding
    minX = math.max(0, minX - 20);
    minY = math.max(0, minY - 20);
    maxX = math.min(_canvasWidth, maxX + 20);
    maxY = math.min(_canvasHeight, maxY + 20);

    final double width = maxX - minX;
    final double height = maxY - minY;

    // If width/height is invalid, fallback to a standard size
    if (width <= 0 || height <= 0 || !width.isFinite || !height.isFinite) {
      Navigator.pop(context);
      return;
    }

    final double maxDimension = math.max(width, height);
    final double scale = maxDimension > 2048 ? 2048 / maxDimension : 1.0;
    final int targetWidth = math.max(1, (width * scale).round());
    final int targetHeight = math.max(1, (height * scale).round());

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (scale != 1.0) {
      canvas.scale(scale, scale);
    }

    // Move canvas to origin of bounding box
    canvas.translate(-minX, -minY);

    // Draw white background
    canvas.drawRect(
      Rect.fromLTWH(minX, minY, width, height),
      Paint()..color = Colors.white,
    );

    // Draw all strokes
    final painter = DrawingPainter(
      strokes: _strokes,
      currentPoints: _currentPoints,
      color: _activeColor,
      strokeWidth: _currentStrokeWidth,
    );
    painter.paint(canvas, Size(_canvasWidth, _canvasHeight));

    final picture = recorder.endRecording();
    ui.Image? img;
    ByteData? byteData;
    try {
      img = await picture.toImage(targetWidth, targetHeight);
      byteData = await img.toByteData(format: ui.ImageByteFormat.png);
    } finally {
      picture.dispose();
      img?.dispose();
    }

    if (byteData != null) {
      final base64String = base64Encode(byteData.buffer.asUint8List());

      final data = {
        'preview': 'data:image/png;base64,$base64String',
        'width': width,
        'height': height,
        'strokes': _strokes.map((s) => s.toJson()).toList(),
      };

      if (mounted) {
        Navigator.pop(context, jsonEncode(data));
      }
    } else {
      if (mounted) {
        Navigator.pop(context);
      }
    }
  }

  void _showColorPicker() {
    showDialog(
      context: context,
      builder: (context) {
        Color pickerColor = _currentColor;
        return AlertDialog(
          title: const Text('Select Color'),
          content: SingleChildScrollView(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: HueRingPicker(
                  pickerColor: pickerColor,
                  onColorChanged: (color) => pickerColor = color,
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              child: const Text('Done'),
              onPressed: () {
                setState(() {
                  _currentColor = pickerColor;
                  if (_toolMode == ToolMode.eraser || _toolMode == null) {
                    _toolMode = ToolMode.pen; // auto-switch back to pen
                  }
                });
                Navigator.pop(context);
              },
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: Colors.grey[200], // distinct background from the canvas
      appBar: AppBar(
        title: const Text('Sketch'),
        actions: [
          IconButton(
            icon: const Icon(Icons.undo),
            onPressed: _strokes.isNotEmpty ? _undo : null,
            tooltip: 'Undo',
          ),
          IconButton(
            icon: const Icon(Icons.redo),
            onPressed: _undoneStrokes.isNotEmpty ? _redo : null,
            tooltip: 'Redo',
          ),
          IconButton(
            icon: const Icon(Icons.clear_all),
            onPressed: _clearCanvas,
            tooltip: 'Clear Canvas',
          ),
          IconButton(
            icon: const Icon(Icons.check),
            onPressed: _saveAndReturn,
            tooltip: 'Save Sketch',
          ),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              transformationController: _transformationController,
              panEnabled: _toolMode == null,
              scaleEnabled: true, // Always allow 2-finger zoom/pan
              constrained: false, // Allows child to be larger than the screen
              minScale: 0.1,
              maxScale: 5.0,
              boundaryMargin: const EdgeInsets.all(double.infinity),
              child: GestureDetector(
                onPanStart: _toolMode == null ? null : _onPanStart,
                onPanUpdate: _toolMode == null ? null : _onPanUpdate,
                onPanEnd: _toolMode == null ? null : _onPanEnd,
                child: Container(
                  width: _canvasWidth,
                  height: _canvasHeight,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(20),
                        blurRadius: 10,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: CustomPaint(
                    painter: DrawingPainter(
                      strokes: _strokes,
                      currentPoints: _currentPoints,
                      color: _activeColor,
                      strokeWidth: _currentStrokeWidth,
                    ),
                    size: Size(_canvasWidth, _canvasHeight),
                  ),
                ),
              ),
            ),
          ),
          // iPad-style floating toolkit
          Positioned(
            bottom: 32,
            left: 24,
            right: 24,
            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(32),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface.withAlpha(178), // ~0.7
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color: theme.dividerColor.withAlpha(51),
                      ), // ~0.2
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withAlpha(25), // ~0.1
                          blurRadius: 10,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Pen Tool
                          IconButton(
                            icon: Icon(
                              Icons.edit,
                              color: _toolMode == ToolMode.pen
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurface.withAlpha(127),
                            ),
                            onPressed: () => setState(() {
                              _toolMode = _toolMode == ToolMode.pen
                                  ? null
                                  : ToolMode.pen;
                              _showSizeSlider = false;
                            }),
                            tooltip: 'Pen',
                          ),
                          // Highlighter Tool
                          IconButton(
                            icon: Icon(
                              Icons.brush,
                              color: _toolMode == ToolMode.highlighter
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurface.withAlpha(127),
                            ),
                            onPressed: () => setState(() {
                              _toolMode = _toolMode == ToolMode.highlighter
                                  ? null
                                  : ToolMode.highlighter;
                              if (_currentStrokeWidth < 10) {
                                _currentStrokeWidth = 20.0;
                              }
                              _showSizeSlider = false;
                            }),
                            tooltip: 'Highlighter',
                          ),
                          // Eraser Tool
                          IconButton(
                            icon: Icon(
                              Icons.cleaning_services_rounded,
                              color: _toolMode == ToolMode.eraser
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurface.withAlpha(127),
                            ),
                            onPressed: () => setState(() {
                              _toolMode = _toolMode == ToolMode.eraser
                                  ? null
                                  : ToolMode.eraser;
                              _currentStrokeWidth = 30.0;
                              _showSizeSlider = false;
                            }),
                            tooltip: 'Eraser',
                          ),
                          Container(
                            width: 1,
                            height: 24,
                            color: theme.dividerColor,
                            margin: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          // Color Picker
                          GestureDetector(
                            onTap: _showColorPicker,
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: _currentColor,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: theme.colorScheme.outline,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Size Toggle
                          IconButton(
                            icon: Icon(
                              Icons.line_weight,
                              color: _showSizeSlider
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurface.withAlpha(127),
                            ),
                            onPressed: () => setState(() {
                              _showSizeSlider = !_showSizeSlider;
                              if (_toolMode == null && _showSizeSlider) {
                                _toolMode = ToolMode.pen;
                              }
                            }),
                            tooltip: 'Adjust Size',
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Vertical Size Slider above the palette (toggled)
          if (_showSizeSlider)
            Positioned(
              bottom: 96,
              right: 48,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(32),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: Container(
                    height: 250,
                    padding: const EdgeInsets.symmetric(
                      vertical: 16,
                      horizontal: 4,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface.withAlpha(178),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color: theme.dividerColor.withAlpha(51),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withAlpha(25),
                          blurRadius: 10,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: RotatedBox(
                      quarterTurns: 3,
                      child: Slider(
                        value: _currentStrokeWidth.clamp(
                          1.0,
                          _toolMode == ToolMode.eraser
                              ? 80.0
                              : (_toolMode == ToolMode.highlighter
                                    ? 60.0
                                    : 20.0),
                        ),
                        min: 1.0,
                        max: _toolMode == ToolMode.eraser
                            ? 80.0
                            : (_toolMode == ToolMode.highlighter ? 60.0 : 20.0),
                        onChanged: (val) =>
                            setState(() => _currentStrokeWidth = val),
                        activeColor: _toolMode == ToolMode.eraser
                            ? Colors.grey
                            : _currentColor,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class DrawingPainter extends CustomPainter {
  final List<Stroke> strokes;
  final List<Offset> currentPoints;
  final Color color;
  final double strokeWidth;

  DrawingPainter({
    required this.strokes,
    required this.currentPoints,
    required this.color,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = stroke.strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      _drawPoints(canvas, stroke.points, paint);
    }

    if (currentPoints.isNotEmpty) {
      final paint = Paint()
        ..color = color
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      _drawPoints(canvas, currentPoints, paint);
    }
  }

  void _drawPoints(Canvas canvas, List<Offset> points, Paint paint) {
    if (points.length == 1) {
      canvas.drawPoints(ui.PointMode.points, points, paint);
    } else {
      for (int i = 0; i < points.length - 1; i++) {
        canvas.drawLine(points[i], points[i + 1], paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant DrawingPainter oldDelegate) => true;
}
