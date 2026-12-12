import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'package:image/image.dart' as img;

/// Visual filter applied to a cropped document page.
enum DocumentFilter {
  original,
  enhanced,
  blackAndWhite,
}

/// Normalized [0..1] quadrilateral corners for document cropping.
class DocumentQuad {
  final Offset topLeft;
  final Offset topRight;
  final Offset bottomRight;
  final Offset bottomLeft;

  const DocumentQuad({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
  });

  static const DocumentQuad full = DocumentQuad(
    topLeft: Offset(0, 0),
    topRight: Offset(1, 0),
    bottomRight: Offset(1, 1),
    bottomLeft: Offset(0, 1),
  );

  static const DocumentQuad defaultInset = DocumentQuad(
    topLeft: Offset(0.08, 0.08),
    topRight: Offset(0.92, 0.08),
    bottomRight: Offset(0.92, 0.92),
    bottomLeft: Offset(0.08, 0.92),
  );

  List<Offset> get corners => [topLeft, topRight, bottomRight, bottomLeft];

  DocumentQuad copyWithCorner(int index, Offset value) {
    final clamped = Offset(
      value.dx.clamp(0.0, 1.0),
      value.dy.clamp(0.0, 1.0),
    );
    switch (index) {
      case 0:
        return DocumentQuad(
          topLeft: clamped,
          topRight: topRight,
          bottomRight: bottomRight,
          bottomLeft: bottomLeft,
        );
      case 1:
        return DocumentQuad(
          topLeft: topLeft,
          topRight: clamped,
          bottomRight: bottomRight,
          bottomLeft: bottomLeft,
        );
      case 2:
        return DocumentQuad(
          topLeft: topLeft,
          topRight: topRight,
          bottomRight: clamped,
          bottomLeft: bottomLeft,
        );
      case 3:
        return DocumentQuad(
          topLeft: topLeft,
          topRight: topRight,
          bottomRight: bottomRight,
          bottomLeft: clamped,
        );
      default:
        return this;
    }
  }
}

/// Pure-Dart document edge detector and perspective warp processor.
///
/// Runs heavy pixel operations in a background isolate via [Isolate.run].
class DocumentImageProcessor {
  const DocumentImageProcessor();

  /// Normalizes EXIF orientation so UI display and crop coordinates match.
  Future<Uint8List> normalizeOrientation(Uint8List imageBytes) {
    return Isolate.run(() => _normalizeOrientationSync(imageBytes));
  }

  /// Automatically detects the 4 corners of a document in [imageBytes].
  /// Returns normalized [0..1] coordinates, falling back to [DocumentQuad.defaultInset]
  /// if no clear document boundary is found.
  Future<DocumentQuad> detectDocumentCorners(Uint8List imageBytes) async {
    final raw = await Isolate.run(() => _detectCornersSync(imageBytes));
    return DocumentQuad(
      topLeft: Offset(raw[0], raw[1]),
      topRight: Offset(raw[2], raw[3]),
      bottomRight: Offset(raw[4], raw[5]),
      bottomLeft: Offset(raw[6], raw[7]),
    );
  }

  /// Applies perspective warp (dewarp) using [quad], optional [filter], and
  /// [quarterTurns] rotation, returning JPEG bytes.
  Future<Uint8List> warpAndEnhanceDocument(
    Uint8List imageBytes,
    DocumentQuad quad, {
    DocumentFilter filter = DocumentFilter.original,
    int quarterTurns = 0,
  }) {
    final quadList = <double>[
      quad.topLeft.dx,
      quad.topLeft.dy,
      quad.topRight.dx,
      quad.topRight.dy,
      quad.bottomRight.dx,
      quad.bottomRight.dy,
      quad.bottomLeft.dx,
      quad.bottomLeft.dy,
    ];
    return Isolate.run(
      () => _warpAndEnhanceSync(
        imageBytes,
        quadList,
        filter.index,
        quarterTurns,
      ),
    );
  }
}

Uint8List _normalizeOrientationSync(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return bytes;
  final baked = img.bakeOrientation(decoded);
  // If orientation was already normal (1) and it's JPEG, return original bytes
  // to avoid unnecessary re-encoding.
  final orientation = decoded.exif.imageIfd.orientation;
  if ((orientation == null || orientation == 1) &&
      bytes.length >= 2 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8) {
    return bytes;
  }
  return Uint8List.fromList(img.encodeJpg(baked, quality: 92));
}

