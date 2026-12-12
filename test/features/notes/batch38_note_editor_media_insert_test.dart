import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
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
import 'package:one/features/notes/presentation/note_editor_screen.dart';

class MockNotesRepository extends Mock implements NotesRepository {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class FakeFilePicker extends Fake
    with MockPlatformInterfaceMixin
    implements FilePicker {
  FilePickerResult? nextResult;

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
  }) async =>
      nextResult;
}

class FakeFile extends Fake implements File {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(FakeFile());
  });

  group('NoteEditorScreen media insertion', () {
    late Directory tempDir;
    late MockNotesRepository mockRepo;
    late MockMediaStorageService mockMedia;
    late MockMasterPasswordService mockMaster;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('note_insert_');
      mockRepo = MockNotesRepository();
      mockMedia = MockMediaStorageService();
      mockMaster = MockMasterPasswordService();
      when(() => mockMaster.activeKey).thenReturn(null);
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('inserts image, video, and pdf via Media tab and handles error',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final imgFile = File(p.join(tempDir.path, 'pic.png'))
        ..writeAsBytesSync([137, 80, 78, 71]);
      final vidFile = File(p.join(tempDir.path, 'clip.mp4'))
        ..writeAsBytesSync([0, 1, 2]);
      final pdfFile = File(p.join(tempDir.path, 'doc.pdf'))
        ..writeAsBytesSync([37, 80, 68, 70]);

      final fakePicker = FakeFilePicker();
      FilePicker.platform = fakePicker;

      when(
        () => mockMedia.saveMediaFile(
          any(),
          key: any(named: 'key'),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((inv) async {
        final onProgress = inv.namedArguments[#onProgress] as void Function(int, int)?;
        onProgress?.call(5, 10);
        return (inv.positionalArguments[0] as File).path;
      });
      when(() => mockMedia.resolveMediaFile(any()))
          .thenAnswer((inv) async => File(inv.positionalArguments[0] as String));
      when(() => mockMedia.getDecryptedFile(any(), key: any(named: 'key')))
          .thenAnswer((inv) async => inv.positionalArguments[0] as File);

      final note = NoteModel(
        id: 'n-media',
        title: 'Media Insert',
        content: '[{"insert":"Hello\\n"}]',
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
            localizationsDelegates: const [FlutterQuillLocalizations.delegate],
            home: NoteEditorScreen(note: note),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // 1. Insert Image via More options menu
      fakePicker.nextResult = FilePickerResult([
        PlatformFile(name: 'pic.png', size: 4, path: imgFile.path),
      ]);
      await tester.tap(find.byTooltip('More options'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Insert Image'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // 2. Insert Video via More options menu
      fakePicker.nextResult = FilePickerResult([
        PlatformFile(name: 'clip.mp4', size: 3, path: vidFile.path),
      ]);
      await tester.tap(find.byTooltip('More options'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Insert Video'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // 3. Insert PDF via More options menu
      fakePicker.nextResult = FilePickerResult([
        PlatformFile(name: 'doc.pdf', size: 4, path: pdfFile.path),
      ]);
      await tester.tap(find.byTooltip('More options'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Insert PDF'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      verify(
        () => mockMedia.saveMediaFile(
          any(),
          key: any(named: 'key'),
          onProgress: any(named: 'onProgress'),
        ),
      ).called(3);

      // 4. Error when saveMediaFile throws
      when(
        () => mockMedia.saveMediaFile(
          any(),
          key: any(named: 'key'),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenThrow(Exception('disk full'));
      await tester.tap(find.byTooltip('More options'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Insert Image'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('Failed to attach image:'), findsOneWidget);
    });
  });
}
