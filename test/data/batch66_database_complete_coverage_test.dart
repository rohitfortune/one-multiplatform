import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one/data/database/database.dart';

void main() {
  group('database.g.dart copyWith fallback & manager annotations/refs', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(e: NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('copyWith() no-arg and copyWithCompanion(empty) on all data classes',
        () {
      final now = DateTime(2026);
      final pw = Password(
        id: 'p1',
        type: 'login',
        encryptedTitle: 't',
        encryptedUsername: 'u',
        encryptedPassword: 'p',
        encryptedUrl: 'url',
        encryptedNotes: 'n',
        createdAt: now,
        updatedAt: now,
        isDeleted: false,
      );
      expect(pw.copyWith(), pw);
      expect(pw.copyWithCompanion(const PasswordsCompanion()), pw);

      final note = SecureNote(
        id: 'n1',
        encryptedTitle: 't',
        encryptedContent: 'c',
        createdAt: now,
        updatedAt: now,
        isDeleted: false,
      );
      expect(note.copyWith(), note);
      expect(note.copyWithCompanion(const SecureNotesCompanion()), note);

      final off = OfflineFile(
        id: 'o1',
        systemType: 'gdrive',
        localPath: '/tmp/o',
        name: 'o.txt',
        createdAt: now,
      );
      expect(off.copyWith(), off);
      expect(off.copyWithCompanion(const OfflineFilesCompanion()), off);

      final card = PaymentCard(
        id: 'c1',
        encryptedTitle: 't',
        encryptedCardholderName: 'h',
        encryptedCardNumber: 'num',
        encryptedExpiryDate: '12/29',
        encryptedCvv: '123',
        encryptedPin: '1234',
        encryptedNotes: 'n',
        createdAt: now,
        updatedAt: now,
        isDeleted: false,
      );
      expect(card.copyWith(), card);
      expect(card.copyWithCompanion(const PaymentCardsCompanion()), card);
    });

    test('managers withFields computedFields and withReferences', () async {
      final now = DateTime(2026);
      await db.managers.passwords.create(
        (o) => o(
          id: 'p1',
          type: 'login',
          encryptedTitle: 't',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await db.managers.secureNotes.create(
        (o) => o(
          id: 'n1',
          encryptedTitle: 't',
          encryptedContent: 'c',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await db.managers.offlineFiles.create(
        (o) => o(
          id: 'o1',
          systemType: 'gdrive',
          localPath: '/tmp/o',
          name: 'o.txt',
          createdAt: Value(now),
        ),
      );
      await db.managers.paymentCards.create(
        (o) => o(
          id: 'c1',
          encryptedTitle: 't',
          encryptedCardholderName: 'h',
          encryptedCardNumber: 'num',
          encryptedExpiryDate: '12/29',
          encryptedCvv: '123',
          createdAt: now,
          updatedAt: now,
        ),
      );

      final pwFields = db.managers.passwords.computedField((a) => a.id);
      expect(
        await db.managers.passwords
            .withFields([
              pwFields,
              db.managers.passwords.computedField((a) => a.type),
              db.managers.passwords.computedField((a) => a.encryptedTitle),
              db.managers.passwords.computedField((a) => a.encryptedUsername),
              db.managers.passwords.computedField((a) => a.encryptedPassword),
              db.managers.passwords.computedField((a) => a.encryptedUrl),
              db.managers.passwords.computedField((a) => a.encryptedNotes),
              db.managers.passwords.computedField((a) => a.createdAt),
              db.managers.passwords.computedField((a) => a.updatedAt),
              db.managers.passwords.computedField((a) => a.isDeleted),
            ])
            .get(),
        isNotEmpty,
      );
      expect(
        await db.managers.passwords.withReferences((p) => p()).get(),
        isNotEmpty,
      );

      final nField = db.managers.secureNotes.computedField((a) => a.id);
      expect(
        await db.managers.secureNotes
            .withFields([
              nField,
              db.managers.secureNotes.computedField((a) => a.encryptedTitle),
              db.managers.secureNotes.computedField((a) => a.encryptedContent),
              db.managers.secureNotes.computedField((a) => a.createdAt),
              db.managers.secureNotes.computedField((a) => a.updatedAt),
              db.managers.secureNotes.computedField((a) => a.isDeleted),
            ])
            .get(),
        isNotEmpty,
      );
      expect(
        await db.managers.secureNotes.withReferences((p) => p()).get(),
        isNotEmpty,
      );

      final oField = db.managers.offlineFiles.computedField((a) => a.id);
      expect(
        await db.managers.offlineFiles
            .withFields([
              oField,
              db.managers.offlineFiles.computedField((a) => a.systemType),
              db.managers.offlineFiles.computedField((a) => a.localPath),
              db.managers.offlineFiles.computedField((a) => a.name),
              db.managers.offlineFiles.computedField((a) => a.createdAt),
            ])
            .get(),
        isNotEmpty,
      );
      expect(
        await db.managers.offlineFiles.withReferences((p) => p()).get(),
        isNotEmpty,
      );

      final cField = db.managers.paymentCards.computedField((a) => a.id);
      expect(
        await db.managers.paymentCards
            .withFields([
              cField,
              db.managers.paymentCards.computedField((a) => a.encryptedTitle),
              db.managers.paymentCards
                  .computedField((a) => a.encryptedCardholderName),
              db.managers.paymentCards
                  .computedField((a) => a.encryptedCardNumber),
              db.managers.paymentCards
                  .computedField((a) => a.encryptedExpiryDate),
              db.managers.paymentCards.computedField((a) => a.encryptedCvv),
              db.managers.paymentCards.computedField((a) => a.encryptedPin),
              db.managers.paymentCards.computedField((a) => a.encryptedNotes),
              db.managers.paymentCards.computedField((a) => a.createdAt),
              db.managers.paymentCards.computedField((a) => a.updatedAt),
              db.managers.paymentCards.computedField((a) => a.isDeleted),
            ])
            .get(),
        isNotEmpty,
      );
      expect(
        await db.managers.paymentCards.withReferences((p) => p()).get(),
        isNotEmpty,
      );
    });
  });
}