List<double> _detectCornersSync(Uint8List bytes) {
  final fallback = <double>[0.08, 0.08, 0.92, 0.08, 0.92, 0.92, 0.08, 0.92];
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return fallback;

  final oriented = img.bakeOrientation(decoded);
  final origW = oriented.width;
  final origH = oriented.height;
  if (origW < 16 || origH < 16) return fallback;

  // Downscale for fast edge detection (~240px max dimension)
  const maxDim = 240;
  final scale = math.min(maxDim / origW, maxDim / origH);
  final w = math.max(32, (origW * scale).round());
  final h = math.max(32, (origH * scale).round());
  final small = img.copyResize(oriented, width: w, height: h);

  // Convert to grayscale luminance [0..255]
  final gray = Float64List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final p = small.getPixel(x, y);
      gray[y * w + x] = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
    }
  }

  // 3x3 Gaussian blur to suppress paper texture / noise
  final blurred = Float64List(w * h);
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final idx = y * w + x;
      blurred[idx] = (gray[idx - w - 1] +
              2 * gray[idx - w] +
              gray[idx - w + 1] +
              2 * gray[idx - 1] +
              4 * gray[idx] +
              2 * gray[idx + 1] +
              gray[idx + w - 1] +
              2 * gray[idx + w] +
              gray[idx + w + 1]) /
          16.0;
    }
  }

  // Sobel gradient magnitude
  final edges = Float64List(w * h);
  var sum = 0.0;
  var count = 0;
  for (var y = 2; y < h - 2; y++) {
    for (var x = 2; x < w - 2; x++) {
      final idx = y * w + x;
      final gx = -blurred[idx - w - 1] +
          blurred[idx - w + 1] -
          2 * blurred[idx - 1] +
          2 * blurred[idx + 1] -
          blurred[idx + w - 1] +
          blurred[idx + w + 1];
      final gy = -blurred[idx - w - 1] -
          2 * blurred[idx - w] -
          blurred[idx - w + 1] +
          blurred[idx + w - 1] +
          2 * blurred[idx + w] +
          blurred[idx + w + 1];
      final mag = math.sqrt(gx * gx + gy * gy);
      edges[idx] = mag;
      sum += mag;
      count++;
    }
  }

  if (count == 0) return fallback;
  final mean = sum / count;
  var varSum = 0.0;
  for (var y = 2; y < h - 2; y++) {
    for (var x = 2; x < w - 2; x++) {
      final diff = edges[y * w + x] - mean;
      varSum += diff * diff;
    }
  }
  final stdDev = math.sqrt(varSum / count);
  final threshold = math.max(35.0, mean + 1.2 * stdDev);

  // March inward from each of the 4 borders along scanlines to collect
  // candidate boundary points for Top, Bottom, Left, and Right edges.
  final topPts = <(double, double)>[];
  final bottomPts = <(double, double)>[];
  final leftPts = <(double, double)>[];
  final rightPts = <(double, double)>[];

  final xStart = (w * 0.15).round();
  final xEnd = (w * 0.85).round();
  final yStart = (h * 0.15).round();
  final yEnd = (h * 0.85).round();
  final xStep = math.max(1, (xEnd - xStart) ~/ 24);
  final yStep = math.max(1, (yEnd - yStart) ~/ 24);
  final marginX = math.max(2, (w * 0.02).round());
  final marginY = math.max(2, (h * 0.02).round());

  for (var x = xStart; x <= xEnd; x += xStep) {
    for (var y = marginY; y < h ~/ 2; y++) {
      if (edges[y * w + x] >= threshold) {
        topPts.add((x.toDouble(), y.toDouble()));
        break;
      }
    }
    for (var y = h - 1 - marginY; y > h ~/ 2; y--) {
      if (edges[y * w + x] >= threshold) {
        bottomPts.add((x.toDouble(), y.toDouble()));
        break;
      }
    }
  }

  for (var y = yStart; y <= yEnd; y += yStep) {
    for (var x = marginX; x < w ~/ 2; x++) {
      if (edges[y * w + x] >= threshold) {
        leftPts.add((x.toDouble(), y.toDouble()));
        break;
      }
    }
    for (var x = w - 1 - marginX; x > w ~/ 2; x--) {
      if (edges[y * w + x] >= threshold) {
        rightPts.add((x.toDouble(), y.toDouble()));
        break;
      }
    }
  }

  if (topPts.length < 4 ||
      bottomPts.length < 4 ||
      leftPts.length < 4 ||
      rightPts.length < 4) {
    return fallback;
  }

  // Fit robust lines: y = m*x + b for top/bottom, x = m*y + b for left/right
  final topLine = _fitRobustLine(topPts, horizontal: true);
  final bottomLine = _fitRobustLine(bottomPts, horizontal: true);
  final leftLine = _fitRobustLine(leftPts, horizontal: false);
  final rightLine = _fitRobustLine(rightPts, horizontal: false);

  final tl = _intersectHvLines(topLine, leftLine);
  final tr = _intersectHvLines(topLine, rightLine);
  final br = _intersectHvLines(bottomLine, rightLine);
  final bl = _intersectHvLines(bottomLine, leftLine);

  if (tl == null || tr == null || br == null || bl == null) {
    return fallback;
  }

  final normalized = <double>[
    (tl.$1 / w).clamp(0.0, 1.0),
    (tl.$2 / h).clamp(0.0, 1.0),
    (tr.$1 / w).clamp(0.0, 1.0),
    (tr.$2 / h).clamp(0.0, 1.0),
    (br.$1 / w).clamp(0.0, 1.0),
    (br.$2 / h).clamp(0.0, 1.0),
    (bl.$1 / w).clamp(0.0, 1.0),
    (bl.$2 / h).clamp(0.0, 1.0),
  ];

  // Validate area and convexity
  final area = _quadArea(normalized);
  if (area < 0.15 || area > 0.99 || !_isConvexQuad(normalized)) {
    return fallback;
  }

  return normalized;
}

