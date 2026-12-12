import 'dart:convert';
import 'dart:io';
import 'package:flutter/gestures.dart';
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

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockNotesRepository extends Mock implements NotesRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 102: NoteEditorScreen image & sketch direct callbacks', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap102_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => 'success',
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        null,
      );
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'Image MouseRegion onEnter/onExit, Share Image branches, and Sketch onLongPress',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final pngBytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
        );
        final imgFile = File(p.join(tempDir.path, 'img.png'))
          ..writeAsBytesSync(pngBytes);
        final missingFile = File(p.join(tempDir.path, 'missing.png'));

        final mockMedia = MockMediaStorageService();
        final mockMaster = MockMasterPasswordService();
        final mockNotesRepo = MockNotesRepository();
        when(() => mockMaster.activeKey).thenReturn(null);
        when(() => mockNotesRepo.getAllNotes()).thenAnswer((_) async => []);

        bool returnMissingRaw = false;
        when(() => mockMedia.resolveMediaFile('img.png'))
            .thenAnswer((_) async => returnMissingRaw ? missingFile : imgFile);

        int decryptMode = 0; // 0=ok, 1=missing, 2=throw
        when(() => mockMedia.getDecryptedFile(imgFile, key: null))
            .thenAnswer((_) async {
          if (decryptMode == 1) return missingFile;
          if (decryptMode == 2) throw Exception('decrypt boom');
          return imgFile;
        });

        final sketchData = jsonEncode({
          'preview': 'data:image/png;base64,${base64Encode(pngBytes)}',
          'width': 100.0,
          'height': 100.0,
          'strokes': [],
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              mediaStorageServiceProvider.overrideWithValue(mockMedia),
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              notesRepositoryProvider.overrideWithValue(mockNotesRepo),
            ],
            child: MaterialApp(
              localizationsDelegates:
                  FlutterQuillLocalizations.localizationsDelegates,
              home: NoteEditorScreen(
                note: NoteModel(
                  id: 'n-102',
                  title: 'Callbacks',
                  content: jsonEncode([
                    {'insert': {'image': 'img.png'}},
                    {'insert': '\n'},
                    {'insert': {'sketch': sketchData}},
                    {'insert': '\n'},
                  ]),
                  createdAt: DateTime(2025),
                  updatedAt: DateTime(2025),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Trigger MouseRegion onEnter & onExit on image (lines 1104-1105)
        final mouseRegion = find
            .ancestor(
              of: find.byType(Image).first,
              matching: find.byType(MouseRegion),
            )
            .first;
        tester.widget<MouseRegion>(mouseRegion).onEnter!(
          const PointerEnterEvent(),
        );
        await tester.pumpAndSettle();
        tester.widget<MouseRegion>(mouseRegion).onExit!(
          const PointerExitEvent(),
        );
        await tester.pumpAndSettle();

        // 2. Tap image GestureDetector to show Share Image button
        final imageDetector = find
            .ancestor(
              of: find.byType(Image).first,
              matching: find.byType(GestureDetector),
            )
            .first;
        tester.widget<GestureDetector>(imageDetector).onTap!();
        await tester.pumpAndSettle();

        final shareBtn = find.ancestor(
          of: find.byTooltip('Share Image'),
          matching: find.byType(IconButton),
        );
        expect(shareBtn, findsOneWidget);

        // Call 1: rawFile missing (lines 1028-1029)
        returnMissingRaw = true;
        tester.widget<IconButton>(shareBtn).onPressed!();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.text('Image file is not available. Please re-open the note.'),
          findsOneWidget,
        );
        returnMissingRaw = false;

        // Call 2: decrypted file missing (lines 1043-1044)
        decryptMode = 1;
        tester.widget<IconButton>(shareBtn).onPressed!();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Call 3: valid file with box origin (line 1059)
        decryptMode = 0;
        tester.widget<IconButton>(shareBtn).onPressed!();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Call 4: getDecryptedFile throws (lines 1074-1075, 1077)
        ScaffoldMessenger.of(tester.element(shareBtn)).clearSnackBars();
        await tester.pump(const Duration(seconds: 5));
        decryptMode = 2;
        tester.widget<IconButton>(shareBtn).onPressed!();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // 3. Sketch onLongPress (lines 1333-1349)
        final sketchDetector = find
            .ancestor(
              of: find.byType(Image).last,
              matching: find.byType(GestureDetector),
            )
            .first;
        tester.widget<GestureDetector>(sketchDetector).onLongPress!();
        await tester.pumpAndSettle();
      },
    );
  });
}
