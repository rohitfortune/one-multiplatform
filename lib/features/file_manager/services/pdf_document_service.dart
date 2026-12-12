import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';

import 'document_image_processor.dart';

/// Represents a single scanned/imported page ready to be compiled into a PDF.
class ScannedPage {
  final Uint8List imageBytes;
  final int quarterTurns; // 0, 1, 2, 3 (clockwise 90-degree increments)
  final Uint8List? originalBytes;
  final DocumentQuad quad;
  final DocumentFilter filter;

  const ScannedPage({
    required this.imageBytes,
    this.quarterTurns = 0,
    this.originalBytes,
    this.quad = DocumentQuad.full,
    this.filter = DocumentFilter.original,
  });

  ScannedPage copyWith({
    Uint8List? imageBytes,
    int? quarterTurns,
    Uint8List? originalBytes,
    DocumentQuad? quad,
    DocumentFilter? filter,
  }) {
    return ScannedPage(
      imageBytes: imageBytes ?? this.imageBytes,
      quarterTurns: quarterTurns ?? this.quarterTurns,
      originalBytes: originalBytes ?? this.originalBytes,
      quad: quad ?? this.quad,
      filter: filter ?? this.filter,
    );
  }
}

class DecodedRgbImage {
  final int width;
  final int height;
  final Uint8List rgbBytes;

  const DecodedRgbImage({
    required this.width,
    required this.height,
    required this.rgbBytes,
  });
}

typedef RgbImageDecoder = Future<DecodedRgbImage> Function(Uint8List bytes);

/// Pure-Dart multi-page PDF generator for scanned document images.
///
/// Embeds JPEG images natively via `/DCTDecode` and decodes other image formats
/// (PNG, WebP, etc.) into zlib-compressed `/FlateDecode` RGB24 streams.
class PdfDocumentService {
  static const double _defaultPageWidthPt = 595.28; // A4 width in points

  final RgbImageDecoder _rgbDecoder;

  PdfDocumentService({RgbImageDecoder? rgbDecoder})
      : _rgbDecoder = rgbDecoder ?? _defaultFlutterRgbDecoder;

  /// Generates a multi-page PDF document from [pages].
  /// Throws [ArgumentError] if [pages] is empty or contains invalid image data.
  Future<Uint8List> createMultiPagePdf(List<ScannedPage> pages) async {
    if (pages.isEmpty) {
      throw ArgumentError('At least one page is required to create a PDF.');
    }

    final preparedImages = <_PreparedPdfImage>[];
    for (var i = 0; i < pages.length; i++) {
      final page = pages[i];
      if (page.imageBytes.isEmpty) {
        throw ArgumentError('Page ${i + 1} has empty image data.');
      }
      preparedImages.add(await _prepareImage(page.imageBytes));
    }

    final builder = BytesBuilder(copy: false);
    final offsets = <int>[];

    void writeAscii(String s) {
      builder.add(ascii.encode(s));
    }

    // PDF Header with binary comment bytes
    writeAscii('%PDF-1.4\n');
    builder.add(const [0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]);

    final pageCount = pages.length;
    // Object IDs:
    // 1 = Catalog
    // 2 = Pages
    // For each page i (0..N-1):
    //   pageObjId    = 3 + i * 3
    //   contentObjId = 4 + i * 3
    //   imageObjId   = 5 + i * 3
    final totalObjects = 3 + pageCount * 3;
    // Reserve space for offsets[1..totalObjects-1]
    offsets.addAll(List<int>.filled(totalObjects, 0));

    // 1: Catalog
    offsets[1] = builder.length;
    writeAscii('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');

    // 2: Pages
    final kids = List.generate(pageCount, (i) => '${3 + i * 3} 0 R').join(' ');
    offsets[2] = builder.length;
    writeAscii('2 0 obj\n<< /Type /Pages /Kids [$kids] /Count $pageCount >>\nendobj\n');

    for (var i = 0; i < pageCount; i++) {
      final page = pages[i];
      final img = preparedImages[i];
      final turns = ((page.quarterTurns % 4) + 4) % 4;
      final isOddRotation = turns == 1 || turns == 3;

      final displayW = isOddRotation ? img.height : img.width;
      final displayH = isOddRotation ? img.width : img.height;

      // Scale page width to A4 width (595.28 pt) while preserving aspect ratio
      final pageW = _defaultPageWidthPt;
      final pageH = pageW * (displayH / displayW);

      final pageObjId = 3 + i * 3;
      final contentObjId = 4 + i * 3;
      final imageObjId = 5 + i * 3;

      // Page object
      offsets[pageObjId] = builder.length;
      writeAscii(
        '$pageObjId 0 obj\n'
        '<< /Type /Page /Parent 2 0 R '
        '/MediaBox [0 0 ${_fmt(pageW)} ${_fmt(pageH)}] '
        '/Resources << /XObject << /Im0 $imageObjId 0 R >> >> '
        '/Contents $contentObjId 0 R >>\n'
        'endobj\n',
      );

      // Content stream with CTM for rotation
      final ctm = _buildCtm(turns, pageW, pageH);
      final contentStr = 'q\n$ctm cm\n/Im0 Do\nQ\n';
      final contentBytes = ascii.encode(contentStr);

      offsets[contentObjId] = builder.length;
      writeAscii(
        '$contentObjId 0 obj\n'
        '<< /Length ${contentBytes.length} >>\n'
        'stream\n',
      );
      builder.add(contentBytes);
      writeAscii('\nendstream\nendobj\n');

      // Image XObject
      offsets[imageObjId] = builder.length;
      writeAscii(
        '$imageObjId 0 obj\n'
        '<< /Type /XObject /Subtype /Image '
        '/Width ${img.width} /Height ${img.height} '
        '/ColorSpace /DeviceRGB /BitsPerComponent 8 '
        '/Filter /${img.filter} '
        '/Length ${img.streamBytes.length} >>\n'
        'stream\n',
      );
      builder.add(img.streamBytes);
      writeAscii('\nendstream\nendobj\n');
    }

    // Cross-reference table
    final xrefOffset = builder.length;
    writeAscii('xref\n0 $totalObjects\n');
    writeAscii('0000000000 65535 f \n');
    for (var id = 1; id < totalObjects; id++) {
      final offsetStr = offsets[id].toString().padLeft(10, '0');
      writeAscii('$offsetStr 00000 n \n');
    }

    // Trailer
    writeAscii(
      'trailer\n'
      '<< /Size $totalObjects /Root 1 0 R >>\n'
      'startxref\n'
      '$xrefOffset\n'
      '%%EOF\n',
    );

    return builder.toBytes();
  }