/// Fits a line using RANSAC-style best inlier count among point pairs.
/// For horizontal lines: returns (m, b) for y = m*x + b.
/// For vertical lines: returns (m, b) for x = m*y + b.
(double, double) _fitRobustLine(
  List<(double, double)> pts, {
  required bool horizontal,
}) {
  final coords = horizontal
      ? pts
      : pts.map((p) => (p.$2, p.$1)).toList();

  var bestM = 0.0;
  var bestB = coords[coords.length ~/ 2].$2;
  var bestInliers = -1;

  for (var i = 0; i < coords.length; i++) {
    for (var j = i + 1; j < coords.length; j++) {
      final dx = coords[j].$1 - coords[i].$1;
      if (dx.abs() < 1e-3) continue;
      final m = (coords[j].$2 - coords[i].$2) / dx;
      // Document edges shouldn't be tilted more than ~45 degrees
      if (m.abs() > 1.0) continue;
      final b = coords[i].$2 - m * coords[i].$1;

      var inliers = 0;
      for (final p in coords) {
        final dist = (p.$2 - (m * p.$1 + b)).abs();
        if (dist <= 3.0) inliers++;
      }
      if (inliers > bestInliers) {
        bestInliers = inliers;
        bestM = m;
        bestB = b;
      }
    }
  }
  return (bestM, bestB);
}

/// Intersects horizontal line y = mh*x + bh with vertical line x = mv*y + bv.
(double, double)? _intersectHvLines((double, double) hLine, (double, double) vLine) {
  final mh = hLine.$1;
  final bh = hLine.$2;
  final mv = vLine.$1;
  final bv = vLine.$2;

  final denom = 1.0 - mh * mv;
  if (denom.abs() < 1e-6) return null;
  final y = (mh * bv + bh) / denom;
  final x = mv * y + bv;
  return (x, y);
}

double _quadArea(List<double> q) {
  var sum = 0.0;
  for (var i = 0; i < 4; i++) {
    final j = (i + 1) % 4;
    sum += q[i * 2] * q[j * 2 + 1] - q[j * 2] * q[i * 2 + 1];
  }
  return sum.abs() * 0.5;
}

