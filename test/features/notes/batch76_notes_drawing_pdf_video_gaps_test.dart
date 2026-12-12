import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/drawing_screen.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/features/notes/presentation/widgets/pdf_embed_builder.dart';
import 'package:one/features/notes/presentation/widgets/video_embed_builder.dart';

class MockNotesRepository extends Mock implements NotesRepository {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class FakeVideoPlayerPlatform extends Fake
    with MockPlatformInterfaceMixin
    implements VideoPlayerPlatform {
  final _events = StreamController<VideoEvent>.broadcast();

  @override
  Future<void> init() async {}

  @override
  Future<int?> create(DataSource dataSource) async {
    Future.microtask(() {
      _events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 5),
          size: const Size(200, 150),
        ),
      );
    });
    return 1;
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    Future.microtask(() {
      _events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 5),
          size: const Size(200, 150),
        ),
      );
    });
    return 1;
  }

  @override
  Future<void> dispose(int textureId) async {}

  @override
  Future<void> play(int textureId) async {}

  @override
  Future<void> pause(int textureId) async {}

  @override
  Future<void> setLooping(int textureId, bool looping) async {}

  @override
  Future<void> setVolume(int textureId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int textureId, double speed) async {}

  @override
  Future<void> setPreventsDisplaySleepDuringVideoPlayback(
    int textureId,
    bool preventsDisplaySleep,
  ) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox(width: 200, height: 150);

  @override
  Future<void> seekTo(int textureId, Duration position) async {}

  @override
  Future<Duration> getPosition(int textureId) async => Duration.zero;

  @override
  Stream<VideoEvent> videoEventsFor(int textureId) => _events.stream;

  @override
  Widget buildView(int textureId) => const SizedBox(width: 100, height: 100);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(File(''));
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

  group('Notes, Drawing, PDF & Video remaining gaps', () {
    late Directory tempDir;
    late MockNotesRepository mockRepo;
    late MockMediaStorageService mockMedia;
    late MockMasterPasswordService mockMaster;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('notes_gap76_');
      mockRepo = MockNotesRepository();
      mockMedia = MockMediaStorageService();
      mockMaster = MockMasterPasswordService();

      when(() => mockMaster.activeKey).thenReturn(null);
      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => []);
      when(() => mockRepo.saveNote(any())).thenAnswer((_) async {});

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => 'success',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'DrawingScreen covers null tool, slider, eraser-only save, color picker, undo cap',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        // 1) Toggle Pen off (_toolMode = null), draw, then Adjust Size (sets _toolMode = pen) & drag Slider
        await tester.pumpWidget(const MaterialApp(home: DrawingScreen()));
        await tester.pumpAndSettle();

        // Pen starts selected -> tap Pen to toggle _toolMode = null
        await tester.tap(find.byTooltip('Pen'));
        await tester.pump();
        await tester.drag(find.byType(GestureDetector).first, const Offset(30, 30));
        await tester.pump();

        // Tap Adjust Size -> _toolMode == null becomes ToolMode.pen, _showSizeSlider = true
        await tester.tap(find.byTooltip('Adjust Size'));
        await tester.pump();
        await tester.drag(find.byType(Slider), const Offset(0, -40));
        await tester.pump();

        // Open Color Picker & drag HueRingPicker
        final colorCircle = find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).shape == BoxShape.circle &&
              w.constraints?.maxWidth == 32,
        );
        await tester.tap(colorCircle);
        await tester.pumpAndSettle();
        final dialogFinder = find.byType(AlertDialog);
        await tester.drag(dialogFinder, const Offset(20, 10));
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();

        // Draw > 50 strokes to trigger _maxUndoHistory cap, then Clear Canvas
        final gestureArea = find.byType(CustomPaint).first;
        for (int i = 0; i < 55; i++) {
          await tester.drag(gestureArea, Offset(5.0 + (i % 5), 5.0));
          await tester.pump();
        }
        await tester.tap(find.byTooltip('Clear Canvas'));
        await tester.pump();

        // Draw ONLY with Eraser and Save -> minX == double.infinity pops without returning
        await tester.tap(find.byTooltip('Eraser'));
        await tester.pump();
        await tester.drag(gestureArea, const Offset(20, 20));
        await tester.pump();
        await tester.tap(find.byTooltip('Save Sketch'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'NoteEditorScreen covers empty back skip, save catch, hover & share image error, sketch cache eviction',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        // 1) Empty new note -> PopScope / Back skips saving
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
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => Navigator.push(
                      ctx,
                      MaterialPageRoute(
                        builder: (_) => const NoteEditorScreen(),
                      ),
                    ),
                    child: const Text('New Note'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('New Note'));
        await tester.pumpAndSettle();
        await tester.state<NavigatorState>(find.byType(Navigator).first).maybePop();
        await tester.pumpAndSettle();
        verifyNever(() => mockRepo.saveNote(any()));

        // 2) Note with image + 22 sketches -> test hover, share image error, sketch cache eviction, saveNote error
        final imgFile = File(p.join(tempDir.path, 'pic.png'))
          ..writeAsBytesSync(
            base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
            ),
          );
        when(() => mockMedia.resolveMediaFile(any()))
            .thenAnswer((_) async => imgFile);
        when(() => mockMedia.getDecryptedFile(any(), key: any(named: 'key')))
            .thenAnswer((_) async => imgFile);
        when(() => mockRepo.saveNote(any())).thenThrow(Exception('save err'));

        final previewB64 =
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
        final ops = <Map<String, dynamic>>[
          {
            'insert': {'image': imgFile.path},
          },
          {'insert': '\n'},
        ];
        for (int i = 0; i < 22; i++) {
          ops.add({
            'insert': {
              'sketch': jsonEncode({
                'preview': previewB64,
                'strokes': [],
                'id': i,
              }),
            },
          });
          ops.add({'insert': '\n'});
        }

        final note = NoteModel(
          id: 'n1',
          title: 'Test Note',
          content: jsonEncode(ops),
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
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => Navigator.push(
                      ctx,
                      MaterialPageRoute(
                        builder: (_) => NoteEditorScreen(note: note),
                      ),
                    ),
                    child: const Text('Open Note'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open Note'));
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        // Mouse hover enter/exit on image
        final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);
        final imgFinder = find.byType(Image).first;
        await gesture.moveTo(tester.getCenter(imgFinder));
        await tester.pumpAndSettle();
        if (find.byTooltip('Share Image').evaluate().isEmpty) {
          await tester.tap(imgFinder);
          await tester.pumpAndSettle();
        }

        // Mock Share.shareXFiles to throw and tap Share Image
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/share'),
          (call) async => throw PlatformException(code: 'ERR', message: 'fail'),
        );
        if (find.byTooltip('Share Image').evaluate().isNotEmpty) {
          await tester.tap(find.byTooltip('Share Image'));
          await tester.pumpAndSettle();
          expect(find.textContaining('Failed to share image'), findsOneWidget);
        }

        await gesture.moveTo(const Offset(1, 1));
        await tester.pumpAndSettle();

        // Trigger saveNote catch block
        await tester.state<NavigatorState>(find.byType(Navigator).first).maybePop();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'PdfEmbed & VideoPlayer didUpdateWidget + share/open success & error branches',
      (tester) async {
        final fakeVideo = FakeVideoPlayerPlatform();
        VideoPlayerPlatform.instance = fakeVideo;

        final missingPdf = File(p.join(tempDir.path, 'missing.pdf'));
        final realPdf = File(p.join(tempDir.path, 'real.pdf'))
          ..writeAsStringSync('%PDF-1.4');
        final realVid = File(p.join(tempDir.path, 'vid.mp4'))
          ..writeAsStringSync('mp4');

        when(() => mockMedia.resolveMediaFile('pdf1'))
            .thenAnswer((_) async => missingPdf);
        when(() => mockMedia.resolveMediaFile('pdf2'))
            .thenAnswer((_) async => realPdf);
        when(() => mockMedia.resolveMediaFile('vid1'))
            .thenAnswer((_) async => realVid);
        when(() => mockMedia.resolveMediaFile('vid2'))
            .thenAnswer((_) async => realVid);
        when(() => mockMedia.getDecryptedFile(any(), key: any(named: 'key')))
            .thenAnswer((inv) async => inv.positionalArguments[0] as File);

        final pdfBuilder = PdfEmbedBuilder();
        final videoBuilder = VideoEmbedBuilder();

        // Pump outer host using StatefulBuilder so didUpdateWidget triggers on pdfUrl/videoUrl change
        String pdfUrl = 'pdf1';
        String videoUrl = 'vid1';
        late StateSetter hostSetState;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              mediaStorageServiceProvider.overrideWithValue(mockMedia),
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (ctx, setState) {
                    hostSetState = setState;
                    final controller = QuillController.basic();
                    return SingleChildScrollView(
                      child: Column(
                        children: [
                          pdfBuilder.build(
                            ctx,
                            EmbedContext(
                              controller: controller,
                              node: Embed(Embeddable(pdfBuilder.key, pdfUrl)),
                              readOnly: true,
                              inline: false,
                              textStyle: const TextStyle(),
                            ),
                          ),
                          videoBuilder.build(
                            ctx,
                            EmbedContext(
                              controller: controller,
                              node: Embed(Embeddable(videoBuilder.key, videoUrl)),
                              readOnly: true,
                              inline: false,
                              textStyle: const TextStyle(),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Tap missing PDF to trigger OpenFilex ResultType != done
        if (find.byType(GestureDetector).evaluate().isNotEmpty) {
          await tester.tap(find.byType(GestureDetector).first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
        }

        // Update pdfUrl & videoUrl -> triggers didUpdateWidget in both
        hostSetState(() {
          pdfUrl = 'pdf2';
          videoUrl = 'vid2';
        });
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Share PDF & Video success (Share.shareXFiles mocked to 'success')
        final shareIcons = find.byIcon(Icons.share);
        if (shareIcons.evaluate().isNotEmpty) {
          await tester.tap(shareIcons.first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
        }
        if (shareIcons.evaluate().length > 1) {
          await tester.tap(shareIcons.last);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
        }
      },
    );
  });
}
