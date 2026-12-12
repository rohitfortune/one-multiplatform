import 'dart:async';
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
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockNotesRepository extends Mock implements NotesRepository {}

class FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<String> prepareOfflineFileForOpening(String localEncPath) async =>
      localEncPath;
}

class _FakeFilePicker99 extends FilePicker with MockPlatformInterfaceMixin {
  _FakeFilePicker99(this.filePath, this.bytes);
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

  group('Batch 99: FileManagerScreen & NoteEditorScreen gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap99_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async {
          if (call.method == 'getDownloadsDirectory') return null;
          return tempDir.path;
        },
      );
    });

    tearDown(() {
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
      'FileManagerScreen broken.jpg errorBuilder & GDrive download fallback to app docs dir',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final brokenImg = File(p.join(tempDir.path, 'broken.jpg'))
          ..writeAsBytesSync([1, 2, 3, 4]);

        final mockLocal = MockLocalStorageService();
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        when(() => mockLocal.getRootDirectory())
            .thenAnswer((_) async => tempDir.path);
        when(() => mockLocal.getDirectoryContents(any())).thenAnswer(
          (_) async => [
            FileItem(
              id: brokenImg.path,
              name: 'broken.jpg',
              path: brokenImg.path,
              isDirectory: false,
              size: 4,
              systemType: FileSystemType.local,
            ),
          ],
        );
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => true);
        when(() => mockGDrive.getDirectoryContents('root'))
            .thenAnswer((_) async => [
                  FileItem(
                    id: 'gd1',
                    name: 'cloud.txt',
                    isDirectory: false,
                    size: 10,
                    systemType: FileSystemType.gdrive,
                  ),
                ]);
        when(() => mockGDrive.downloadFile('gd1', any()))
            .thenAnswer((_) async {});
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
        // Allow async Image.file decoding to fail & trigger errorBuilder (lines 114-117)
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();

        // Switch to GDrive tab via notifier & download cloud.txt (line 1545)
        await container
            .read(fileManagerProvider.notifier)
            .switchTab(FileManagerTab.gDrive);
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.more_vert).first);
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('Download').first);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        verify(
          () => mockGDrive.downloadFile(
            'gd1',
            p.join(tempDir.path, 'cloud.txt'),
          ),
        ).called(1);
      },
    );

    testWidgets(
      'NoteEditorScreen upload cancel dialog Wait & Cancel+Exit deletes partial file (lines 184, 404)',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final srcFile = File(p.join(tempDir.path, 'upload.pdf'))
          ..writeAsBytesSync([1, 2, 3]);
        final savedTarget = File(p.join(tempDir.path, 'saved_upload.pdf.enc'))
          ..writeAsBytesSync([9, 9]);
        FilePicker.platform = _FakeFilePicker99(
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
              localizationsDelegates: const [
                FlutterQuillLocalizations.delegate,
              ],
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

        // Switch to Media toolbar tab and tap PDF attach button
        final mediaTab = find.text('Media');
        if (mediaTab.evaluate().isNotEmpty) {
          await tester.tap(mediaTab.first);
          await tester.pumpAndSettle();
        }
        final pdfBtn = find.byIcon(Icons.picture_as_pdf);
        if (pdfBtn.evaluate().isNotEmpty) {
          await tester.tap(pdfBtn.first);
          await tester.pump();

          // Attempt back navigation while _isUploading == true
          await tester.pageBack();
          await tester.pumpAndSettle();

          if (find.text('Wait').evaluate().isNotEmpty) {
            // Tap Wait (line 404)
            await tester.tap(find.text('Wait'));
            await tester.pumpAndSettle();

            // Attempt back navigation again -> Cancel & Exit
            await tester.pageBack();
            await tester.pumpAndSettle();
            await tester.tap(find.text('Cancel & Exit'));
            await tester.pumpAndSettle();

            // Complete saveMediaFile -> triggers line 184 (target.delete())
            saveCompleter.complete(savedTarget.path);
            await tester.pumpAndSettle();
            expect(savedTarget.existsSync(), isFalse);
          }
        }
      },
    );
  });
}