bool _isConvexQuad(List<double> q) {
  double? sign;
  for (var i = 0; i < 4; i++) {
    final i1 = (i + 1) % 4;
    final i2 = (i + 2) % 4;
    final dx1 = q[i1 * 2] - q[i * 2];
    final dy1 = q[i1 * 2 + 1] - q[i * 2 + 1];
    final dx2 = q[i2 * 2] - q[i1 * 2];
    final dy2 = q[i2 * 2 + 1] - q[i1 * 2 + 1];
    final cross = dx1 * dy2 - dy1 * dx2;
    if (cross.abs() < 1e-6) return false;
    if (sign == null) {
      sign = cross;
    } else if (sign * cross < 0) {
      return false;
    }
  }
  return true;
}

Uint8List _warpAndEnhanceSync(
  Uint8List bytes,
  List<double> q,
  int filterIndex,
  int quarterTurns,
) {
  final filter = DocumentFilter.values[filterIndex];
  final turns = ((quarterTurns % 4) + 4) % 4;

  // Fast path: full-frame original with no rotation needs no resampling
  final isFullQuad = q[0] < 1e-3 &&
      q[1] < 1e-3 &&
      (q[2] - 1.0).abs() < 1e-3 &&
      q[3] < 1e-3 &&
      (q[4] - 1.0).abs() < 1e-3 &&
      (q[5] - 1.0).abs() < 1e-3 &&
      q[6] < 1e-3 &&
      (q[7] - 1.0).abs() < 1e-3;
  if (isFullQuad && filter == DocumentFilter.original && turns == 0) {
    return _normalizeOrientationSync(bytes);
  }

  final decoded = img.decodeImage(bytes);
  if (decoded == null) {
    throw ArgumentError('Unable to decode image for cropping.');
  }

  final src = img.bakeOrientation(decoded);
  final sw = src.width.toDouble();
  final sh = src.height.toDouble();

  final sx0 = q[0] * sw;
  final sy0 = q[1] * sh;
  final sx1 = q[2] * sw;
  final sy1 = q[3] * sh;
  final sx2 = q[4] * sw;
  final sy2 = q[5] * sh;
  final sx3 = q[6] * sw;
  final sy3 = q[7] * sh;

  double dist(double ax, double ay, double bx, double by) {
    final dx = bx - ax;
    final dy = by - ay;
    return math.sqrt(dx * dx + dy * dy);
  }

  final topW = dist(sx0, sy0, sx1, sy1);
  final bottomW = dist(sx3, sy3, sx2, sy2);
  final leftH = dist(sx0, sy0, sx3, sy3);
  final rightH = dist(sx1, sy1, sx2, sy2);

  var outW = math.max(16, ((topW + bottomW) * 0.5).round());
  var outH = math.max(16, ((leftH + rightH) * 0.5).round());

  const maxOutDim = 3200;
  if (outW > maxOutDim || outH > maxOutDim) {
    final s = math.min(maxOutDim / outW, maxOutDim / outH);
    outW = math.max(16, (outW * s).round());
    outH = math.max(16, (outH * s).round());
  }

  // Solve homography mapping destination rectangle -> source quad
  final h = _computeHomography(
    dst: [
      (0.0, 0.0),
      (outW - 1.0, 0.0),
      (outW - 1.0, outH - 1.0),
      (0.0, outH - 1.0),
    ],
    src: [
      (sx0, sy0),
      (sx1, sy1),
      (sx2, sy2),
      (sx3, sy3),
    ],
  );

  var out = img.Image(width: outW, height: outH);
  final maxX = src.width - 1;
  final maxY = src.height - 1;

  for (var y = 0; y < outH; y++) {
    for (var x = 0; x < outW; x++) {
      final denom = h[6] * x + h[7] * y + 1.0;
      if (denom.abs() < 1e-8) continue;
      final u = ((h[0] * x + h[1] * y + h[2]) / denom).clamp(0.0, maxX.toDouble());
      final v = ((h[3] * x + h[4] * y + h[5]) / denom).clamp(0.0, maxY.toDouble());

      final x0 = u.floor();
      final y0 = v.floor();
      final x1 = math.min(x0 + 1, maxX);
      final y1 = math.min(y0 + 1, maxY);
      final fx = u - x0;
      final fy = v - y0;

      final p00 = src.getPixel(x0, y0);
      final p10 = src.getPixel(x1, y0);
      final p01 = src.getPixel(x0, y1);
      final p11 = src.getPixel(x1, y1);

      final w00 = (1 - fx) * (1 - fy);
      final w10 = fx * (1 - fy);
      final w01 = (1 - fx) * fy;
      final w11 = fx * fy;

      final r = (p00.r * w00 + p10.r * w10 + p01.r * w01 + p11.r * w11).round();
      final g = (p00.g * w00 + p10.g * w10 + p01.g * w01 + p11.g * w11).round();
      final b = (p00.b * w00 + p10.b * w10 + p01.b * w01 + p11.b * w11).round();

      out.setPixelRgb(x, y, r, g, b);
    }
  }

  if (filter == DocumentFilter.enhanced) {
    out = img.adjustColor(out, contrast: 1.25, brightness: 1.05);
    out = _sharpenImage(out, amount: 0.40);
  } else if (filter == DocumentFilter.blackAndWhite) {
    out = img.grayscale(out);
    out = img.adjustColor(out, contrast: 1.6, brightness: 1.12);
    out = _sharpenImage(out, amount: 0.45);
  } else {
    // Subtle unsharp mask to counteract bilinear warp softening
    out = _sharpenImage(out, amount: 0.25);
  }

  if (turns != 0) {
    out = img.copyRotate(out, angle: turns * 90);
  }

  return Uint8List.fromList(img.encodeJpg(out, quality: 94));
}

