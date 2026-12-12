import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/presentation/drawing_screen.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/features/notes/presentation/widgets/pdf_embed_builder.dart';
import 'package:one/features/notes/presentation/widgets/video_embed_builder.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class MockNotesRepository extends Mock implements NotesRepository {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class FakeVideoPlayerPlatform extends VideoPlayerPlatform
    with MockPlatformInterfaceMixin {
  final StreamController<VideoEvent> _events =
      StreamController<VideoEvent>.broadcast();
  bool playCalled = false;
  bool pauseCalled = false;
  int _nextId = 1;

  @override
  Future<void> init() async {}

  @override
  Future<int?> create(DataSource dataSource) async {
    final id = _nextId++;
    Future.delayed(const Duration(milliseconds: 10), () {
      if (!_events.isClosed) {
        _events.add(
          VideoEvent(
            eventType: VideoEventType.initialized,
            duration: const Duration(seconds: 10),
            size: const Size(1280, 720),
          ),
        );
      }
    });
    return id;
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = _nextId++;
    Future.delayed(const Duration(milliseconds: 10), () {
      if (!_events.isClosed) {
        _events.add(
          VideoEvent(
            eventType: VideoEventType.initialized,
            duration: const Duration(seconds: 10),
            size: const Size(1280, 720),
          ),
        );
      }
    });
    return id;
  }

  @override
  Future<void> dispose(int textureId) async {}

  @override
  Future<void> play(int textureId) async {
    playCalled = true;
  }

  @override
  Future<void> pause(int textureId) async {
    pauseCalled = true;
  }

  @override
  Future<void> setLooping(int textureId, bool looping) async {}

  @override
  Future<void> setVolume(int textureId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int textureId, double speed) async {}

  @override
  Future<void> seekTo(int textureId, Duration position) async {}

  @override
  Future<Duration> getPosition(int textureId) async => Duration.zero;

  @override
  Stream<VideoEvent> videoEventsFor(int textureId) => _events.stream;

  @override
  Widget buildView(int textureId) => const SizedBox(width: 100, height: 60);

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox(width: 100, height: 60);

  void close() => _events.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(
      NoteModel(
        id: 'fallback',
        title: 'Fallback',
        content: '[]',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
  });

  group('NoteEditorScreen deep coverage', () {
    late MockNotesRepository mockRepo;
    late MockMediaStorageService mockMedia;
    late MockMasterPasswordService mockMaster;

    setUp(() {
      mockRepo = MockNotesRepository();
      mockMedia = MockMediaStorageService();
      mockMaster = MockMasterPasswordService();
      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => []);
      when(() => mockRepo.saveNote(any())).thenAnswer((_) async {});
      when(() => mockRepo.deleteNote(any())).thenAnswer((_) async {});
      when(() => mockMaster.activeKey).thenReturn(SecretKey(List<int>.filled(32, 1)));
    });

    Widget wrapEditor(NoteModel? note) {
      return ProviderScope(
        overrides: [
          notesRepositoryProvider.overrideWithValue(mockRepo),
          mediaStorageServiceProvider.overrideWithValue(mockMedia),
          masterPasswordServiceProvider.overrideWithValue(mockMaster),
        ],
        child: MaterialApp(
          localizationsDelegates: const [
            FlutterQuillLocalizations.delegate,
          ],
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(ctx).push(
                      MaterialPageRoute(
                        builder: (_) => NoteEditorScreen(note: note),
                      ),
                    );
                  },
                  child: const Text('OpenEditor'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets(
      'tabs, menu items, sketch navigation, back auto-save, and delete note',
      (tester) async {
        // 1x1 transparent PNG base64
        const tinyPngB64 =
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
        final existingNote = NoteModel(
          id: 'note-1',
          title: 'Initial Title',
          content: jsonEncode([
            {
              'insert': {'image': 'data:image/png;base64,$tinyPngB64'},
            },
            {'insert': '\nHello world\n'},
          ]),
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );

        await tester.pumpWidget(wrapEditor(existingNote));
        await tester.tap(find.text('OpenEditor'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 50));

        // Switch toolbar tabs: Paragraph & Insert & back to Text
        await tester.tap(find.text('Paragraph'));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.text('Insert'));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.text('Text'));
        await tester.pump(const Duration(milliseconds: 50));

        // Open Sketch screen via AppBar icon, then pop back
        await tester.tap(find.byTooltip('Sketch'));
        await tester.pumpAndSettle();
        expect(find.byType(DrawingScreen), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 50));

        // Open More options menu & check items
        await tester.tap(find.byTooltip('More options'));
        await tester.pumpAndSettle();
        expect(find.text('Insert Image'), findsOneWidget);
        expect(find.text('Insert Video'), findsOneWidget);
        expect(find.text('Insert PDF'), findsOneWidget);
        expect(find.text('Delete Note'), findsOneWidget);

        // Tap Delete Note -> Cancel first, then Delete
        await tester.tap(find.text('Delete Note'));
        await tester.pumpAndSettle();
        expect(find.text('Delete Note'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Trigger PopScope autoSave by navigating back
        await tester.pageBack();
        await tester.pumpAndSettle();
        verify(() => mockRepo.saveNote(any())).called(greaterThanOrEqualTo(1));

        // Re-open and actually confirm delete
        await tester.tap(find.text('OpenEditor'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.byTooltip('More options'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete Note'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        verify(() => mockRepo.deleteNote('note-1')).called(1);
      },
    );
  });

  group('PdfAttachmentWidget interactions', () {
    const openFilexChannel = MethodChannel('open_filex');
    const sharePlusChannel = MethodChannel('dev.fluttercommunity.plus/share');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(openFilexChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(sharePlusChannel, null);
    });

    testWidgets('PdfAttachmentWidget missing file shows error SnackBar',
        (tester) async {
      final missingFile = File('/tmp/nonexistent_${DateTime.now().microsecondsSinceEpoch}.pdf');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PdfAttachmentWidget(file: missingFile)),
        ),
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Open PDF'));
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.text('PDF file is not available. Please re-open the note.'),
        findsOneWidget,
      );
    });

    testWidgets('PdfAttachmentWidget shares existing file',
        (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('pdf_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final pdfFile = File('${tempDir.path}/doc.pdf')..writeAsBytesSync([1, 2]);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(sharePlusChannel, (call) async => null);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PdfAttachmentWidget(file: pdfFile)),
        ),
      );
      await tester.pump();

      await tester.tap(find.byTooltip('Share PDF'));
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    });
  });
}
