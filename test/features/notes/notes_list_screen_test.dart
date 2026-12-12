import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/notes_list_screen.dart';

class _MockNotesRepository extends Mock implements NotesRepository {}

class _MockClipboardSecurityService extends Mock
    implements ClipboardSecurityService {}

void main() {
  group('NoteModel.summary', () {
    test('extracts preview text, checklist progress, and attachments', () {
      final note = NoteModel(
        id: 'n1',
        title: 'Project Plan',
        content:
            '[{"insert":"Buy milk"},{"insert":"\\n","attributes":{"list":"checked"}},'
            '{"insert":"Send report"},{"insert":"\\n","attributes":{"list":"unchecked"}},'
            '{"insert":{"image":"/tmp/a.png"}},'
            '{"insert":{"custom":"{\\"sketch\\":\\"{\\\\\\"preview\\\\\\":\\\\\\"abc\\\\\\"}\\"}"}},'
            '{"insert":"\\n"}]',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 2),
      );

      final summary = note.summary;
      expect(summary.previewText, 'Buy milk Send report');
      expect(summary.checkedCount, 1);
      expect(summary.uncheckedCount, 1);
      expect(summary.totalChecklistItems, 2);
      expect(summary.hasChecklist, isTrue);
      expect(summary.imageCount, 1);
      expect(summary.sketchCount, 1);
      expect(summary.videoCount, 0);
      expect(summary.pdfCount, 0);
      expect(summary.hasAttachments, isTrue);
    });
  });

  group('NotesListScreen redesign', () {
    late _MockNotesRepository mockRepo;
    late _MockClipboardSecurityService mockClipboard;

    setUp(() {
      mockRepo = _MockNotesRepository();
      mockClipboard = _MockClipboardSecurityService();
      when(() => mockRepo.deleteNote(any())).thenAnswer((_) async {});
      when(
        () => mockClipboard.copySensitiveSecret(any()),
      ).thenAnswer((_) async {});
    });

    Widget buildApp() {
      return ProviderScope(
        overrides: [
          notesRepositoryProvider.overrideWithValue(mockRepo),
          clipboardSecurityServiceProvider.overrideWithValue(mockClipboard),
        ],
        child: const MaterialApp(home: NotesListScreen()),
      );
    }

    testWidgets(
      'displays preview, checklist pill, filter chips, view toggle, sort, and copy action',
      (tester) async {
        final notes = [
          NoteModel(
            id: 'n1',
            title: 'Zebra Checklist',
            content:
                '[{"insert":"Task 1"},{"insert":"\\n","attributes":{"list":"checked"}},'
                '{"insert":"Task 2"},{"insert":"\\n","attributes":{"list":"unchecked"}}]',
            createdAt: DateTime(2026, 1, 1),
            updatedAt: DateTime(2026, 1, 3),
          ),
          NoteModel(
            id: 'n2',
            title: 'Alpha Sketch',
            content:
                '[{"insert":"Architecture diagram\\n"},'
                '{"insert":{"custom":"{\\"sketch\\":\\"data\\"}"}},{"insert":"\\n"}]',
            createdAt: DateTime(2026, 1, 2),
            updatedAt: DateTime(2026, 1, 2),
          ),
        ];

        when(() => mockRepo.getAllNotes()).thenAnswer((_) async => notes);

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();

        // Preview text and checklist pill visible; no CircleAvatar
        expect(find.byType(CircleAvatar), findsNothing);
        expect(find.text('Zebra Checklist'), findsOneWidget);
        expect(find.text('Task 1 Task 2'), findsOneWidget);
        expect(find.text('1/2'), findsOneWidget);
        expect(find.text('Alpha Sketch'), findsOneWidget);
        expect(find.text('Architecture diagram'), findsOneWidget);
        expect(find.byIcon(Icons.brush_outlined), findsWidgets);

        // Filter by Sketches
        await tester.tap(find.text('Sketches'));
        await tester.pumpAndSettle();
        expect(find.text('Alpha Sketch'), findsOneWidget);
        expect(find.text('Zebra Checklist'), findsNothing);

        // Back to All
        await tester.tap(find.text('All (2)'));
        await tester.pumpAndSettle();
        expect(find.text('Zebra Checklist'), findsOneWidget);

        // Starts in Grid view, toggle to List view and back
        expect(find.byType(SliverGrid), findsOneWidget);
        await tester.tap(find.byIcon(Icons.view_agenda_outlined));
        await tester.pumpAndSettle();
        expect(find.byType(SliverGrid), findsNothing);
        await tester.tap(find.byIcon(Icons.grid_view_rounded));
        await tester.pumpAndSettle();
        expect(find.byType(SliverGrid), findsOneWidget);

        // Sort by Title (A-Z)
        await tester.tap(find.byIcon(Icons.sort_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Title (A–Z)'));
        await tester.pumpAndSettle();

        final alphaLeft = tester.getTopLeft(find.text('Alpha Sketch')).dx;
        final zebraLeft = tester.getTopLeft(find.text('Zebra Checklist')).dx;
        expect(alphaLeft, lessThan(zebraLeft));

        // Quick action menu -> Copy text on first card (Alpha Sketch)
        await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy text'));
        await tester.pumpAndSettle();
        verify(
          () => mockClipboard.copySensitiveSecret('Architecture diagram'),
        ).called(1);
      },
    );
  });
}
