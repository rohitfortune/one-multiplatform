import 'dart:async';
import 'dart:convert';
import 'dart:io';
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
import 'package:one/features/notes/presentation/note_editor_screen.dart';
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
  Future<int?> create(DataSource dataSource) async => 1;

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => 1;

  @override
  Future<void> dispose(int textureId) async {}

  @override
  Future<void> setLooping(int textureId, bool looping) async {}

  @override
  Future<void> setVolume(int textureId, double volume) async {}

  @override
  Future<void> play(int textureId) async {}

  @override
  Future<void> pause(int textureId) async {}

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
  Stream<VideoEvent> videoEventsFor(int textureId) => _events.stream;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(File(''));
    registerFallbackValue(
      NoteModel(
        id: 'fb',
        title: '',
        content: '[]',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
  });

  group('NoteEditorScreen resize handle, share error, and sketch update', () {
    testWidgets(
        'resizes image, handles missing decrypted share & share error, and updates sketch',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({});
      final tempDir = Directory.systemTemp.createTempSync('note_gaps74_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => throw PlatformException(code: 'share_err'),
      );

      final mockRepo = MockNotesRepository();
      final mockMedia = MockMediaStorageService();
      final mockMaster = MockMasterPasswordService();
      when(() => mockMaster.activeKey).thenReturn(null);
      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => []);
      when(() => mockRepo.saveNote(any())).thenAnswer((_) async {});

      final existingEnc = File(p.join(tempDir.path, 'enc.png'))
        ..writeAsBytesSync([1, 2, 3]);
      final missingDec = File(p.join(tempDir.path, 'missing_dec.png'));
      when(() => mockMedia.resolveMediaFile('dec_missing_ref'))
          .thenAnswer((_) async => existingEnc);
      when(
        () => mockMedia.getDecryptedFile(existingEnc, key: any(named: 'key')),
      ).thenAnswer((_) async => missingDec);

      const png1x1Base64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
      final sketchPayload = jsonEncode({
        'strokes': [
          {
            'points': [
              {'x': 10.0, 'y': 10.0},
              {'x': 20.0, 'y': 20.0},
            ],
            'color': 0xFF000000,
            'strokeWidth': 3.0,
          }
        ],
        'preview': png1x1Base64,
      });

      final note = NoteModel(
        id: 'n-gaps74',
        title: 'Gaps 74',
        content: jsonEncode([
          {
            'insert': {'image': 'data:image/png;base64,$png1x1Base64'}
          },
          {
            'insert': {'image': 'dec_missing_ref'}
          },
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
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 1. Tap first image GestureDetector -> show controls -> pan resize handle
      final imgDetector = find
          .ancestor(
            of: find.byType(Image).first,
            matching: find.byType(GestureDetector),
          )
          .first;
      tester.widget<GestureDetector>(imgDetector).onTap!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final panDetectors = find
          .byWidgetPredicate((w) => w is GestureDetector && w.onPanUpdate != null)
          .evaluate()
          .toList();
      expect(panDetectors, isNotEmpty);
      final resizeGd = panDetectors.first.widget as GestureDetector;
      resizeGd.onPanUpdate!(
        DragUpdateDetails(
          globalPosition: Offset.zero,
          delta: const Offset(20, 0),
        ),
      );
      resizeGd.onPanEnd!(DragEndDetails());
      await tester.pump();

      // 2. Long-press all images (data-uri throws share, dec_missing_ref hits missing dec)
      final longPressDetectors = find
          .ancestor(
            of: find.byType(Image),
            matching: find.byType(GestureDetector),
          )
          .evaluate()
          .toList();
      for (final el in longPressDetectors) {
        final gd = el.widget as GestureDetector;
        if (gd.onLongPress != null) {
          gd.onLongPress!();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      // 3. Tap sketch -> draw new stroke -> save (updates existing sketch node)
      final sketchDetector = longPressDetectors.last.widget as GestureDetector;
      sketchDetector.onTap!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final canvas = find.byType(GestureDetector).last;
      await tester.dragFrom(tester.getCenter(canvas), const Offset(30, 30));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.check));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    });
  });

  group('VideoPlayerWidget share error', () {
    testWidgets('shows snackbar when Share throws', (tester) async {
      final origPlatform = VideoPlayerPlatform.instance;
      final fakePlatform = FakeVideoPlayerPlatform();
      VideoPlayerPlatform.instance = fakePlatform;
      addTearDown(() => VideoPlayerPlatform.instance = origPlatform);

      final tempDir = Directory.systemTemp.createTempSync('vid74_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final vidFile = File(p.join(tempDir.path, 'clip.mp4'))
        ..writeAsBytesSync([0, 1, 2]);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => throw PlatformException(code: 'share_err'),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoPlayerWidget(file: vidFile),
          ),
        ),
      );
      await tester.pump();
      fakePlatform._events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 5),
          size: Size.zero,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.share));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to share video:'), findsOneWidget);
    });
  });
}
