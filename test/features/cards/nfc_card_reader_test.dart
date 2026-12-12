import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one/features/cards/domain/scanned_card_data.dart';
import 'package:one/features/cards/presentation/scanner/nfc_card_scanner_sheet.dart';
import 'package:one/features/cards/services/nfc_card_reader_service.dart';

void main() {
  group('NfcCardReaderService Unit Tests', () {
    test('successfully extracts and formats Visa card data', () async {
      final service = NfcCardReaderService(
        readExecutor: () async => {
          'pan': '4111222233334444',
          'expiry': '12/28',
          'cardholder': 'JOHN DOE',
        },
      );

      final data = await service.readCard();
      expect(data, isNotNull);
      expect(data!.cardNumber, '4111 2222 3333 4444');
      expect(data.expiryDate, '12/28');
      expect(data.cardholderName, 'JOHN DOE');
      expect(data.cardType, 'Visa');
    });

    test('formats unslashed MMYY expiry date into MM/YY', () async {
      final service = NfcCardReaderService(
        readExecutor: () async => {
          'pan': '5500000000000004',
          'expiry': '0829',
          'cardholder': 'JANE DOE',
        },
      );

      final data = await service.readCard();
      expect(data, isNotNull);
      expect(data!.cardNumber, '5500 0000 0000 0004');
      expect(data.expiryDate, '08/29');
      expect(data.cardType, 'MasterCard');
    });

    test('detects American Express 15-digit card', () async {
      final service = NfcCardReaderService(
        readExecutor: () async => {
          'pan': '378282246310005',
          'expiry': '11/26',
        },
      );

      final data = await service.readCard();
      expect(data, isNotNull);
      expect(data!.cardNumber, '3782 8224 6310 005');
      expect(data.cardType, 'American Express');
      expect(data.cardholderName, isNull);
    });

    test('returns null when card returns empty or null map', () async {
      final service = NfcCardReaderService(
        readExecutor: () async => null,
      );

      final data = await service.readCard();
      expect(data, isNull);
    });

    test('returns null when pan is missing', () async {
      final service = NfcCardReaderService(
        readExecutor: () async => {'expiry': '12/28'},
      );

      final data = await service.readCard();
      expect(data, isNull);
    });

    test('handles stopReading gracefully', () async {
      bool stopped = false;
      final service = NfcCardReaderService(
        stopExecutor: () async {
          stopped = true;
        },
      );

      await service.stopReading();
      expect(stopped, isTrue);
    });
  });

  group('NfcCardScannerSheet Widget Tests', () {
    testWidgets('renders listening state and cancels cleanly', (tester) async {
      final completer = Completer<Map<String, String>?>();
      final mockService = NfcCardReaderService(
        readExecutor: () => completer.future,
        stopExecutor: () async {
          if (!completer.isCompleted) completer.complete(null);
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            nfcCardReaderServiceProvider.overrideWithValue(mockService),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => NfcCardScannerSheet.show(context),
                  child: const Text('Open NFC'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open NFC'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Tap Card to Read'), findsOneWidget);
      expect(find.text('Ready to scan • Hold card to phone'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.byIcon(Icons.contactless_rounded), findsOneWidget);

      await tester.tap(find.text('Cancel'), warnIfMissed: false);
      completer.complete(null);
      await tester.pumpAndSettle();
    });

    testWidgets('handles successful read and pops with data', (tester) async {
      ScannedCardData? resultData;
      final mockService = NfcCardReaderService(
        readExecutor: () async => {
          'pan': '4111 2222 3333 4444',
          'expiry': '12/28',
          'cardholder': 'ALICE SMITH',
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            nfcCardReaderServiceProvider.overrideWithValue(mockService),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    resultData = await NfcCardScannerSheet.show(context);
                  },
                  child: const Text('Open NFC'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open NFC'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Visa (•••• 4444) detected!'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));

      // Wait for success timer to pop the sheet
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();

      expect(resultData, isNotNull);
      expect(resultData!.cardNumber, '4111 2222 3333 4444');
      expect(resultData!.cardholderName, 'ALICE SMITH');
    });

    testWidgets('handles error state and provides Try Again', (tester) async {
      final mockService = NfcCardReaderService(
        readExecutor: () async => throw Exception('Card connection lost'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            nfcCardReaderServiceProvider.overrideWithValue(mockService),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => NfcCardScannerSheet.show(context),
                  child: const Text('Open NFC'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open NFC'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.textContaining('Card read interrupted. Hold your card steady and try again'), findsOneWidget);
      expect(find.text('Try Again'), findsOneWidget);
      expect(find.text('Scan with Camera Instead'), findsOneWidget);

      await tester.tap(find.text('Cancel'), warnIfMissed: false);
      await tester.pumpAndSettle();
    });
  });
}
