import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:one/features/cards/presentation/cards_list_screen.dart';
import 'package:one/features/cards/presentation/scanner/camera_card_scanner_sheet.dart';
import 'package:one/features/cards/services/card_scanner_service.dart';
import 'package:one/features/cards/services/nfc_card_reader_service.dart';
import 'package:one/features/notes/presentation/widgets/pdf_embed_builder.dart';

class MockCardsRepository extends Mock implements CardsRepository {}

class MockNfcCardReaderService extends Mock implements NfcCardReaderService {}

class MockCardScannerService extends Mock implements CardScannerService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PdfAttachmentWidget missing & existing file actions', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('pdf_gap59_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('shows missing PDF snackbars and opens/shares existing PDF',
        (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => null,
      );

      final missingPdf = File(p.join(tempDir.path, 'missing.pdf'));
      final realPdf = File(p.join(tempDir.path, 'real.pdf'))
        ..writeAsBytesSync([0x25, 0x50, 0x44, 0x46]);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                PdfAttachmentWidget(file: missingPdf),
                PdfAttachmentWidget(file: realPdf),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap share on missing PDF
      await tester.tap(find.byIcon(Icons.share).first);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('PDF file is not available. Please re-open the note.'),
        findsOneWidget,
      );

      // Tap real PDF to open it
      await tester.tap(find.text('real.pdf'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pumpAndSettle();
    });
  });

  group('CardsListScreen flip, delete cancel, and scanner sheets', () {
    late MockCardsRepository mockRepo;
    late MockNfcCardReaderService mockNfc;
    late MockCardScannerService mockScanner;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockRepo = MockCardsRepository();
      mockNfc = MockNfcCardReaderService();
      mockScanner = MockCardScannerService();
      when(() => mockNfc.isPlatformSupported).thenReturn(false);
      when(() => mockNfc.stopReading()).thenAnswer((_) async {});
      when(() => mockScanner.isPlatformSupported).thenReturn(false);
    });

    testWidgets('flips card back & forth, cancels delete, and opens scanners',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final card = PaymentCardModel(
        id: 'c1',
        title: 'Work Card',
        cardholderName: 'Alice',
        cardNumber: '4111111111111111',
        expiryDate: '12/30',
        cvv: '999',
        pin: '1234',
        notes: '',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      when(() => mockRepo.getAllCards()).thenAnswer((_) async => [card]);

      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const CardsListScreen(),
          ),
          GoRoute(
            path: '/card-editor',
            builder: (context, state) => const Scaffold(body: Text('Editor')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardsRepositoryProvider.overrideWithValue(mockRepo),
            nfcCardReaderServiceProvider.overrideWithValue(mockNfc),
            cardScannerServiceProvider.overrideWithValue(mockScanner),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Flip card forward and then reverse
      final cardPreview = find.byWidgetPredicate(
        (w) => w is GestureDetector && w.child is AnimatedBuilder,
      );
      await tester.tap(cardPreview.first);
      await tester.pumpAndSettle();
      await tester.tap(cardPreview.first);
      await tester.pumpAndSettle();

      // 2. Delete -> Cancel (via long press on card item)
      await tester.longPress(find.text('Work Card'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      verifyNever(() => mockRepo.deleteCard(any()));

      // 3. Open NFC scanner sheet & dismiss
      await tester.tap(find.byTooltip('Tap Card via NFC'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(CardsListScreen))).pop();
      await tester.pumpAndSettle();

      // 4. Open Camera scanner sheet & dismiss
      await tester.tap(find.byTooltip('Scan Card with Camera'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(CameraCardScannerSheet))).pop();
      await tester.pumpAndSettle();
    });
  });
}
