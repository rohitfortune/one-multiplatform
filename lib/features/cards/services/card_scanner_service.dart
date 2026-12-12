import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import '../domain/scanned_card_data.dart';
import 'card_parser.dart';

typedef OcrProcessor = Future<String> Function(String imagePath);

/// Service to coordinate on-device OCR card scanning and text parsing.
class CardScannerService {
  final OcrProcessor? _customOcrProcessor;

  CardScannerService({OcrProcessor? ocrProcessor})
      : _customOcrProcessor = ocrProcessor;

  /// Whether native ML Kit OCR is supported on this platform.
  bool get isPlatformSupported =>
      _customOcrProcessor != null ||
      (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS));

  /// Scans an image file, runs OCR, extracts card data,
  /// and wipes the image from storage to guarantee zero-knowledge privacy.
  Future<ScannedCardData> scanImage(
    XFile imageFile, {
    bool deleteAfterScan = true,
  }) async {
    try {
      String rawText = '';

      if (_customOcrProcessor != null) {
        rawText = await _customOcrProcessor(imageFile.path);
      } else if (isPlatformSupported) {
        try {
          final inputImage = InputImage.fromFilePath(imageFile.path);
          final textRecognizer =
              TextRecognizer(script: TextRecognitionScript.latin);
          try {
            final recognizedText =
                await textRecognizer.processImage(inputImage);
            rawText = recognizedText.text;
          } finally {
            try {
              await textRecognizer.close();
            } catch (_) {}
          }
        } catch (e) {
          debugPrint('OCR processImage failed or plugin missing: $e');
          return const ScannedCardData();
        }
      } else {
        debugPrint('Card scanning OCR is not supported on this platform (${defaultTargetPlatform.name}).');
        return const ScannedCardData();
      }

      return CardParser.parse(rawText);
    } finally {
      if (deleteAfterScan) {
        _deleteTemporaryImage(imageFile.path);
      }
    }
  }

  /// Deletes temporary image file to uphold zero-knowledge privacy
  void _deleteTemporaryImage(String path) {
    try {
      final file = File(path);
      if (file.existsSync()) {
        file.deleteSync();
      }
    } catch (e) {
      debugPrint('Failed to delete temporary scanned card image: $e');
    }
  }
}

final cardScannerServiceProvider = Provider<CardScannerService>((ref) {
  return CardScannerService();
});
