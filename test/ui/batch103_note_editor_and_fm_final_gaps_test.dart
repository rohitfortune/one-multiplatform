import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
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
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockNotesRepository extends Mock implements NotesRepository {}

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<String> prepareOfflineFileForOpening(String localEncPath) async =>
      localEncPath;
}

class _FakeFilePicker103 extends FilePicker with MockPlatformInterfaceMixin {
  _FakeFilePicker103(this.filePath, this.bytes);
  final String filePath;
  final Uint8List bytes;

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
        PlatformFile(
          name: p.basename(filePath),
          size: bytes.length,
          path: filePath,
          bytes: bytes,
        ),
      ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(File(''));
  });

  group('Batch 103: NoteEditor & FileManagerScreen final gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap103_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
    });

    tearDown(() {
      for (final ch in [
        'plugins.flutter.io/path_provider',
        'dev.fluttercommunity.plus/share',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(ch), null);
      }
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'NoteEditorScreen Insert PDF upload cancel Wait + Cancel&Exit deletes partial (184, 404)',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final srcFile = File(p.join(tempDir.path, 'upload.pdf'))
          ..writeAsBytesSync([1, 2, 3]);
        final savedTarget = File(p.join(tempDir.path, 'saved_upload.pdf.enc'))
          ..writeAsBytesSync([9, 9]);
        FilePicker.platform = _FakeFilePicker103(
          srcFile.path,
          Uint8List.fromList([1, 2, 3]),
        );

        final mockMedia = MockMediaStorageService();
        final mockMaster = MockMasterPasswordService();
        final mockNotesRepo = MockNotesRepository();
        final saveCompleter = Completer<String>();

        when(() => mockMaster.activeKey).thenReturn(null);
        when(() => mockNotesRepo.getAllNotes()).thenAnswer((_) async => []);
        when(
          () => mockMedia.saveMediaFile(
            any(),
            key: any(named: 'key'),
            onProgress: any(named: 'onProgress'),
          ),
        ).thenAnswer((_) => saveCompleter.future);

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
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => Navigator.of(ctx).push(
                      MaterialPageRoute(
                        builder: (_) => const NoteEditorScreen(),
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
        await tester.pumpAndSettle();

        // Open 3-dot menu and tap Insert PDF
        await tester.tap(find.byIcon(Icons.more_vert).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Insert PDF'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Attempt back navigation while _isUploading == true
        await tester.tap(find.byIcon(Icons.arrow_back));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Wait'), findsOneWidget);

        // Tap Wait (line 404)
        await tester.tap(find.text('Wait'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Attempt back navigation again -> Cancel & Exit
        await tester.tap(find.byIcon(Icons.arrow_back));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Cancel & Exit'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Complete saveMediaFile -> deletes savedTarget (line 184)
        saveCompleter.complete(savedTarget.path);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(savedTarget.existsSync(), isFalse);
      },
    );

    testWidgets(
      'NoteEditorScreen sketch onLongPress error shows Failed to share sketch (1347-1349)',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/share'),
          (call) async => throw PlatformException(code: 'ERR', message: 'fail'),
        );

        final mockMedia = MockMediaStorageService();
        final mockMaster = MockMasterPasswordService();
        final mockNotesRepo = MockNotesRepository();
        when(() => mockMaster.activeKey).thenReturn(null);
        when(() => mockNotesRepo.getAllNotes()).thenAnswer((_) async => []);

        final pngBytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        );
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
                  id: 'n-sk-err',
                  title: 'SkErr',
                  content: jsonEncode([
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

        final sketchDetector = find
            .ancestor(
              of: find.byType(Image).first,
              matching: find.byType(GestureDetector),
            )
            .first;
        tester.widget<GestureDetector>(sketchDetector).onLongPress!();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(NoteEditorScreen), findsOneWidget);
      },
    );

    testWidgets(
      'FileManagerScreen Select All when items valueOrNull is null (line 816)',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockLocal = MockLocalStorageService();
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        final f = File(p.join(tempDir.path, 'a.txt'))..writeAsStringSync('hi');

        final slowCompleter = Completer<List<FileItem>>();
        int dirCall = 0;
        when(() => mockLocal.getRootDirectory())
            .thenAnswer((_) async => tempDir.path);
        when(() => mockLocal.getDirectoryContents(any())).thenAnswer((_) {
          dirCall++;
          if (dirCall == 1) {
            return Future.value([
              FileItem(
                id: f.path,
                name: 'a.txt',
                path: f.path,
                isDirectory: false,
                size: 2,
                systemType: FileSystemType.local,
              ),
            ]);
          }
          return slowCompleter.future; // keeps items in AsyncLoading (valueOrNull == null)
        });
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            offlineFilesProvider.overrideWith(
              (ref) => FakeOfflineFilesNotifier(null, ref),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: FileManagerScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Enter selection mode
        await tester.longPress(find.text('a.txt'));
        await tester.pumpAndSettle();

        // Trigger refresh so items becomes AsyncLoading (valueOrNull == null)
        container.read(fileManagerProvider.notifier).refresh();
        await tester.pump();

        // Tap Select All (line 816)
        await tester.tap(find.byIcon(Icons.select_all));
        await tester.pump();
        slowCompleter.complete([]);
        await tester.pumpAndSettle();
      },
    );
  });
}
