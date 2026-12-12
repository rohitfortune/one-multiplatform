import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PaymentCardModel Unit Tests', () {
    final now = DateTime.now();
    final card = PaymentCardModel(
      id: 'card-1',
      title: 'Personal Visa',
      cardholderName: 'John Doe',
      cardNumber: '4111 1111 1111 1111',
      expiryDate: '12/28',
      cvv: '123',
      pin: '1234',
      notes: 'Main bank card',
      createdAt: now,
      updatedAt: now,
    );

    test('copyWith updates individual fields correctly', () {
      final updated = card.copyWith(
        title: 'Work Visa',
        cardNumber: '4222 2222 2222 2222',
        pin: '9999',
      );
      expect(updated.title, equals('Work Visa'));
      expect(updated.cardNumber, equals('4222 2222 2222 2222'));
      expect(updated.cardholderName, equals(card.cardholderName));
      expect(updated.id, equals(card.id));
      expect(updated.pin, equals('9999'));
    });

    test('operator == and hashCode behave correctly', () {
      final cardSameId = PaymentCardModel(
        id: 'card-1',
        title: 'Different Title',
        cardholderName: 'Jane',
        cardNumber: '4000',
        expiryDate: '01/25',
        cvv: '999',
        createdAt: now,
        updatedAt: now,
      );
      final cardDiffId = card.copyWith(id: 'card-2');

      expect(card, equals(cardSameId));
      expect(card.hashCode, equals(cardSameId.hashCode));
      expect(card, isNot(equals(cardDiffId)));
      expect(card, isNot(equals('not-a-card')));
      expect(identical(card, card), isTrue);
    });

    test('getCardIconWidget identifies all supported card networks', () {
      Widget getIcon(String number) {
        return PaymentCardModel(
          id: 'test',
          title: 'T',
          cardholderName: 'N',
          cardNumber: number,
          expiryDate: '01/30',
          cvv: '000',
          createdAt: now,
          updatedAt: now,
        ).getCardIconWidget(defaultColor: Colors.grey, size: 24);
      }

      // Empty
      expect(getIcon(''), isA<Icon>());

      // Visa
      final visa = getIcon('4111 2222 3333 4444');
      expect(visa, isA<FaIcon>());
      expect((visa as FaIcon).icon?.codePoint, equals(FontAwesomeIcons.ccVisa.codePoint));

      // Mastercard (51-55 & 2221-2720)
      final mc1 = getIcon('5100 1234 5678 9012');
      expect((mc1 as FaIcon).icon?.codePoint, equals(FontAwesomeIcons.ccMastercard.codePoint));
      final mc2 = getIcon('2221 0000 0000 0000');
      expect((mc2 as FaIcon).icon?.codePoint, equals(FontAwesomeIcons.ccMastercard.codePoint));

      // Amex (34 & 37)
      final amex1 = getIcon('3400 123456 78901');
      expect((amex1 as FaIcon).icon?.codePoint, equals(FontAwesomeIcons.ccAmex.codePoint));
      final amex2 = getIcon('3700 123456 78901');
      expect((amex2 as FaIcon).icon?.codePoint, equals(FontAwesomeIcons.ccAmex.codePoint));

      // Discover (6011, 65, 644-649)
      final disc1 = getIcon('6011 0000 0000 0000');
      expect((disc1 as FaIcon).icon?.codePoint, equals(FontAwesomeIcons.ccDiscover.codePoint));
      final disc2 = getIcon('6500 0000 0000 0000');
      expect((disc2 as FaIcon).icon?.codePoint, equals(FontAwesomeIcons.ccDiscover.codePoint));
      final disc3 = getIcon('6450 0000 0000 0000');
      expect((disc3 as FaIcon).icon?.codePoint, equals(FontAwesomeIcons.ccDiscover.codePoint));

      // JCB (3528-3589)
      final jcb = getIcon('3530 0000 0000 0000');
      expect((jcb as FaIcon).icon?.codePoint, equals(FontAwesomeIcons.ccJcb.codePoint));

      // Diners Club (300-305, 36, 38)
      final diners1 = getIcon('3000 000000 0000');
      expect((diners1 as FaIcon).icon?.codePoint, equals(FontAwesomeIcons.ccDinersClub.codePoint));
      final diners2 = getIcon('3600 000000 0000');
      expect((diners2 as FaIcon).icon?.codePoint, equals(FontAwesomeIcons.ccDinersClub.codePoint));
      final diners3 = getIcon('3800 000000 0000');
      expect((diners3 as FaIcon).icon?.codePoint, equals(FontAwesomeIcons.ccDinersClub.codePoint));

      // Unknown prefix
      final unknown = getIcon('9999 0000 0000 0000');
      expect(unknown, isA<Icon>());
    });
  });

  group('CardsRepository Unit Tests', () {
    late AppDatabase db;
    late CryptoService crypto;
    late SecretKeyService secretKeyService;
    late MasterPasswordService masterPasswordService;
    late CardsRepository repository;

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      db = AppDatabase(e: NativeDatabase.memory());
      crypto = CryptoService();
      secretKeyService = SecretKeyService();
      masterPasswordService = MasterPasswordService(crypto, secretKeyService);

      await masterPasswordService.setupMasterPassword('VaultCardMaster123!');
      repository = CardsRepository(db, masterPasswordService, crypto);
    });

    tearDown(() async {
      await db.close();
    });

    test('saveCard inserts new card and getAllCards decrypts correctly', () async {
      final now = DateTime.now();
      final newCard = PaymentCardModel(
        id: '', // Empty triggers UUID generation
        title: 'Debit Card',
        cardholderName: 'Alice Smith',
        cardNumber: '4532 1111 2222 3333',
        expiryDate: '11/27',
        cvv: '789',
        pin: '4321',
        notes: 'Secret debit card',
        createdAt: now,
        updatedAt: now,
      );

      await repository.saveCard(newCard);

      final cards = await repository.getAllCards();
      expect(cards.length, equals(1));
      expect(cards.first.id.isNotEmpty, isTrue);
      expect(cards.first.title, equals('Debit Card'));
      expect(cards.first.cardholderName, equals('Alice Smith'));
      expect(cards.first.cardNumber, equals('4532 1111 2222 3333'));
      expect(cards.first.cvv, equals('789'));
      expect(cards.first.pin, equals('4321'));
      expect(cards.first.notes, equals('Secret debit card'));
    });

    test('saveCard updates existing card without changing id', () async {
      final card = PaymentCardModel(
        id: 'existing-card-1',
        title: 'Original Card',
        cardholderName: 'Bob',
        cardNumber: '5400 0000 0000 0000',
        expiryDate: '01/26',
        cvv: '111',
        createdAt: DateTime(2025, 1, 1),
        updatedAt: DateTime(2025, 1, 1),
      );

      await repository.saveCard(card);

      final updated = card.copyWith(
        title: 'Updated Card Name',
        notes: 'Added security notes',
        updatedAt: DateTime(2025, 5, 1),
      );
      await repository.saveCard(updated);

      final cards = await repository.getAllCards();
      expect(cards.length, equals(1));
      expect(cards.first.id, equals('existing-card-1'));
      expect(cards.first.title, equals('Updated Card Name'));
      expect(cards.first.notes, equals('Added security notes'));
    });

    test('deleteCard marks card as deleted and excludes from getAllCards', () async {
      final card1 = PaymentCardModel(
        id: 'card-to-delete',
        title: 'Delete Me',
        cardholderName: 'User',
        cardNumber: '4000 0000 0000 0001',
        expiryDate: '02/26',
        cvv: '123',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final card2 = PaymentCardModel(
        id: 'card-to-keep',
        title: 'Keep Me',
        cardholderName: 'User',
        cardNumber: '4000 0000 0000 0002',
        expiryDate: '03/26',
        cvv: '456',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await repository.saveCard(card1);
      await repository.saveCard(card2);

      var cards = await repository.getAllCards();
      expect(cards.length, equals(2));

      await repository.deleteCard('card-to-delete');

      cards = await repository.getAllCards();
      expect(cards.length, equals(1));
      expect(cards.first.id, equals('card-to-keep'));
    });

    test('getAllCards returns empty list if db is null', () async {
      final nullDbRepo = CardsRepository(null, masterPasswordService, crypto);
      final cards = await nullDbRepo.getAllCards();
      expect(cards, isEmpty);
    });

    test('saveCard and deleteCard throw if db is null or vault locked', () async {
      final nullDbRepo = CardsRepository(null, masterPasswordService, crypto);
      final dummyCard = PaymentCardModel(
        id: 'test',
        title: 'T',
        cardholderName: 'N',
        cardNumber: '4',
        expiryDate: 'E',
        cvv: 'C',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      expect(() => nullDbRepo.saveCard(dummyCard), throwsException);
      expect(() => nullDbRepo.deleteCard('test'), throwsException);

      masterPasswordService.lock();
      expect(() => repository.saveCard(dummyCard), throwsException);
    });

    test('getAllCards catches and logs error when vault activeKey is null', () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(() => db.close());
      final repo = CardsRepository(db, masterPasswordService, crypto);

      // Save a card while unlocked
      await repo.saveCard(
        PaymentCardModel(
          id: 'card-lock-test',
          title: 'Valid Card',
          cardholderName: 'Alice',
          cardNumber: '4111111111111111',
          expiryDate: '12/28',
          cvv: '123',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );

      // Now lock the vault by clearing active key
      masterPasswordService.lock();

      // getAllCards should catch Exception('Vault is locked') inside _decryptCard and return empty list
      final cards = await repo.getAllCards();
      expect(cards, isEmpty);
    });
  });
}
