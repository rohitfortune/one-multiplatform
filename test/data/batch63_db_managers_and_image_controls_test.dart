import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';

class MockNotesRepository extends Mock implements NotesRepository {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class FakeNoteModel extends Fake implements NoteModel {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(FakeNoteModel());
  });

  group('AppDatabase managers CRUD coverage', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase(e: NativeDatabase.memory());
    });

    tearDown(() async {
      await db.close();
    });

    test('executes create, replace, update, and delete on all 4 managers',
        () async {
      final now = DateTime(2026, 1, 1);

      await db.managers.passwords.create(
        (o) => o(
          id: 'p1',
          type: 'login',
          encryptedTitle: 't',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await db.managers.passwords
          .filter((f) => f.id.equals('p1'))
          .update((o) => o(encryptedTitle: const Value('t2')));
      await db.managers.passwords.replace(
        Password(
          id: 'p1',
          type: 'login',
          encryptedTitle: 't3',
          createdAt: now,
          updatedAt: now,
          isDeleted: false,
        ),
      );
      await db.managers.passwords.filter((f) => f.id.equals('p1')).delete();

      await db.managers.secureNotes.create(
        (o) => o(
          id: 'n1',
          encryptedTitle: 't',
          encryptedContent: 'c',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await db.managers.secureNotes
          .filter((f) => f.id.equals('n1'))
          .update((o) => o(encryptedTitle: const Value('t2')));
      await db.managers.secureNotes.replace(
        SecureNote(
          id: 'n1',
          encryptedTitle: 't3',
          encryptedContent: 'c',
          createdAt: now,
          updatedAt: now,
          isDeleted: false,
        ),
      );
      await db.managers.secureNotes.filter((f) => f.id.equals('n1')).delete();

      await db.managers.paymentCards.create(
        (o) => o(
          id: 'c1',
          encryptedTitle: 't',
          encryptedCardholderName: 'a',
          encryptedCardNumber: '4',
          encryptedExpiryDate: '12/30',
          encryptedCvv: '1',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await db.managers.paymentCards
          .filter((f) => f.id.equals('c1'))
          .update((o) => o(encryptedTitle: const Value('t2')));
      await db.managers.paymentCards.replace(
        PaymentCard(
          id: 'c1',
          encryptedTitle: 't3',
          encryptedCardholderName: 'a',
          encryptedCardNumber: '4',
          encryptedExpiryDate: '12/30',
          encryptedCvv: '1',
          createdAt: now,
          updatedAt: now,
          isDeleted: false,
        ),
      );
      await db.managers.paymentCards.filter((f) => f.id.equals('c1')).delete();

      await db.managers.offlineFiles.create(
        (o) => o(
          id: 'f1',
          systemType: 'gdrive',
          localPath: '/tmp/a',
          name: 'a.txt',
          createdAt: Value(now),
        ),
      );
      await db.managers.offlineFiles
          .filter((f) => f.id.equals('f1'))
          .update((o) => o(name: const Value('b.txt')));
      await db.managers.offlineFiles.replace(
        OfflineFile(
          id: 'f1',
          systemType: 'gdrive',
          localPath: '/tmp/a',
          name: 'c.txt',
          createdAt: now,
        ),
      );
      await db.managers.offlineFiles.filter((f) => f.id.equals('f1')).delete();
    });

    test('validateIntegrity missing fields and map with tablePrefix', () async {
      expect(
        db.passwords
            .validateIntegrity(const PasswordsCompanion(), isInserting: true)
            .dataValid,
        false,
      );
      expect(
        db.secureNotes
            .validateIntegrity(const SecureNotesCompanion(), isInserting: true)
            .dataValid,
        false,
      );
      expect(
        db.paymentCards
            .validateIntegrity(const PaymentCardsCompanion(), isInserting: true)
            .dataValid,
        false,
      );
      expect(
        db.offlineFiles
            .validateIntegrity(const OfflineFilesCompanion(), isInserting: true)
            .dataValid,
        false,
      );

      final ts = DateTime(2026).millisecondsSinceEpoch ~/ 1000;
      db.passwords.map({
        't.id': 'p1',
        't.type': 'login',
        't.encrypted_title': 'T',
        't.created_at': ts,
        't.updated_at': ts,
        't.is_deleted': 0,
      }, tablePrefix: 't');
      db.secureNotes.map({
        't.id': 'n1',
        't.encrypted_title': 'T',
        't.encrypted_content': 'C',
        't.created_at': ts,
        't.updated_at': ts,
        't.is_deleted': 0,
      }, tablePrefix: 't');
      db.paymentCards.map({
        't.id': 'c1',
        't.encrypted_title': 'T',
        't.encrypted_cardholder_name': 'H',
        't.encrypted_card_number': 'N',
        't.encrypted_expiry_date': '12/29',
        't.encrypted_cvv': '123',
        't.created_at': ts,
        't.updated_at': ts,
        't.is_deleted': 0,
      }, tablePrefix: 't');
      db.offlineFiles.map({
        't.id': 'f1',
        't.system_type': 'gdrive',
        't.local_path': '/tmp/f',
        't.name': 'f',
        't.created_at': ts,
      }, tablePrefix: 't');
    });
  });

  group('NoteEditorScreen image rotate & flip controls', () {
    testWidgets('taps image to show controls, rotates, flips H and V',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockRepo = MockNotesRepository();
      final mockMedia = MockMediaStorageService();
      final mockMaster = MockMasterPasswordService();
      when(() => mockMaster.activeKey).thenReturn(null);
      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => []);
      when(() => mockRepo.saveNote(any())).thenAnswer((_) async {});

      const png1x1Base64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

      final note = NoteModel(
        id: 'n-ctrl63',
        title: 'Img Controls',
        content: jsonEncode([
          {
            'insert': {'image': 'data:image/png;base64,$png1x1Base64'}
          },
          {'insert': '\n'},
        ]),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notesRepositoryProvider.overrideWithValue(mockRepo),
            mediaStorageServiceProvider.overrideWithValue(mockMedia),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
          ],
          child: MaterialApp(
            localizationsDelegates:
                FlutterQuillLocalizations.localizationsDelegates,
            home: NoteEditorScreen(note: note),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap image GestureDetector to show controls
      final imageDetector = find
          .ancestor(
            of: find.byType(Image).first,
            matching: find.byType(GestureDetector),
          )
          .first;
      tester.widget<GestureDetector>(imageDetector).onTap!();
      await tester.pumpAndSettle();

      for (final tip in ['Rotate', 'Flip Horizontal', 'Flip Vertical']) {
        final btn = find.ancestor(
          of: find.byTooltip(tip),
          matching: find.byType(IconButton),
        );
        expect(btn, findsOneWidget);
        tester.widget<IconButton>(btn).onPressed!();
        await tester.pumpAndSettle();
      }
    });
  });
}
