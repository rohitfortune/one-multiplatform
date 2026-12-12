import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:one/features/cards/presentation/cards_list_screen.dart';

void main() {
  testWidgets('CardsListScreen displays scan card button in AppBar',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          filteredCardsProvider.overrideWith((ref) => const AsyncValue.data([])),
        ],
        child: const MaterialApp(
          home: CardsListScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Payment Cards'), findsOneWidget);
    expect(find.byTooltip('Scan Card with Camera'), findsOneWidget);
    expect(find.byIcon(Icons.document_scanner_rounded), findsOneWidget);
    expect(find.byTooltip('Tap Card via NFC'), findsOneWidget);
    expect(find.byIcon(Icons.nfc_rounded), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsOneWidget);
  });

  testWidgets('CardsListScreen displays cards list with copy action',
      (tester) async {
    final now = DateTime.now();
    final testCard = PaymentCardModel(
      id: 'test-1',
      title: 'Personal Visa',
      cardholderName: 'ALICE SMITH',
      cardNumber: '4111 2222 3333 4444',
      expiryDate: '12/28',
      cvv: '123',
      createdAt: now,
      updatedAt: now,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          filteredCardsProvider
              .overrideWith((ref) => AsyncValue.data([testCard])),
        ],
        child: const MaterialApp(
          home: CardsListScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Personal Visa'), findsOneWidget);
    expect(find.text('•••• 4444  12/28'), findsOneWidget);
    expect(find.byTooltip('Copy Card Number'), findsOneWidget);
  });
}
