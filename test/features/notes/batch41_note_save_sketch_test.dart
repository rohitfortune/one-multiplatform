import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/drawing_screen.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';

class MockNotesRepository extends Mock implements NotesRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(
      NoteModel(
        id: 'fb',
        title: 'fb',
        content: '[]',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
  });

  group('NoteEditorScreen sketch tap & save new note', () {
    late MockNotesRepository mockRepo;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockRepo = MockNotesRepository();
      when(() => mockRepo.saveNote(any())).thenAnswer((_) async {});
      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => []);
    });

    testWidgets('saves new note on back navigation', (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notesRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(
            localizationsDelegates: const [FlutterQuillLocalizations.delegate],
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    Navigator.of(ctx).push(
                      MaterialPageRoute(
                        builder: (_) => const NoteEditorScreen(),
                      ),
                    );
                  },
                  child: const Text('New Note'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('New Note'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Enter note title
      final titleField = find.byType(TextField).first;
      await tester.enterText(titleField, 'My Fresh Note');
      await tester.pump();

      // Pop back -> triggers auto-save
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      verify(() => mockRepo.saveNote(any())).called(greaterThanOrEqualTo(1));
    });

    testWidgets('renders valid base64 sketch preview and opens DrawingScreen on tap',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      // 1x1 transparent PNG in base64
      const png1x1Base64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

      final sketchPayload = jsonEncode({
        'preview': 'data:image/png;base64,$png1x1Base64',
        'strokes': [
          {
            'color': 4294901760,
            'strokeWidth': 3.0,
            'points': [
              {'x': 10.0, 'y': 10.0},
              {'x': 40.0, 'y': 40.0},
            ],
          }
        ],
      });

      final note = NoteModel(
        id: 'n-sketch-valid',
        title: 'Sketch Note',
        content: jsonEncode([
          {
            'insert': {'sketch': sketchPayload}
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
          ],
          child: MaterialApp(
            localizationsDelegates: const [FlutterQuillLocalizations.delegate],
            home: NoteEditorScreen(note: note),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Tap the rendered sketch Image.memory -> opens DrawingScreen
      final memImg = find.byType(Image);
      expect(memImg, findsWidgets);
      await tester.tap(memImg.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(DrawingScreen), findsOneWidget);
    });
  });
}
