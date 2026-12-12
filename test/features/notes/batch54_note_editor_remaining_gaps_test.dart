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
    if (shouldThrow) throw Exception('picker failed');
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(FakeFile());
    registerFallbackValue(FakeNoteModel());
  });

  group('NoteEditorScreen PDF, Sketch, and Image Share gaps', () {
    late Directory tempDir;
    late MockNotesRepository mockRepo;
    late MockMediaStorageService mockMedia;
    late MockMasterPasswordService mockMaster;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('note_gaps54_');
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

    testWidgets('inserts PDF via FilePicker and handles picker exception',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final pdfFile = File(p.join(tempDir.path, 'doc.pdf'))
        ..writeAsBytesSync([0x25, 0x50, 0x44, 0x46]);

      when(
        () => mockMedia.saveMediaFile(
          any(),
          key: any(named: 'key'),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((_) async => pdfFile.path);
      when(() => mockMedia.resolveMediaFile(any()))
          .thenAnswer((_) async => pdfFile);

      FilePicker.platform = FakeFilePicker(
        result: FilePickerResult([
          PlatformFile(name: 'doc.pdf', size: 4, path: pdfFile.path),
        ]),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notesRepositoryProvider.overrideWithValue(mockRepo),
            mediaStorageServiceProvider.overrideWithValue(mockMedia),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
          ],
          child: const MaterialApp(
            localizationsDelegates:
                FlutterQuillLocalizations.localizationsDelegates,
            home: NoteEditorScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open More options -> Insert PDF
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Insert PDF'));
      for (int i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
      }
      await tester.pumpAndSettle();

      // Now trigger picker exception
      FilePicker.platform = FakeFilePicker(shouldThrow: true);
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Insert PDF'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Failed to attach PDF:'), findsOneWidget);
    });

    testWidgets('inserts Sketch via DrawingScreen and shares data-uri & missing images',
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
      final missingFile = File(p.join(tempDir.path, 'missing.png'));
      when(() => mockMedia.resolveMediaFile(any()))
          .thenAnswer((_) async => missingFile);

      final note = NoteModel(
        id: 'n-gaps54',
        title: 'Gaps Note',
        content: jsonEncode([
          {
            'insert': {
              'image':
                  'data:image/png;base64,$png1x1Base64?width=200&rotation=90&flipX=true&flipY=true',
            },
          },
          {'insert': '\n'},
          {
            'insert': {'image': 'missing.png'},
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

      // 1. Long-press data:image to share it
      await tester.longPress(find.byType(GestureDetector).first);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      // 2. Tap Sketch button -> opens DrawingScreen -> tap Save (check)
      await tester.tap(find.byTooltip('Sketch'));
      await tester.pumpAndSettle();
      expect(find.byType(DrawingScreen), findsOneWidget);
      await tester.tap(find.byIcon(Icons.check));
      await tester.pumpAndSettle();
    });
  });
}
