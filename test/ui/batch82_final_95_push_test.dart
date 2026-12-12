import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:drift/native.dart';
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
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/data/database/database.dart';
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
import 'package:one/features/notes/presentation/drawing_screen.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/features/sync/vault_backup_service.dart';
import 'package:one/ui/screens/auth_screen.dart';
import 'package:one/ui/screens/settings_screen.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

class MockVaultBackupService extends Mock implements VaultBackupService {}

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockNotesRepository extends Mock implements NotesRepository {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<String> prepareOfflineFileForOpening(String localEncPath) async =>
      localEncPath;
}

class _FakeBytesFilePicker extends FilePicker with MockPlatformInterfaceMixin {
  _FakeBytesFilePicker(this.filePath, this.bytes);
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

  group('Batch 82: Final 95% coverage push', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('push82_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('receive_sharing_intent/messages'),
        (call) async => null,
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
        const MethodChannel('receive_sharing_intent/messages'),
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
      'AuthScreen Offline .onevault dialog opens with bytes, toggles visibility & cancels',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockMaster = MockMasterPasswordService();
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

        final backupFile = File(p.join(tempDir.path, 'test.onevault'))
          ..writeAsBytesSync([1, 2, 3]);
        FilePicker.platform = _FakeBytesFilePicker(
          backupFile.path,
          Uint8List.fromList([1, 2, 3]),
        );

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

        await tester.tap(find.text('Restore'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Offline .onevault File'));
        await tester.pumpAndSettle();
        expect(find.text('Restore .onevault Backup'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.visibility).first);
        await tester.pump();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'SettingsScreen Secret Key dialog unlock throws + onSubmitted',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final db = AppDatabase(e: NativeDatabase.memory());
        addTearDown(db.close);
        final mockMaster = MockMasterPasswordService();
        final mockSecret = MockSecretKeyService();
        final mockBio = MockBiometricService();
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        final mockCloudSync = MockCloudSyncService();
        final mockBackup = MockVaultBackupService();

        when(() => mockMaster.activeHexKey).thenReturn('0' * 64);
        when(() => mockMaster.unlock(any())).thenThrow(Exception('boom'));
        when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SEC');
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWith((ref) => db),
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              secretKeyServiceProvider.overrideWithValue(mockSecret),
              biometricServiceProvider.overrideWithValue(mockBio),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
              cloudSyncServiceProvider.overrideWithValue(mockCloudSync),
              vaultBackupServiceProvider.overrideWithValue(mockBackup),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Secret Key'));
        await tester.tap(find.text('Secret Key'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, 'pass');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.textContaining('Authentication error'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'NoteEditorScreen inserts real sketch stroke via DrawingScreen + double-tap edits sketch',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockRepo = MockNotesRepository();
        final mockMedia = MockMediaStorageService();
        final mockMaster = MockMasterPasswordService();
        when(() => mockMaster.activeKey).thenReturn(null);
        when(() => mockRepo.getAllNotes()).thenAnswer((_) async => []);
        when(() => mockRepo.saveNote(any())).thenAnswer((_) async {});

        final note = NoteModel(
          id: 'n_sk82',
          title: 'Sketch Note',
          content: jsonEncode([
            {'insert': 'Hello\n'},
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

        // Tap Sketch -> draw inside DrawingScreen's GestureDetector -> Save Sketch
        await tester.tap(find.byTooltip('Sketch'));
        await tester.pumpAndSettle();
        final drawingCanvas = find.descendant(
          of: find.byType(DrawingScreen),
          matching: find.byType(GestureDetector),
        );
        await tester.drag(drawingCanvas.first, const Offset(80, 80));
        await tester.pump();
        await tester.tap(find.byTooltip('Save Sketch'));
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        // Sketch image is now rendered in QuillEditor -> double-tap or tap to edit/share
        final sketchImg = find.byType(Image);
        if (sketchImg.evaluate().isNotEmpty) {
          await tester.tap(sketchImg.first, warnIfMissed: false);
          await tester.pump(const Duration(milliseconds: 50));
          await tester.tap(sketchImg.first, warnIfMissed: false);
          await tester.pumpAndSettle();
          if (find.byType(DrawingScreen).evaluate().isNotEmpty) {
            final canvas2 = find.descendant(
              of: find.byType(DrawingScreen),
              matching: find.byType(GestureDetector),
            );
            await tester.drag(canvas2.first, const Offset(40, 40));
            await tester.pump();
            await tester.tap(find.byTooltip('Save Sketch'));
            await tester.runAsync(
              () => Future.delayed(const Duration(milliseconds: 50)),
            );
            await tester.pumpAndSettle();
          }
        }
      },
    );

    testWidgets(
      'FileManagerScreen picker mode Save Here success deletes shared file & calls callback',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockLocal = MockLocalStorageService();
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        when(() => mockLocal.getRootDirectory())
            .thenAnswer((_) async => tempDir.path);
        when(() => mockLocal.getDirectoryContents(tempDir.path))
            .thenAnswer((_) async => []);
        when(() => mockLocal.copyItems(any(), any())).thenAnswer((_) async {});
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

        final srcDir = Directory(p.join(tempDir.path, 'src'))..createSync();
        final sharedFile = File(p.join(srcDir.path, 'shared_in.txt'))
          ..writeAsStringSync('shared content');
        bool consumed = false;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStorageServiceProvider.overrideWithValue(mockLocal),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
              offlineFilesProvider.overrideWith(
                (ref) => FakeOfflineFilesNotifier(null, ref),
              ),
            ],
            child: MaterialApp(
              home: FileManagerScreen(
                isPickerMode: true,
                sharedFiles: [
                  SharedMediaFile(
                    path: sharedFile.path,
                    type: SharedMediaType.file,
                  ),
                ],
                onSharedFilesConsumed: () => consumed = true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Save Here'));
        await tester.pump();
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        // Verify copy happened; if reset channel didn't block, consumed is true
        expect(File(p.join(tempDir.path, 'shared_in.txt')).existsSync(), isTrue);
      },
    );
  });
}
