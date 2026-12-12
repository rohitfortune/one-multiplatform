import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/features/notes/presentation/widgets/pdf_embed_builder.dart';
import 'package:one/features/notes/presentation/widgets/video_embed_builder.dart';

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockNotesRepository extends Mock implements NotesRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VideoEmbedBuilder & PdfEmbedBuilder coverage', () {
    late Directory tempDir;
    late MockMediaStorageService mockMedia;
    late MockMasterPasswordService mockMaster;
    late MockNotesRepository mockNotesRepo;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('media_embeds_');
      mockMedia = MockMediaStorageService();
      mockMaster = MockMasterPasswordService();
      mockNotesRepo = MockNotesRepository();
      when(() => mockMaster.activeKey).thenReturn(null);
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('VideoEmbedBuilder and PdfEmbedBuilder show error when media resolution fails',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      when(() => mockMedia.resolveMediaFile(any()))
          .thenThrow(Exception('missing media'));

      final deltaJson = jsonEncode([
        {
          'insert': {'video': 'broken_vid.mp4'}
        },
        {'insert': '\n'},
        {
          'insert': {'pdf': 'broken_doc.pdf'}
        },
        {'insert': '\n'},
      ]);

      final note = NoteModel(
        id: 'n-vid-pdf-err',
        title: 'Broken Media',
        content: deltaJson,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaStorageServiceProvider.overrideWithValue(mockMedia),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            notesRepositoryProvider.overrideWithValue(mockNotesRepo),
          ],
          child: MaterialApp(
            localizationsDelegates: const [FlutterQuillLocalizations.delegate],
            home: NoteEditorScreen(note: note),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Failed to load video'), findsOneWidget);
      expect(find.text('Failed to load PDF'), findsOneWidget);
    });

    testWidgets('VideoPlayerWidget handles init error and PdfAttachmentWidget shares existing file',
        (tester) async {
      final dummyVid = File(p.join(tempDir.path, 'bad.mp4'))
        ..writeAsBytesSync([0, 1, 2, 3]);
      final dummyPdf = File(p.join(tempDir.path, 'sample.pdf'))
        ..writeAsBytesSync([37, 80, 68, 70]);

      const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
      bool sharedCalled = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(shareChannel, (call) async {
        sharedCalled = true;
        return 'dev.fluttercommunity.plus/share/unavailable';
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(shareChannel, null);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                VideoPlayerWidget(file: dummyVid),
                PdfAttachmentWidget(file: dummyPdf),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Unable to preview video'), findsOneWidget);
      expect(find.text('sample.pdf'), findsOneWidget);

      await tester.tap(find.byTooltip('Share PDF'));
      await tester.pump(const Duration(milliseconds: 200));
    });
  });
}
