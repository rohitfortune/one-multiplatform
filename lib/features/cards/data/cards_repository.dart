import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../../../core/security/master_password_service.dart';
import '../../../core/security/crypto_service.dart';
import '../../../data/database/database.dart';
import '../domain/card_model.dart';

class CardsRepository {
  final AppDatabase? _db;
  final MasterPasswordService _passwordService;
  final CryptoService _crypto;

  CardsRepository(this._db, this._passwordService, this._crypto);

  Future<PaymentCardModel> _decryptCard(PaymentCard card) async {
    final key = _passwordService.activeKey;
    if (key == null) throw Exception('Vault is locked');

    final title = await _crypto.decryptData(card.encryptedTitle, key);
    final cardholderName = await _crypto.decryptData(
      card.encryptedCardholderName,
      key,
    );
    final cardNumber = await _crypto.decryptData(card.encryptedCardNumber, key);
    final expiryDate = await _crypto.decryptData(card.encryptedExpiryDate, key);
    final cvv = await _crypto.decryptData(card.encryptedCvv, key);

    final pin = card.encryptedPin != null
        ? await _crypto.decryptData(card.encryptedPin!, key)
        : null;
    final notes = card.encryptedNotes != null
        ? await _crypto.decryptData(card.encryptedNotes!, key)
        : null;

    return PaymentCardModel(
      id: card.id,
      title: title,
      cardholderName: cardholderName,
      cardNumber: cardNumber,
      expiryDate: expiryDate,
      cvv: cvv,
      pin: pin,
      notes: notes,
      createdAt: card.createdAt,
      updatedAt: card.updatedAt,
    );
  }

  Future<List<PaymentCardModel>> getAllCards() async {
    final db = _db;
    if (db == null) return [];

    final cards = await (db.select(
      db.paymentCards,
    )..where((t) => t.isDeleted.equals(false))).get();
    final decryptedCards = <PaymentCardModel>[];

    for (final card in cards) {
      try {
        decryptedCards.add(await _decryptCard(card));
      } catch (e) {
        debugPrint('Failed to decrypt card ${card.id}: $e');
      }
    }

    // Sort by updated date descending (newest first)
    decryptedCards.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return decryptedCards;
  }

  Future<void> saveCard(PaymentCardModel model) async {
    final db = _db;
    if (db == null) throw Exception('Vault is locked');
    final key = _passwordService.activeKey;
    if (key == null) throw Exception('Vault is locked');

    final encryptedTitle = await _crypto.encryptData(model.title, key);
    final encryptedCardholderName = await _crypto.encryptData(
      model.cardholderName,
      key,
    );
    final encryptedCardNumber = await _crypto.encryptData(
      model.cardNumber,
      key,
    );
    final encryptedExpiryDate = await _crypto.encryptData(
      model.expiryDate,
      key,
    );
    final encryptedCvv = await _crypto.encryptData(model.cvv, key);

    final encryptedPin = model.pin != null
        ? await _crypto.encryptData(model.pin!, key)
        : null;
    final encryptedNotes = model.notes != null
        ? await _crypto.encryptData(model.notes!, key)
        : null;

    final id = model.id.isEmpty ? const Uuid().v4() : model.id;
    final now = DateTime.now();

    final companion = PaymentCardsCompanion(
      id: Value(id),
      encryptedTitle: Value(encryptedTitle),
      encryptedCardholderName: Value(encryptedCardholderName),
      encryptedCardNumber: Value(encryptedCardNumber),
      encryptedExpiryDate: Value(encryptedExpiryDate),
      encryptedCvv: Value(encryptedCvv),
      encryptedPin: Value(encryptedPin),
      encryptedNotes: Value(encryptedNotes),
      createdAt: Value(model.id.isEmpty ? now : model.createdAt),
      updatedAt: Value(model.id.isEmpty ? now : model.updatedAt),
      isDeleted: const Value(false),
    );

    await db.into(db.paymentCards).insertOnConflictUpdate(companion);
  }

  Future<void> deleteCard(String id) async {
    final db = _db;
    if (db == null) throw Exception('Vault is locked');

    final companion = PaymentCardsCompanion(
      isDeleted: const Value(true),
      updatedAt: Value(DateTime.now()),
    );
    await (db.update(
      db.paymentCards,
    )..where((t) => t.id.equals(id))).write(companion);
  }
}
