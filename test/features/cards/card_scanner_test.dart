import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:one/features/cards/domain/scanned_card_data.dart';
import 'package:one/features/cards/services/card_parser.dart';
import 'package:one/features/cards/services/card_scanner_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ScannedCardData Tests', () {
    test('properties, equality, hashCode, toString, copyWith', () {
      const data1 = ScannedCardData(
        cardNumber: '4532 1111 2222 3333',
        expiryDate: '12/28',
        cardholderName: 'JOHN DOE',
        cardType: 'Visa',
      );

      const data2 = ScannedCardData(
        cardNumber: '4532 1111 2222 3333',
        expiryDate: '12/28',
        cardholderName: 'JOHN DOE',
        cardType: 'Visa',
      );

      const emptyData = ScannedCardData();

      expect(data1, equals(data2));
      expect(data1.hashCode, equals(data2.hashCode));
      expect(data1.isEmpty, isFalse);
      expect(data1.isNotEmpty, isTrue);
      expect(emptyData.isEmpty, isTrue);
      expect(emptyData.isNotEmpty, isFalse);
      expect(data1.toString(), contains('JOHN DOE'));

      final updated = data1.copyWith(cardholderName: 'JANE DOE');
      expect(updated.cardholderName, equals('JANE DOE'));
      expect(updated.cardNumber, equals('4532 1111 2222 3333'));
    });
  });

  group('CardParser Unit Tests', () {
    test('empty or whitespace string returns empty ScannedCardData', () {
      final res1 = CardParser.parse('');
      expect(res1.isEmpty, isTrue);

      final res2 = CardParser.parse('   \n  \n');
      expect(res2.isEmpty, isTrue);
    });

    test('parses standard Visa card with spaced digits, expiry, cardholder', () {
      const ocrText = '''
CHASE SAPPHIRE
4111 2222 3333 4444
VALID THRU 08/29
JOHNATHAN DOE
VISA PLATINUM
''';

      final res = CardParser.parse(ocrText);
      expect(res.cardNumber, equals('4111 2222 3333 4444'));
      expect(res.expiryDate, equals('08/29'));
      expect(res.cardholderName, equals('JOHNATHAN DOE'));
      expect(res.cardType, equals('Visa'));
    });

    test('parses MasterCard with 4-digit year and "EXP" label', () {
      const ocrText = '''
CITIBANK PREMIER
5412 7534 8910 1112
EXP: 11/2030
ALICE SMITH
MASTERCARD
''';

      final res = CardParser.parse(ocrText);
      expect(res.cardNumber, equals('5412 7534 8910 1112'));
      expect(res.expiryDate, equals('11/30'));
      expect(res.cardholderName, equals('ALICE SMITH'));
      expect(res.cardType, equals('MasterCard'));
    });

    test('parses 15-digit American Express card with 4-6-5 formatting', () {
      const ocrText = '''
AMERICAN EXPRESS
3782 822463 10005
GOOD THRU 05/27
ROBERT C WILLIAMS
''';

      final res = CardParser.parse(ocrText);
      expect(res.cardNumber, equals('3782 822463 10005'));
      expect(res.expiryDate, equals('05/27'));
      expect(res.cardholderName, equals('ROBERT C WILLIAMS'));
      expect(res.cardType, equals('American Express'));
    });

    test('parses RuPay card', () {
      const ocrText = '''
HDFC BANK
6071 1234 5678 9010
03/28
VIKRAM MALHOTRA
RUPAY DEBIT
''';

      final res = CardParser.parse(ocrText);
      expect(res.cardNumber, equals('6071 1234 5678 9010'));
      expect(res.expiryDate, equals('03/28'));
      expect(res.cardholderName, equals('VIKRAM MALHOTRA'));
      expect(res.cardType, equals('RuPay'));
    });

    test('parses Discover card and Diners Club card', () {
      const discoverText = '''
DISCOVER
6011 0000 0000 0000
10/31
SARAH CONNOR
''';
      final resDisc = CardParser.parse(discoverText);
      expect(resDisc.cardType, equals('Discover'));

      const dinersText = '''
3056 1234 5678 90
04/28
JAMES BOND
''';
      final resDiners = CardParser.parse(dinersText);
      expect(resDiners.cardType, equals('Diners Club'));
    });

    test('ignores noise words like BANK, VALID, THRU, DEBIT from cardholder name', () {
      const noiseText = '''
STATE BANK OF INDIA
GLOBAL DEBIT CARD
ELECTRONIC USE ONLY
VALID THRU 09/27
AUTHORIZED SIGNATURE
4532 0150 1234 5678
ANANYA SHARMA
''';

      final res = CardParser.parse(noiseText);
      expect(res.cardholderName, equals('ANANYA SHARMA'));
      expect(res.expiryDate, equals('09/27'));
      expect(res.cardNumber, equals('4532 0150 1234 5678'));
    });

    test('picks VALID THRU / VALID THRW date instead of VALID FROM date', () {
      const ocrWithBothDates = '''
SBI CARD
4532 1111 2222 3333
VALID FROM 01/22
VALID THRW 01/27
ROHIT SHARMA
''';

      final res = CardParser.parse(ocrWithBothDates);
      expect(res.cardNumber, equals('4532 1111 2222 3333'));
      // Expiry MUST be 01/27, NOT 01/22!
      expect(res.expiryDate, equals('01/27'));
      expect(res.cardholderName, equals('ROHIT SHARMA'));
    });

    test('handles side-by-side VALID FROM and VALID THRU', () {
      const ocrSideBySide = '''
HDFC BANK
5412 7534 8910 1112
VAL FROM 03/20  VAL THRU 03/25
PRIYA PATEL
''';

      final res = CardParser.parse(ocrSideBySide);
      expect(res.expiryDate, equals('03/25'));
      expect(res.cardholderName, equals('PRIYA PATEL'));
    });

    test('picks chronologically later date when dual dates have no labels', () {
      const ocrDualDatesNoLabel = '''
4111 2222 3333 4444
05/21 - 05/26
JOHN DOE
''';

      final res = CardParser.parse(ocrDualDatesNoLabel);
      expect(res.expiryDate, equals('05/26'));
    });

    test('isValidLuhn accurately verifies valid and invalid checksums', () {
      // 4111 1111 1111 1111 is standard Luhn valid test card
      expect(CardParser.isValidLuhn('4111 1111 1111 1111'), isTrue);
      // Alter last digit to invalidate checksum
      expect(CardParser.isValidLuhn('4111 1111 1111 1112'), isFalse);
      // Too short
      expect(CardParser.isValidLuhn('12345'), isFalse);
      // Too long (>19 digits)
      expect(CardParser.isValidLuhn('123456789012345678901'), isFalse);
    });
  });

  group('CardScannerService Unit Tests', () {
    test('scans image using custom OCR processor and extracts card data', () async {
      final tempDir = Directory.systemTemp.createTempSync('card_test_');
      final tempFile = File('${tempDir.path}/test_card.jpg')
        ..writeAsStringSync('fake-image-bytes');

      final service = CardScannerService(
        ocrProcessor: (path) async {
          expect(path, equals(tempFile.path));
          return '''
VISA
4111 2222 3333 4444
VALID THRU 12/28
EMMA WATSON
''';
        },
      );

      final result = await service.scanImage(
        XFile(tempFile.path),
        deleteAfterScan: true,
      );

      expect(result.cardNumber, equals('4111 2222 3333 4444'));
      expect(result.expiryDate, equals('12/28'));
      expect(result.cardholderName, equals('EMMA WATSON'));
      expect(result.cardType, equals('Visa'));

      // Verify privacy guarantee: image file was deleted
      expect(tempFile.existsSync(), isFalse);

      tempDir.deleteSync(recursive: true);
    });

    test('handles unsupported platform gracefully without throwing', () async {
      final service = CardScannerService();
      // On non-mobile/mock, scanning with deleteAfterScan false
      final tempFile = File('${Directory.systemTemp.path}/dummy.jpg')
        ..writeAsStringSync('dummy');

      final result = await service.scanImage(
        XFile(tempFile.path),
        deleteAfterScan: true,
      );

      expect(result.isEmpty, isTrue);
      expect(tempFile.existsSync(), isFalse);
    });
  });
}
