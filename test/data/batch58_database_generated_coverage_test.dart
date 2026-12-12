import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one/data/database/database.dart';

void main() {
  group('database.g.dart generated methods coverage', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(e: NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('Password & PasswordsCompanion methods', () {
      final now = DateTime(2026, 1, 1);
      final p1 = Password(
        id: 'p1',
        type: 'login',
        encryptedTitle: 'Title',
        encryptedUsername: 'user',
        encryptedPassword: 'pw',
        encryptedUrl: 'https://example.com',
        encryptedNotes: 'note',
        createdAt: now,
        updatedAt: now,
        isDeleted: false,
      );
      final p2 = p1.copyWith(
        id: 'p1',
        encryptedTitle: 'Title2',
        encryptedUsername: const Value('u2'),
        encryptedPassword: const Value(null),
        encryptedUrl: const Value(null),
        encryptedNotes: const Value(null),
        isDeleted: true,
      );
      expect(p1 == p1, isTrue);
      expect(p1 == p2, isFalse);
      expect(p1.hashCode, isNonZero);
      expect(p1.toString(), contains('Password('));

      final pFromJson = Password.fromJson(p1.toJson());
      expect(pFromJson, equals(p1));

      final compTrue = p1.toCompanion(true);
      final compFalse = p1.toCompanion(false);
      expect(compTrue.toColumns(true).isNotEmpty, isTrue);
      expect(compFalse.toColumns(false).isNotEmpty, isTrue);
      expect(compTrue.toString(), contains('PasswordsCompanion'));

      final p3 = p1.copyWithCompanion(
        const PasswordsCompanion(encryptedTitle: Value('Title3')),
      );
      expect(p3.encryptedTitle, 'Title3');

      final compCustom = PasswordsCompanion.custom(
        id: const Constant('c1'),
        type: const Constant('login'),
        encryptedTitle: const Constant('t'),
        encryptedUsername: const Constant('u'),
        encryptedPassword: const Constant('p'),
        encryptedUrl: const Constant('url'),
        encryptedNotes: const Constant('n'),
        createdAt: Constant(now),
        updatedAt: Constant(now),
        isDeleted: const Constant(false),
      );
      expect(compCustom.toColumns(true).isNotEmpty, isTrue);

      final compInsert = PasswordsCompanion.insert(
        id: 'p_ins',
        type: 'login',
        encryptedTitle: 't',
        encryptedUsername: const Value('u'),
        encryptedPassword: const Value('p'),
        encryptedUrl: const Value('u'),
        encryptedNotes: const Value('n'),
        createdAt: now,
        updatedAt: now,
        isDeleted: const Value(false),
      ).copyWith(encryptedTitle: const Value('t2'));
      expect(compInsert.encryptedTitle.value, 't2');

      final alias = db.passwords.createAlias('pw_alias');
      expect(alias.aliasedName, 'pw_alias');
      db.passwords.validateIntegrity(compInsert);
    });

    test('SecureNote & SecureNotesCompanion methods', () {
      final now = DateTime(2026, 1, 1);
      final n1 = SecureNote(
        id: 'n1',
        encryptedTitle: 'Note',
        encryptedContent: 'body',
        createdAt: now,
        updatedAt: now,
        isDeleted: false,
      );
      final n2 = n1.copyWith(encryptedTitle: 'Note2', isDeleted: true);
      expect(n1 == n1, isTrue);
      expect(n1 == n2, isFalse);
      expect(n1.hashCode, isNonZero);
      expect(n1.toString(), contains('SecureNote('));

      final nFromJson = SecureNote.fromJson(n1.toJson());
      expect(nFromJson, equals(n1));

      final compTrue = n1.toCompanion(true);
      final compFalse = n1.toCompanion(false);
      expect(compTrue.toColumns(true).isNotEmpty, isTrue);
      expect(compFalse.toColumns(false).isNotEmpty, isTrue);
      expect(compTrue.toString(), contains('SecureNotesCompanion'));

      final n3 = n1.copyWithCompanion(
        const SecureNotesCompanion(encryptedTitle: Value('Note3')),
      );
      expect(n3.encryptedTitle, 'Note3');

      final compCustom = SecureNotesCompanion.custom(
        id: const Constant('c1'),
        encryptedTitle: const Constant('t'),
        encryptedContent: const Constant('c'),
        createdAt: Constant(now),
        updatedAt: Constant(now),
        isDeleted: const Constant(false),
      );
      expect(compCustom.toColumns(true).isNotEmpty, isTrue);

      final compInsert = SecureNotesCompanion.insert(
        id: 'n_ins',
        encryptedTitle: 't',
        encryptedContent: 'c',
        createdAt: now,
        updatedAt: now,
        isDeleted: const Value(false),
      ).copyWith(encryptedTitle: const Value('t2'));
      expect(compInsert.encryptedTitle.value, 't2');

      final alias = db.secureNotes.createAlias('sn_alias');
      expect(alias.aliasedName, 'sn_alias');
      db.secureNotes.validateIntegrity(compInsert);
    });

    test('PaymentCard & PaymentCardsCompanion methods', () {
      final now = DateTime(2026, 1, 1);
      final c1 = PaymentCard(
        id: 'c1',
        encryptedTitle: 'Visa',
        encryptedCardholderName: 'Alice',
        encryptedCardNumber: '4111',
        encryptedExpiryDate: '12/30',
        encryptedCvv: '123',
        encryptedPin: '0000',
        encryptedNotes: 'note',
        createdAt: now,
        updatedAt: now,
        isDeleted: false,
      );
      final c2 = c1.copyWith(
        encryptedTitle: 'MC',
        encryptedPin: const Value(null),
        encryptedNotes: const Value(null),
        isDeleted: true,
      );
      expect(c1 == c1, isTrue);
      expect(c1 == c2, isFalse);
      expect(c1.hashCode, isNonZero);
      expect(c1.toString(), contains('PaymentCard('));

      final cFromJson = PaymentCard.fromJson(c1.toJson());
      expect(cFromJson, equals(c1));

      final compTrue = c1.toCompanion(true);
      final compFalse = c1.toCompanion(false);
      expect(compTrue.toColumns(true).isNotEmpty, isTrue);
      expect(compFalse.toColumns(false).isNotEmpty, isTrue);
      expect(compTrue.toString(), contains('PaymentCardsCompanion'));

      final c3 = c1.copyWithCompanion(
        const PaymentCardsCompanion(encryptedTitle: Value('Amex')),
      );
      expect(c3.encryptedTitle, 'Amex');

      final compCustom = PaymentCardsCompanion.custom(
        id: const Constant('c1'),
        encryptedTitle: const Constant('t'),
        encryptedCardholderName: const Constant('a'),
        encryptedCardNumber: const Constant('4'),
        encryptedExpiryDate: const Constant('12/30'),
        encryptedCvv: const Constant('1'),
        encryptedPin: const Constant('2'),
        encryptedNotes: const Constant('n'),
        createdAt: Constant(now),
        updatedAt: Constant(now),
        isDeleted: const Constant(false),
      );
      expect(compCustom.toColumns(true).isNotEmpty, isTrue);

      final compInsert = PaymentCardsCompanion.insert(
        id: 'c_ins',
        encryptedTitle: 't',
        encryptedCardholderName: 'a',
        encryptedCardNumber: '4',
        encryptedExpiryDate: '12/30',
        encryptedCvv: '1',
        encryptedPin: const Value('2'),
        encryptedNotes: const Value('n'),
        createdAt: now,
        updatedAt: now,
        isDeleted: const Value(false),
      ).copyWith(encryptedTitle: const Value('t2'));
      expect(compInsert.encryptedTitle.value, 't2');

      final alias = db.paymentCards.createAlias('pc_alias');
      expect(alias.aliasedName, 'pc_alias');
      db.paymentCards.validateIntegrity(compInsert);
    });

    test('OfflineFile & OfflineFilesCompanion methods and AppDatabase metadata', () {
      final now = DateTime(2026, 1, 1);
      final f1 = OfflineFile(
        id: 'f1',
        systemType: 'gdrive',
        localPath: '/tmp/doc.enc',
        name: 'doc.pdf',
        createdAt: now,
      );
      final f2 = f1.copyWith(name: 'doc2.pdf');
      expect(f1 == f1, isTrue);
      expect(f1 == f2, isFalse);
      expect(f1.hashCode, isNonZero);
      expect(f1.toString(), contains('OfflineFile('));

      final fFromJson = OfflineFile.fromJson(f1.toJson());
      expect(fFromJson, equals(f1));

      final compTrue = f1.toCompanion(true);
      final compFalse = f1.toCompanion(false);
      expect(compTrue.toColumns(true).isNotEmpty, isTrue);
      expect(compFalse.toColumns(false).isNotEmpty, isTrue);
      expect(compTrue.toString(), contains('OfflineFilesCompanion'));

      final f3 = f1.copyWithCompanion(
        const OfflineFilesCompanion(name: Value('doc3.pdf')),
      );
      expect(f3.name, 'doc3.pdf');

      final compCustom = OfflineFilesCompanion.custom(
        id: const Constant('f1'),
        systemType: const Constant('gdrive'),
        localPath: const Constant('/tmp/a'),
        name: const Constant('n'),
        createdAt: Constant(now),
      );
      expect(compCustom.toColumns(true).isNotEmpty, isTrue);

      final compInsert = OfflineFilesCompanion.insert(
        id: 'f_ins',
        systemType: 'gdrive',
        localPath: '/tmp/a',
        name: 'n',
        createdAt: Value(now),
      ).copyWith(name: const Value('n2'));
      expect(compInsert.name.value, 'n2');

      final alias = db.offlineFiles.createAlias('of_alias');
      expect(alias.aliasedName, 'of_alias');
      db.offlineFiles.validateIntegrity(compInsert);

      expect(db.allTables.length, 4);
      expect(db.allSchemaEntities.length, 4);
      expect(db.schemaVersion, 5);
    });

    test('AppDatabase managers filters, orderings, and rowid companions', () async {
      final now = DateTime(2026, 1, 1);

      expect(const PasswordsCompanion(rowid: Value(1)).toColumns(true)['rowid'], isNotNull);
      expect(const SecureNotesCompanion(rowid: Value(1)).toColumns(true)['rowid'], isNotNull);
      expect(const PaymentCardsCompanion(rowid: Value(1)).toColumns(true)['rowid'], isNotNull);
      expect(const OfflineFilesCompanion(rowid: Value(1)).toColumns(true)['rowid'], isNotNull);

      final pwList = await db.managers.passwords
          .filter(
            (f) =>
                f.id.equals('1') &
                f.type.equals('login') &
                f.encryptedTitle.equals('t') &
                f.encryptedUsername.equals('u') &
                f.encryptedPassword.equals('p') &
                f.encryptedUrl.equals('url') &
                f.encryptedNotes.equals('n') &
                f.createdAt.equals(now) &
                f.updatedAt.equals(now) &
                f.isDeleted.equals(false),
          )
          .orderBy(
            (o) =>
                o.id.asc() &
                o.type.asc() &
                o.encryptedTitle.asc() &
                o.encryptedUsername.asc() &
                o.encryptedPassword.asc() &
                o.encryptedUrl.asc() &
                o.encryptedNotes.asc() &
                o.createdAt.asc() &
                o.updatedAt.asc() &
                o.isDeleted.asc(),
          )
          .get();
      expect(pwList, isEmpty);

      final snList = await db.managers.secureNotes
          .filter(
            (f) =>
                f.id.equals('1') &
                f.encryptedTitle.equals('t') &
                f.encryptedContent.equals('c') &
                f.createdAt.equals(now) &
                f.updatedAt.equals(now) &
                f.isDeleted.equals(false),
          )
          .orderBy(
            (o) =>
                o.id.asc() &
                o.encryptedTitle.asc() &
                o.encryptedContent.asc() &
                o.createdAt.asc() &
                o.updatedAt.asc() &
                o.isDeleted.asc(),
          )
          .get();
      expect(snList, isEmpty);

      final pcList = await db.managers.paymentCards
          .filter(
            (f) =>
                f.id.equals('1') &
                f.encryptedTitle.equals('t') &
                f.encryptedCardholderName.equals('a') &
                f.encryptedCardNumber.equals('4') &
                f.encryptedExpiryDate.equals('12/30') &
                f.encryptedCvv.equals('1') &
                f.encryptedPin.equals('2') &
                f.encryptedNotes.equals('n') &
                f.createdAt.equals(now) &
                f.updatedAt.equals(now) &
                f.isDeleted.equals(false),
          )
          .orderBy(
            (o) =>
                o.id.asc() &
                o.encryptedTitle.asc() &
                o.encryptedCardholderName.asc() &
                o.encryptedCardNumber.asc() &
                o.encryptedExpiryDate.asc() &
                o.encryptedCvv.asc() &
                o.encryptedPin.asc() &
                o.encryptedNotes.asc() &
                o.createdAt.asc() &
                o.updatedAt.asc() &
                o.isDeleted.asc(),
          )
          .get();
      expect(pcList, isEmpty);

      final ofList = await db.managers.offlineFiles
          .filter(
            (f) =>
                f.id.equals('1') &
                f.systemType.equals('gdrive') &
                f.localPath.equals('/tmp') &
                f.name.equals('n') &
                f.createdAt.equals(now),
          )
          .orderBy(
            (o) =>
                o.id.asc() &
                o.systemType.asc() &
                o.localPath.asc() &
                o.name.asc() &
                o.createdAt.asc(),
          )
          .get();
      expect(ofList, isEmpty);
    });
  });
}