/// Applies a fast 3x3 unsharp-mask kernel to keep scanned text crisp.
img.Image _sharpenImage(img.Image src, {required double amount}) {
  final w = src.width;
  final h = src.height;
  if (w < 3 || h < 3 || amount <= 0) return src;

  final dst = img.Image.from(src);
  final centerWeight = 1.0 + 4.0 * amount;

  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final c = src.getPixel(x, y);
      final n = src.getPixel(x, y - 1);
      final s = src.getPixel(x, y + 1);
      final e = src.getPixel(x + 1, y);
      final wPx = src.getPixel(x - 1, y);

      final r = (c.r * centerWeight - (n.r + s.r + e.r + wPx.r) * amount)
          .round()
          .clamp(0, 255);
      final g = (c.g * centerWeight - (n.g + s.g + e.g + wPx.g) * amount)
          .round()
          .clamp(0, 255);
      final b = (c.b * centerWeight - (n.b + s.b + e.b + wPx.b) * amount)
          .round()
          .clamp(0, 255);

      dst.setPixelRgb(x, y, r, g, b);
    }
  }
  return dst;
}

/// Solves 8x8 linear system for planar homography coefficients [h0..h7] with h8 = 1.
List<double> _computeHomography({
  required List<(double, double)> dst,
  required List<(double, double)> src,
}) {
  final a = List.generate(8, (_) => Float64List(9));

  for (var i = 0; i < 4; i++) {
    final x = dst[i].$1;
    final y = dst[i].$2;
    final u = src[i].$1;
    final v = src[i].$2;

    final r0 = i * 2;
    a[r0][0] = x;
    a[r0][1] = y;
    a[r0][2] = 1;
    a[r0][6] = -u * x;
    a[r0][7] = -u * y;
    a[r0][8] = u;

    final r1 = i * 2 + 1;
    a[r1][3] = x;
    a[r1][4] = y;
    a[r1][5] = 1;
    a[r1][6] = -v * x;
    a[r1][7] = -v * y;
    a[r1][8] = v;
  }

  // Gaussian elimination with partial pivoting
  for (var col = 0; col < 8; col++) {
    var pivot = col;
    for (var row = col + 1; row < 8; row++) {
      if (a[row][col].abs() > a[pivot][col].abs()) {
        pivot = row;
      }
    }
    final tmp = a[col];
    a[col] = a[pivot];
    a[pivot] = tmp;

    final div = a[col][col];
    if (div.abs() < 1e-10) continue;
    for (var c = col; c <= 8; c++) {
      a[col][c] /= div;
    }

    for (var row = 0; row < 8; row++) {
      if (row == col) continue;
      final factor = a[row][col];
      for (var c = col; c <= 8; c++) {
        a[row][c] -= factor * a[col][c];
      }
    }
  }

  return List<double>.generate(8, (i) => a[i][8]);
}
