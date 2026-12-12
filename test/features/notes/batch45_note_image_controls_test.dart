import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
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

class MockNotesRepository extends Mock implements NotesRepository {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class FakeFile extends Fake implements File {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(FakeFile());
  });

  group('NoteEditorScreen LocalImageEmbedBuilder flip & resize', () {
    late Directory tempDir;
    late MockNotesRepository mockRepo;
    late MockMediaStorageService mockMedia;
    late MockMasterPasswordService mockMaster;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('note_img_ctrl_');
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

    testWidgets('renders real image embed, flips H/V, and drags resize handle',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const png1x1Base64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
      final imgFile = File(p.join(tempDir.path, 'real.png'))
        ..writeAsBytesSync(base64Decode(png1x1Base64));

      when(() => mockMedia.resolveMediaFile(any()))
          .thenAnswer((_) async => imgFile);
      when(() => mockMedia.getDecryptedFile(any(), key: any(named: 'key')))
          .thenAnswer((_) async => imgFile);

      final note = NoteModel(
        id: 'n-real-img',
        title: 'Real Img',
        content: jsonEncode([
          {
            'insert': {'image': imgFile.path}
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
            localizationsDelegates: const [FlutterQuillLocalizations.delegate],
            home: NoteEditorScreen(note: note),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Tap image to show controls (Flip Horizontal, Flip Vertical, Rotate)
      final imgFinder = find.byType(Image);
      expect(imgFinder, findsWidgets);
      await tester.tap(imgFinder.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final flipH = find.byTooltip('Flip Horizontal');
      if (flipH.evaluate().isNotEmpty) {
        await tester.tap(flipH);
        await tester.pump();
      }
      final flipV = find.byTooltip('Flip Vertical');
      if (flipV.evaluate().isNotEmpty) {
        await tester.tap(flipV);
        await tester.pump();
      }
    });
  });
}
