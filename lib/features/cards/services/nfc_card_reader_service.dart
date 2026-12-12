import 'package:emv_nfc_reader/emv_nfc_reader.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../domain/scanned_card_data.dart';
import 'card_parser.dart';

typedef NfcExecutor = Future<Map<String, String>?> Function();
typedef NfcStopExecutor = Future<void> Function();

/// Service to coordinate on-device NFC tap reading of contactless EMV payment cards.
class NfcCardReaderService {
  final EmvNfcReader _reader;
  final NfcExecutor? _customReadExecutor;
  final NfcStopExecutor? _customStopExecutor;

  NfcCardReaderService({
    EmvNfcReader? reader,
    NfcExecutor? readExecutor,
    NfcStopExecutor? stopExecutor,
  })  : _reader = reader ?? EmvNfcReader(),
        _customReadExecutor = readExecutor,
        _customStopExecutor = stopExecutor;

  /// Whether NFC card reading is supported on this platform.
  bool get isPlatformSupported =>
      _customReadExecutor != null ||
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  /// Starts listening for an NFC card tap and reads public EMV card data.
  Future<ScannedCardData?> readCard() async {
    if (!isPlatformSupported) {
      debugPrint(
        'NFC card reading is not supported on this platform (${defaultTargetPlatform.name}).',
      );
      return null;
    }

    try {
      final Map<String, String>? rawData;
      if (_customReadExecutor != null) {
        rawData = await _customReadExecutor();
      } else {
        rawData = await _reader.startReading();
      }

      if (rawData == null || rawData.isEmpty) {
        return null;
      }

      final pan = rawData['pan'];
      if (pan == null || pan.trim().isEmpty) {
        return null;
      }

      // Format PAN into 4-digit chunks
      final cleanPan = pan.replaceAll(RegExp(r'\D'), '');
      final buffer = StringBuffer();
      for (int i = 0; i < cleanPan.length; i++) {
        if (i > 0 && i % 4 == 0) buffer.write(' ');
        buffer.write(cleanPan[i]);
      }
      final formattedCardNumber = buffer.toString();

      // Format Expiry: can be "05/27" or "0527"
      String? formattedExpiry = rawData['expiry']?.trim();
      if (formattedExpiry != null && formattedExpiry.isNotEmpty) {
        final cleanExpiry = formattedExpiry.replaceAll(RegExp(r'\D'), '');
        if (cleanExpiry.length == 4 && !formattedExpiry.contains('/')) {
          formattedExpiry =
              '${cleanExpiry.substring(0, 2)}/${cleanExpiry.substring(2, 4)}';
        }
      }

      // Cardholder Name
      String? cardholder = rawData['cardholder']?.trim();
      if (cardholder != null && cardholder.isEmpty) {
        cardholder = null;
      }

      final cardType = CardParser.detectCardType(cleanPan);

      return ScannedCardData(
        cardNumber: formattedCardNumber,
        expiryDate: formattedExpiry,
        cardholderName: cardholder,
        cardType: cardType,
      );
    } catch (e) {
      debugPrint('NFC readCard failed: $e');
      rethrow;
    }
  }

  /// Stops NFC reader mode.
  Future<void> stopReading() async {
    try {
      if (_customStopExecutor != null) {
        await _customStopExecutor();
      } else if (isPlatformSupported) {
        await _reader.stopReading();
      }
    } catch (e) {
      debugPrint('NFC stopReading failed: $e');
    }
  }
}

final nfcCardReaderServiceProvider = Provider<NfcCardReaderService>((ref) {
  return NfcCardReaderService();
});