  String _buildCtm(int quarterTurns, double pageW, double pageH) {
    final w = _fmt(pageW);
    final h = _fmt(pageH);
    switch (quarterTurns) {
      case 1: // 90 deg clockwise
        return '0 -$h $w 0 0 $h';
      case 2: // 180 deg
        return '-$w 0 0 -$h $w $h';
      case 3: // 270 deg clockwise
        return '0 $h -$w 0 $w 0';
      default: // 0 deg
        return '$w 0 0 $h 0 0';
    }
  }

  String _fmt(double v) => v.toStringAsFixed(2);

  Future<_PreparedPdfImage> _prepareImage(Uint8List bytes) async {
    final jpegDims = tryParseJpegDimensions(bytes);
    if (jpegDims != null) {
      return _PreparedPdfImage(
        width: jpegDims.$1,
        height: jpegDims.$2,
        filter: 'DCTDecode',
        streamBytes: bytes,
      );
    }

    final decoded = await _rgbDecoder(bytes);
    if (decoded.width <= 0 || decoded.height <= 0) {
      throw ArgumentError('Decoded image has invalid dimensions.');
    }
    final compressed = const ZLibEncoder().encode(decoded.rgbBytes);
    return _PreparedPdfImage(
      width: decoded.width,
      height: decoded.height,
      filter: 'FlateDecode',
      streamBytes: Uint8List.fromList(compressed),
    );
  }

  /// Parses (width, height) from a JPEG SOF0/SOF2 marker, or returns null
  /// if [bytes] is not a valid JPEG.
  static (int, int)? tryParseJpegDimensions(Uint8List bytes) {
    if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) {
      return null;
    }

    var offset = 2;
    while (offset < bytes.length - 1) {
      // Find next marker 0xFF
      if (bytes[offset] != 0xFF) {
        offset++;
        continue;
      }
      while (offset < bytes.length && bytes[offset] == 0xFF) {
        offset++;
      }
      if (offset >= bytes.length) break;

      final marker = bytes[offset++];

      // Standalone markers without length
      if (marker == 0xD8 ||
          marker == 0xD9 ||
          marker == 0x01 ||
          (marker >= 0xD0 && marker <= 0xD7)) {
        continue;
      }

      if (offset + 2 > bytes.length) break;
      final segmentLength = (bytes[offset] << 8) | bytes[offset + 1];
      if (segmentLength < 2 || offset + segmentLength > bytes.length) {
        break;
      }

      // SOF0..SOF3, SOF5..SOF7, SOF9..SOF11, SOF13..SOF15
      final isSof = (marker >= 0xC0 && marker <= 0xC3) ||
          (marker >= 0xC5 && marker <= 0xC7) ||
          (marker >= 0xC9 && marker <= 0xCB) ||
          (marker >= 0xCD && marker <= 0xCF);

      if (isSof && segmentLength >= 7) {
        final height = (bytes[offset + 3] << 8) | bytes[offset + 4];
        final width = (bytes[offset + 5] << 8) | bytes[offset + 6];
        if (width > 0 && height > 0) {
          return (width, height);
        }
        return null;
      }

      offset += segmentLength;
    }
    return null;
  }

  static Future<DecodedRgbImage> _defaultFlutterRgbDecoder(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (byteData == null) {
        throw StateError('Failed to extract RGBA bytes from image.');
      }
      final rgba = byteData.buffer.asUint8List();
      final pixelCount = image.width * image.height;
      final rgb = Uint8List(pixelCount * 3);
      for (var p = 0, s = 0, d = 0; p < pixelCount; p++, s += 4, d += 3) {
        final a = rgba[s + 3];
        if (a == 255) {
          rgb[d] = rgba[s];
          rgb[d + 1] = rgba[s + 1];
          rgb[d + 2] = rgba[s + 2];
        } else {
          // Composite onto white background
          final invA = 255 - a;
          rgb[d] = ((rgba[s] * a + 255 * invA) ~/ 255);
          rgb[d + 1] = ((rgba[s + 1] * a + 255 * invA) ~/ 255);
          rgb[d + 2] = ((rgba[s + 2] * a + 255 * invA) ~/ 255);
        }
      }
      return DecodedRgbImage(
        width: image.width,
        height: image.height,
        rgbBytes: rgb,
      );
    } finally {
      image.dispose();
    }
  }
}

class _PreparedPdfImage {
  final int width;
  final int height;
  final String filter;
  final Uint8List streamBytes;

  const _PreparedPdfImage({
    required this.width,
    required this.height,
    required this.filter,
    required this.streamBytes,
  });
}
