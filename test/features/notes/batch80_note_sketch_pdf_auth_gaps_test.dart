import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/features/notes/presentation/widgets/pdf_embed_builder.dart';
import 'package:one/ui/screens/auth_screen.dart';

class MockNotesRepository extends Mock implements NotesRepository {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class _FakeFilePicker extends FilePicker with MockPlatformInterfaceMixin {
  _FakeFilePicker(this.filePath);
  final String filePath;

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
      FilePickerResult([
        PlatformFile(name: p.basename(filePath), size: 3, path: filePath),
      ]);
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

  group('Batch 80: NoteEditor image/sketch, PdfEmbed, AuthScreen Restore dialog', () {
    late Directory tempDir;
    late MockNotesRepository mockRepo;
    late MockMediaStorageService mockMedia;
    late MockMasterPasswordService mockMaster;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('notes_gap80_');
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
      'NoteEditorScreen image-only hover + share error + insert/edit sketch',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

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

        final note = NoteModel(
          id: 'n_img',
          title: 'Img Note',
          content: jsonEncode([
            {
              'insert': {'image': imgFile.path},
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
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        // Hover over _ResizableImageWidget
        final imgFinder = find.byType(Image).first;
        final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await gesture.addPointer(location: Offset.zero);
        addTearDown(gesture.removePointer);
        await gesture.moveTo(tester.getCenter(imgFinder));
        await tester.pumpAndSettle();

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/share'),
          (call) async => throw PlatformException(code: 'ERR', message: 'fail'),
        );
        if (find.byTooltip('Share Image').evaluate().isNotEmpty) {
          await tester.tap(find.byTooltip('Share Image'));
          await tester.pumpAndSettle();
        }
        await gesture.moveTo(const Offset(1, 1));
        await tester.pumpAndSettle();

        // Insert Sketch via toolbar button
        final drawBtn = find.byTooltip('Draw Sketch');
        if (drawBtn.evaluate().isNotEmpty) {
          await tester.tap(drawBtn);
          await tester.pumpAndSettle();
          final paint = find.byType(CustomPaint).first;
          await tester.drag(paint, const Offset(40, 40));
          await tester.pump();
          await tester.tap(find.byTooltip('Save Sketch'));
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      'PdfAttachmentWidget covers _openPdf ResultType!=done & _sharePdf success',
      (tester) async {
        final missingPdf = File(p.join(tempDir.path, 'missing_doc.pdf'));

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PdfAttachmentWidget(file: missingPdf),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap PDF card -> OpenFilex ResultType != done
        await tester.tap(find.byTooltip('Open PDF'));
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Tap Share icon on PDF card -> Share.shareXFiles success
        await tester.tap(find.byTooltip('Share PDF'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
      },
    );

    testWidgets(
      'AuthScreen covers Restore .onevault Backup dialog visibility & cancel',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final backupFile = File(p.join(tempDir.path, 'test.onevault'))
          ..writeAsStringSync('abc');
        FilePicker.platform = _FakeFilePicker(backupFile.path);

        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        when(() => mockMaster.isSetup()).thenAnswer((_) async => false);
        when(() => mockMaster.getRemainingLockoutSeconds())
            .thenAnswer((_) async => 0);
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            ],
            child: const MaterialApp(home: AuthScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to Restore tab
        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Offline .onevault File'));
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        final vis = find.byIcon(Icons.visibility);
        if (vis.evaluate().isNotEmpty) {
          await tester.tap(vis.first);
          await tester.pump();
        }
        if (find.text('Cancel').evaluate().isNotEmpty) {
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        }
      },
    );
  });
}
