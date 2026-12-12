import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/drawing_screen.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';

class MockNotesRepository extends Mock implements NotesRepository {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class FakeFile extends Fake implements File {}

class FakeNoteModel extends Fake implements NoteModel {}

class FakeFilePicker extends FilePicker with MockPlatformInterfaceMixin {
  FakeFilePicker({this.result, this.shouldThrow = false});
  final FilePickerResult? result;
  final bool shouldThrow;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    if (shouldThrow) throw Exception('picker error');
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(FakeFile());
    registerFallbackValue(FakeNoteModel());
  });

  group('NoteEditorScreen video, upload cancel, and sketch interactions', () {
    late Directory tempDir;
    late MockNotesRepository mockRepo;
    late MockMediaStorageService mockMedia;
    late MockMasterPasswordService mockMaster;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('note_more61_');
      mockRepo = MockNotesRepository();
      mockMedia = MockMediaStorageService();
      mockMaster = MockMasterPasswordService();
      when(() => mockMaster.activeKey).thenReturn(null);
      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => []);
      when(() => mockRepo.saveNote(any())).thenAnswer((_) async {});
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('handles video picker exception, upload cancel PopScope, and sketch tap/longPress',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => null,
      );

      const png1x1Base64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
      final sketchPayload = jsonEncode({
        'strokes': [],
        'preview': png1x1Base64,
      });

      final note = NoteModel(
        id: 'n-sketch61',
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

      // 1. Long-press & tap sketch image
      final sketchImg = find.byType(Image);
      if (sketchImg.evaluate().isNotEmpty) {
        await tester.longPress(sketchImg.first);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        await tester.tap(sketchImg.first);
        await tester.pumpAndSettle();
        if (find.byType(DrawingScreen).evaluate().isNotEmpty) {
          await tester.tap(find.byIcon(Icons.check));
          await tester.pumpAndSettle();
        }
      }

      // 3. Video & Image picker exceptions
      FilePicker.platform = FakeFilePicker(shouldThrow: true);
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Insert Video'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed to attach video:'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(NoteEditorScreen)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Insert Image'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed to attach image:'), findsOneWidget);

      // 4. Slow upload + PopScope "Attachment in Progress" -> Cancel & Exit
      final videoFile = File(p.join(tempDir.path, 'vid.mp4'))
        ..writeAsBytesSync([1, 2, 3]);
      FilePicker.platform = FakeFilePicker(
        result: FilePickerResult([
          PlatformFile(name: 'vid.mp4', size: 3, path: videoFile.path),
        ]),
      );
      final completer = Completer<String>();
      when(
        () => mockMedia.saveMediaFile(
          any(),
          key: any(named: 'key'),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((inv) {
        final onProg =
            inv.namedArguments[#onProgress] as void Function(int, int)?;
        onProg?.call(5, 10);
        return completer.future;
      });

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Insert Video'));
      for (int i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pump();

      expect(find.text('attaching. please wait'), findsOneWidget);

      // Trigger back pop during upload
      final navigator = Navigator.of(tester.element(find.byType(NoteEditorScreen)));
      navigator.maybePop();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Attachment in Progress'), findsOneWidget);
      await tester.tap(find.text('Cancel & Exit'));
      await tester.pump(const Duration(milliseconds: 50));
      completer.complete(videoFile.path);
      await tester.pump(const Duration(milliseconds: 50));
    });
  });
}
