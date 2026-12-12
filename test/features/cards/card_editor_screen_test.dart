import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one/features/cards/domain/scanned_card_data.dart';
import 'package:one/features/cards/presentation/card_editor_screen.dart';

void main() {
  testWidgets('CardEditorScreen pre-fills fields when ScannedCardData is passed',
      (tester) async {
    const scanned = ScannedCardData(
      cardNumber: '4111 2222 3333 4444',
      expiryDate: '12/28',
      cardholderName: 'JOHN DOE',
      cardType: 'Visa',
    );

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: CardEditorScreen(scannedData: scanned),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Title field contains "Visa Card"
    expect(find.text('Visa Card'), findsOneWidget);
    // Verify Cardholder name field contains "JOHN DOE"
    expect(find.text('JOHN DOE'), findsOneWidget);
    // Verify Card Number field contains "4111 2222 3333 4444"
    expect(find.text('4111 2222 3333 4444'), findsOneWidget);
    // Verify Expiry field contains "12/28"
    expect(find.text('12/28'), findsOneWidget);

    // Verify scanner icon in AppBar
    expect(find.byTooltip('Scan Card with Camera'), findsOneWidget); // in AppBar
  });

  testWidgets('CardEditorScreen shows scan and NFC buttons in appbar and virtual card',
      (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: CardEditorScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Scan Card with Camera'), findsOneWidget);
    expect(find.byIcon(Icons.document_scanner_rounded), findsOneWidget);
    expect(find.byTooltip('Tap Card via NFC'), findsNWidgets(2));
    expect(find.byIcon(Icons.nfc_rounded), findsOneWidget);
  });

  testWidgets('CardEditorScreen renders cleanly without overflow on small mobile screen',
      (tester) async {
    // Set small screen size (320 x 640)
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    const scanned = ScannedCardData(
      cardNumber: '4242 4242 4242 4242',
      expiryDate: '12/28',
      cardholderName: 'JOHN DOE',
      cardType: 'Visa',
    );

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: CardEditorScreen(scannedData: scanned),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Luhn checksum text should be rendered without issue
    expect(find.text('Valid card checksum (Luhn)'), findsOneWidget);

    // Tap on the card preview to test 3D flip animation
    await tester.tap(find.byType(AspectRatio).first);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();

    // After flip, back of the card shows security text
    expect(find.text('SECURITY SIGNATURE'), findsOneWidget);

    // Tap to flip back
    await tester.tap(find.byType(AspectRatio).first);
    await tester.pumpAndSettle();

    expect(find.text('CARDHOLDER'), findsOneWidget);
  });
}
