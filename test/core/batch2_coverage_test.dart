import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show Migrator;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:one/core/providers.dart';
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/data/repositories/password_repository.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:one/features/cards/domain/scanned_card_data.dart';
import 'package:one/features/cards/services/card_parser.dart';
import 'package:one/features/cards/services/card_scanner_service.dart';
import 'package:one/features/cards/services/nfc_card_reader_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';

class _MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class _MockNotesRepository extends Mock implements NotesRepository {}

class _MockCardsRepository extends Mock implements CardsRepository {}

class _MockSyncNotifier extends Mock implements SyncNotifier {}

void main() {
  setUpAll(() {
    registerFallbackValue(
      NoteModel(
        id: 'fallback',
        title: 't',
        content: '[{"insert":"hi\\n"}]',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    registerFallbackValue(
      PaymentCardModel(
        id: 'fallback',
        title: 't',
        cardholderName: 'n',
        cardNumber: '4111',
        expiryDate: '12/30',
        cvv: '123',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
  });

  group('AppDatabase migrations & clearAllData', () {
    test('upgrades from schema v1 (with vault_items) and clears all data', () async {
      final rawDb = sql.sqlite3.openInMemory();
      rawDb.execute('''
        CREATE TABLE vault_items (
          id TEXT NOT NULL PRIMARY KEY,
          type TEXT NOT NULL,
          encrypted_title TEXT NOT NULL,
          encrypted_username TEXT,
          encrypted_password TEXT,
          encrypted_url TEXT,
          encrypted_notes TEXT,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL
        );
        CREATE TABLE secure_notes (
          id TEXT NOT NULL PRIMARY KEY,
          encrypted_title TEXT NOT NULL,
          encrypted_content TEXT NOT NULL,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL
        );
        PRAGMA user_version = 1;
      ''');

      final db = AppDatabase(e: NativeDatabase.opened(rawDb));
      expect(db.schemaVersion, 5);

      await db.clearAllData();
      expect(await db.select(db.passwords).get(), isEmpty);
      expect(await db.select(db.secureNotes).get(), isEmpty);
      expect(await db.select(db.offlineFiles).get(), isEmpty);
      expect(await db.select(db.paymentCards).get(), isEmpty);
      await db.close();
    });

    test('upgrades from schema v3 (adds isDeleted to paymentCards)', () async {
      final rawDb = sql.sqlite3.openInMemory();
      rawDb.execute('''
        CREATE TABLE passwords (
          id TEXT NOT NULL PRIMARY KEY,
          type TEXT NOT NULL,
          encrypted_title TEXT NOT NULL,
          encrypted_username TEXT,
          encrypted_password TEXT,
          encrypted_url TEXT,
          encrypted_notes TEXT,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL
        );
        CREATE TABLE secure_notes (
          id TEXT NOT NULL PRIMARY KEY,
          encrypted_title TEXT NOT NULL,
          encrypted_content TEXT NOT NULL,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL
        );
        CREATE TABLE offline_files (
          id TEXT NOT NULL PRIMARY KEY,
          encrypted_name TEXT NOT NULL,
          encrypted_local_path TEXT NOT NULL,
          encrypted_remote_id TEXT,
          size INTEGER NOT NULL,
          encrypted_mime_type TEXT,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL
        );
        CREATE TABLE payment_cards (
          id TEXT NOT NULL PRIMARY KEY,
          encrypted_title TEXT NOT NULL,
          encrypted_cardholder_name TEXT NOT NULL,
          encrypted_card_number TEXT NOT NULL,
          encrypted_expiry_date TEXT NOT NULL,
          encrypted_cvv TEXT NOT NULL,
          encrypted_pin TEXT,
          encrypted_card_type TEXT,
          encrypted_notes TEXT,
          color_hex TEXT,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL
        );
        PRAGMA user_version = 3;
      ''');

      final db = AppDatabase(e: NativeDatabase.opened(rawDb));
      expect(await db.select(db.paymentCards).get(), isEmpty);
      await db.close();
    });
  });

  group('PasswordRepository & NotesRepository full branches', () {
    late AppDatabase db;
    late CryptoService crypto;
    late _MockMasterPasswordService mp;
    late SecretKey key;

    setUp(() {
      db = AppDatabase(e: NativeDatabase.memory());
      crypto = CryptoService();
      mp = _MockMasterPasswordService();
      key = SecretKey(List.generate(32, (i) => i + 1));
      when(() => mp.activeKey).thenReturn(key);
    });

    tearDown(() async {
      await db.close();
    });

    test('PasswordRepository handles null db, locked vault, url/notes, and delete', () async {
      final lockedMp = _MockMasterPasswordService();
      when(() => lockedMp.activeKey).thenReturn(null);

      final nullDbRepo = PasswordRepository(null, mp, crypto);
      expect(await nullDbRepo.getAllItems(), isEmpty);
      await expectLater(() => nullDbRepo.saveItem(PasswordModel(
        id: '',
        type: 'login',
        title: 'T',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      )), throwsException);
      await expectLater(() => nullDbRepo.deleteItem('1'), throwsException);

      final lockedRepo = PasswordRepository(db, lockedMp, crypto);
      await expectLater(() => lockedRepo.saveItem(PasswordModel(
        id: '',
        type: 'login',
        title: 'T',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      )), throwsException);

      final repo = PasswordRepository(db, mp, crypto);
      final model = PasswordModel(
        id: 'p1',
        type: 'login',
        title: 'Bank',
        username: 'user',
        password: 'pw',
        url: 'https://bank.example',
        notes: 'my notes',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final copy = model.copyWith(title: 'Bank2');
      expect(copy.title, 'Bank2');

      await repo.saveItem(copy);
      final items = await repo.getAllItems();
      expect(items.length, 1);
      expect(items.first.url, 'https://bank.example');
      expect(items.first.notes, 'my notes');

      // When locked during decrypt, getAllItems catches and skips item
      when(() => mp.activeKey).thenReturn(null);
      expect(await repo.getAllItems(), isEmpty);

      when(() => mp.activeKey).thenReturn(key);
      await repo.deleteItem('p1');
      expect(await repo.getAllItems(), isEmpty);
    });

    test('NotesRepository handles null db, locked vault, decrypt error, and delete', () async {
      final lockedMp = _MockMasterPasswordService();
      when(() => lockedMp.activeKey).thenReturn(null);

      final nullDbRepo = NotesRepository(null, mp, crypto);
      expect(await nullDbRepo.getAllNotes(), isEmpty);
      await expectLater(() => nullDbRepo.saveNote(NoteModel(
        id: '',
        title: 'N',
        content: '[]',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      )), throwsException);
      await expectLater(() => nullDbRepo.deleteNote('1'), throwsException);

      final lockedRepo = NotesRepository(db, lockedMp, crypto);
      await expectLater(() => lockedRepo.saveNote(NoteModel(
        id: '',
        title: 'N',
        content: '[]',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      )), throwsException);

      final repo = NotesRepository(db, mp, crypto);
      await repo.saveNote(NoteModel(
        id: 'n1',
        title: 'Note',
        content: '[{"insert":"hello\\n"}]',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ));
      expect((await repo.getAllNotes()).length, 1);

      when(() => mp.activeKey).thenReturn(null);
      expect(await repo.getAllNotes(), isEmpty);

      when(() => mp.activeKey).thenReturn(key);
      await repo.deleteNote('n1');
      expect(await repo.getAllNotes(), isEmpty);
    });
  });

  group('NotesNotifier & filteredNotesProvider', () {
    test('loads, filters, saves, deletes, handles errors, and clears on lock', () async {
      final mockRepo = _MockNotesRepository();
      final mockSync = _MockSyncNotifier();
      final note1 = NoteModel(
        id: '1',
        title: 'Alpha',
        content: '[{"insert":"Secret body\\n"}]',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final note2 = NoteModel(
        id: '2',
        title: 'Beta',
        content: '[{"insert":"Other text\\n"}]',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => [note1, note2]);
      when(() => mockRepo.saveNote(any())).thenAnswer((_) async {});
      when(() => mockRepo.deleteNote(any())).thenAnswer((_) async {});
      when(() => mockSync.syncNow()).thenAnswer((_) async {});

      final container = ProviderContainer(
        overrides: [
          notesRepositoryProvider.overrideWithValue(mockRepo),
          syncNotifierProvider.overrideWith((ref) => mockSync),
        ],
      );
      addTearDown(container.dispose);

      // Default provider instantiation check (un-overridden notesRepositoryProvider)
      final defaultContainer = ProviderContainer();
      expect(defaultContainer.read(notesRepositoryProvider), isA<NotesRepository>());
      defaultContainer.dispose();

      final notifier = container.read(notesProvider.notifier);
      await Future.delayed(Duration.zero);

      expect(container.read(filteredNotesProvider).value, [note1, note2]);

      notifier.setSearchQuery('alpha');
      expect(container.read(filteredNotesProvider).value, [note1]);

      notifier.setSearchQuery('other');
      expect(container.read(filteredNotesProvider).value, [note2]);

      await notifier.saveNote(note1);
      verify(() => mockRepo.saveNote(note1)).called(1);
      verify(() => mockSync.syncNow()).called(1);

      await notifier.deleteNote('1');
      verify(() => mockRepo.deleteNote('1')).called(1);

      when(() => mockRepo.getAllNotes()).thenThrow(Exception('db err'));
      await notifier.loadNotes();
      expect(container.read(notesProvider).notes, isA<AsyncError<List<NoteModel>>>());

      notifier.clearOnLock();
      expect(container.read(notesProvider).notes.value, isEmpty);
      expect(container.read(notesProvider).searchQuery, '');
    });
  });

  group('CardsNotifier & filteredCardsProvider', () {
    test('loads, filters, saves, deletes, handles errors, and clears on lock', () async {
      final mockRepo = _MockCardsRepository();
      final mockSync = _MockSyncNotifier();
      final card1 = PaymentCardModel(
        id: 'c1',
        title: 'Chase',
        cardholderName: 'Alice',
        cardNumber: '4111111111111111',
        expiryDate: '12/30',
        cvv: '123',
        notes: 'travel rewards',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final card2 = PaymentCardModel(
        id: 'c2',
        title: 'Amex',
        cardholderName: 'Bob',
        cardNumber: '378282246310005',
        expiryDate: '01/29',
        cvv: '1234',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      when(() => mockRepo.getAllCards()).thenAnswer((_) async => [card1, card2]);
      when(() => mockRepo.saveCard(any())).thenAnswer((_) async {});
      when(() => mockRepo.deleteCard(any())).thenAnswer((_) async {});
      when(() => mockSync.syncNow()).thenAnswer((_) async {});

      final container = ProviderContainer(
        overrides: [
          cardsRepositoryProvider.overrideWithValue(mockRepo),
          syncNotifierProvider.overrideWith((ref) => mockSync),
        ],
      );
      addTearDown(container.dispose);

      final defaultContainer = ProviderContainer();
      expect(defaultContainer.read(cardsRepositoryProvider), isA<CardsRepository>());
      defaultContainer.dispose();

      final notifier = container.read(cardsProvider.notifier);
      await Future.delayed(Duration.zero);

      expect(container.read(filteredCardsProvider).value, [card1, card2]);

      notifier.setSearchQuery('bob');
      expect(notifier.searchQuery, 'bob');
      expect(container.read(filteredCardsProvider).value, [card2]);

      notifier.setSearchQuery('rewards');
      expect(container.read(filteredCardsProvider).value, [card1]);

      await notifier.saveCard(card1);
      verify(() => mockRepo.saveCard(card1)).called(1);

      await notifier.deleteCard('c1');
      verify(() => mockRepo.deleteCard('c1')).called(1);

      when(() => mockRepo.getAllCards()).thenThrow(Exception('err'));
      await notifier.loadCards();
      expect(container.read(cardsProvider).cards, isA<AsyncError<List<PaymentCardModel>>>());

      notifier.clearOnLock();
      expect(container.read(cardsProvider).cards.value, isEmpty);
    });
  });

  group('ScannedCardData, CardScannerService, NfcCardReaderService, CardParser', () {
    test('ScannedCardData equality and copyWith', () {
      const a = ScannedCardData(
        cardNumber: '4111',
        expiryDate: '12/30',
        cardholderName: 'ALICE',
        cardType: 'Visa',
      );
      final b = a.copyWith(cardholderName: 'BOB');
      expect(b.cardholderName, 'BOB');
      expect(a == a.copyWith(), isTrue);
      expect(a == b, isFalse);
    });

    test('CardScannerService platform support, unsupported scan, delete error, provider', () async {
      final container = ProviderContainer();
      expect(container.read(cardScannerServiceProvider), isA<CardScannerService>());
      container.dispose();

      final service = CardScannerService();
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(service.isPlatformSupported, isTrue);

      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      expect(service.isPlatformSupported, isFalse);

      final tempDir = await Directory.systemTemp.createTemp('scanner_dir_');
      addTearDown(() => tempDir.delete(recursive: true));
      // Pass a directory path so _deleteTemporaryImage hits catch or existsSync
      final res = await service.scanImage(XFile(tempDir.path));
      expect(res.isEmpty, isTrue);
      debugDefaultTargetPlatformOverride = null;
    });

    test('NfcCardReaderService platform support, stop error, provider', () async {
      final container = ProviderContainer();
      expect(container.read(nfcCardReaderServiceProvider), isA<NfcCardReaderService>());
      container.dispose();

      final service = NfcCardReaderService(
        stopExecutor: () async => throw StateError('stop failed'),
      );
      await service.stopReading();

      final defaultService = NfcCardReaderService();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(defaultService.isPlatformSupported, isTrue);
      debugDefaultTargetPlatformOverride = null;
    });

    test('CardParser covers JCB, keywords, continuous digits, and multiple THRU dates', () {
      expect(CardParser.detectCardType('3530111333300000'), 'JCB');
      expect(CardParser.detectCardType('', 'VISA PLATINUM'), 'Visa');
      expect(CardParser.detectCardType('', 'MASTERCARD WORLD'), 'MasterCard');
      expect(CardParser.detectCardType('', 'AMEX GOLD'), 'American Express');
      expect(CardParser.detectCardType('', 'DISCOVER IT'), 'Discover');
      expect(CardParser.detectCardType('', 'RUPAY DEBIT'), 'RuPay');

      final parsed = CardParser.parse(
        '4111111111111111\nVALID THRU 01/26\nEXPIRES 12/30',
      );
      expect(parsed.cardNumber, '4111 1111 1111 1111');
      expect(parsed.expiryDate, '12/30');
    });
  });
}
