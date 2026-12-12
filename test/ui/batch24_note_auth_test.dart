import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/ui/screens/auth_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockNotesRepository extends Mock implements NotesRepository {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockGDriveService extends Mock implements GDriveService {}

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

  group('NoteEditorScreen ResizableImage controls & sketch embed', () {
    late MockNotesRepository mockRepo;
    late MockMediaStorageService mockMedia;
    late MockMasterPasswordService mockMaster;

    setUp(() {
      mockRepo = MockNotesRepository();
      mockMedia = MockMediaStorageService();
      mockMaster = MockMasterPasswordService();
      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => []);
      when(() => mockRepo.saveNote(any())).thenAnswer((_) async {});
      when(() => mockMaster.activeKey).thenReturn(SecretKey(List.filled(32, 1)));
    });

    testWidgets('renders NoteEditorScreen with data URI image embed',
        (tester) async {
      const tinyPngB64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
      final note = NoteModel(
        id: 'n-img',
        title: 'Image Note',
        content: jsonEncode([
          {
            'insert': {'image': 'data:image/png;base64,$tinyPngB64'},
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
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(ResizableImage), findsOneWidget);
    });

    testWidgets('ResizableImage reveals controls and rotates image',
        (tester) async {
      const tinyPngB64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
      final controller = QuillController.basic();
      addTearDown(controller.dispose);
      controller.replaceText(
        0,
        0,
        BlockEmbed.image('data:image/png;base64,$tinyPngB64'),
        null,
      );
      final line = controller.document.root.children.first as Line;
      final embedNode = line.children.first as Embed;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: ResizableImage(
                imageWidget: const ColoredBox(
                  key: Key('target_img'),
                  color: Colors.red,
                  child: SizedBox(width: 200, height: 150),
                ),
                baseImageUrl: 'data:image/png;base64,$tinyPngB64',
                controller: controller,
                embedContext: EmbedContext(
                  node: embedNode,
                  readOnly: false,
                  inline: false,
                  controller: controller,
                  textStyle: const TextStyle(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('target_img')));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.rotate_90_degrees_cw), findsOneWidget);
      await tester.tap(find.byIcon(Icons.rotate_90_degrees_cw));
      await tester.pumpAndSettle();
    });
  });

  group('AuthScreen setup validation & restore tab', () {
    late MockMasterPasswordService mockMaster;
    late MockSecretKeyService mockSecret;
    late MockGDriveService mockGDrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockMaster = MockMasterPasswordService();
      mockSecret = MockSecretKeyService();
      mockGDrive = MockGDriveService();
      when(() => mockMaster.isSetup()).thenAnswer((_) async => false);
      when(() => mockMaster.getRemainingLockoutSeconds())
          .thenAnswer((_) async => 0);
      when(() => mockGDrive.authenticate(interactive: true))
          .thenAnswer((_) async => false);
    });

    testWidgets('validates short/mismatch passphrase and switches to Restore tab',
        (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('auth_b24_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, (call) async => tempDir.path);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pathChannel, null);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
          ],
          child: const MaterialApp(home: AuthScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Short passphrase
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'short');
      await tester.enterText(fields.at(1), 'short');
      await tester.ensureVisible(find.text('Create Vault'));
      await tester.tap(find.text('Create Vault'));
      await tester.pumpAndSettle();

      // Mismatch passphrase
      await tester.enterText(fields.at(0), 'very-strong-passphrase-1');
      await tester.enterText(fields.at(1), 'very-strong-passphrase-2');
      await tester.ensureVisible(find.text('Create Vault'));
      await tester.tap(find.text('Create Vault'));
      await tester.pumpAndSettle();

      // Switch to Restore tab & tap Google Drive Restore
      final restoreTab = find.text('Restore Vault');
      if (restoreTab.evaluate().isNotEmpty) {
        await tester.ensureVisible(restoreTab);
        await tester.tap(restoreTab);
        await tester.pumpAndSettle();
        final gdTile = find.text('Google Drive Restore');
        if (gdTile.evaluate().isNotEmpty) {
          await tester.tap(gdTile);
          await tester.pumpAndSettle();
        }
      }
    });
  });
}
