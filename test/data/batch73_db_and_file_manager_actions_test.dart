import 'dart:io';
import 'package:drift/drift.dart';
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
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/drawing_screen.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockNotesRepository extends Mock implements NotesRepository {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class FakeUploadPicker extends FilePicker with MockPlatformInterfaceMixin {
  FakeUploadPicker(this.filePath);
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
  }) async {
    return FilePickerResult([
      PlatformFile(name: p.basename(filePath), size: 1, path: filePath),
    ]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(
      NoteModel(
        id: 'fb',
        title: '',
        content: '[]',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
  });

  group('database.g.dart remaining 20 lines', () {
    test('copyWithCompanion with Values, custom rowid toColumns, and Companion.copyWith()',
        () {
      final now = DateTime(2026);
      final pw = Password(
        id: 'p1',
        type: 'login',
        encryptedTitle: 't',
        createdAt: now,
        updatedAt: now,
        isDeleted: false,
      ).copyWithCompanion(
        PasswordsCompanion(
          encryptedUsername: const Value('u'),
          encryptedPassword: const Value('p'),
          encryptedUrl: const Value('url'),
          encryptedNotes: const Value('n'),
        ),
      );
      expect(pw.encryptedUsername, 'u');

      final card = PaymentCard(
        id: 'c1',
        encryptedTitle: 't',
        encryptedCardholderName: 'h',
        encryptedCardNumber: 'n',
        encryptedExpiryDate: '12/29',
        encryptedCvv: '123',
        createdAt: now,
        updatedAt: now,
        isDeleted: false,
      ).copyWithCompanion(
        const PaymentCardsCompanion(
          encryptedCardholderName: Value('h2'),
          encryptedCardNumber: Value('n2'),
          encryptedExpiryDate: Value('01/30'),
          encryptedCvv: Value('456'),
          encryptedPin: Value('1234'),
          encryptedNotes: Value('notes'),
        ),
      );
      expect(card.encryptedPin, '1234');

      expect(
        PasswordsCompanion.custom(rowid: const Constant(1)).toColumns(true),
        contains('rowid'),
      );
      expect(
        SecureNotesCompanion.custom(rowid: const Constant(1)).toColumns(true),
        contains('rowid'),
      );
      expect(
        OfflineFilesCompanion.custom(rowid: const Constant(1)).toColumns(true),
        contains('rowid'),
      );
      expect(
        PaymentCardsCompanion.custom(rowid: const Constant(1)).toColumns(true),
        contains('rowid'),
      );

      expect(const PasswordsCompanion().copyWith().type.present, false);
      expect(
        const SecureNotesCompanion().copyWith().encryptedTitle.present,
        false,
      );
      expect(
        const OfflineFilesCompanion().copyWith().systemType.present,
        false,
      );
      expect(
        const PaymentCardsCompanion().copyWith().encryptedTitle.present,
        false,
      );
    });
  });

  group('FileManagerScreen single compress, share, upload errors & multi delete',
      () {
    testWidgets(
        'covers single compress error, share error, upload error, and multi delete',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({});
      final tempDir = Directory.systemTemp.createTempSync('fm_act73_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => throw PlatformException(code: 'share_err'),
      );

      final mockLocal = MockLocalStorageService();
      final mockGDrive = MockGDriveService();
      final mockOneDrive = MockOneDriveService();

      final f1 = FileItem(
        id: '1',
        name: 'a.txt',
        path: p.join(tempDir.path, 'a.txt'),
        isDirectory: false,
        size: 10,
        modifiedAt: DateTime(2026),
        systemType: FileSystemType.local,
      );
      File(f1.path!).writeAsStringSync('a');

      when(() => mockLocal.getRootDirectory())
          .thenAnswer((_) async => tempDir.path);
      when(() => mockLocal.getStorageSpace()).thenAnswer(
        (_) async => {'total': 1000, 'used': 200, 'available': 800},
      );
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => [f1]);
      when(() => mockLocal.compressItems(any(), any()))
          .thenThrow(Exception('single zip fail'));
      when(() => mockLocal.trashItems(any())).thenAnswer((_) async {});
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

      FilePicker.platform =
          FakeUploadPicker(p.join(tempDir.path, 'missing_upload.txt'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
          child: const MaterialApp(home: FileManagerScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Single-item compress error
      await tester.tap(find.byIcon(Icons.more_vert).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Compress'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 2. Long-press select -> share error, then delete
      await tester.longPress(find.text('a.txt'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byIcon(Icons.share));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.longPress(find.text('a.txt'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byIcon(Icons.delete));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // 3. FAB -> Upload File -> missing file -> Upload failed
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Upload File'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    });
  });

  group('NoteEditorScreen insert sketch with stroke', () {
    testWidgets('inserts sketch with stroke and trailing newline',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({});
      final mockRepo = MockNotesRepository();
      final mockMedia = MockMediaStorageService();
      final mockMaster = MockMasterPasswordService();
      when(() => mockMaster.activeKey).thenReturn(null);
      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => []);
      when(() => mockRepo.saveNote(any())).thenAnswer((_) async {});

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

      // Tap Sketch icon in AppBar
      await tester.tap(find.byTooltip('Sketch'));
      await tester.pumpAndSettle();

      // Draw a stroke on DrawingScreen so result != null
      final canvas = find.byType(GestureDetector).last;
      final center = tester.getCenter(canvas);
      await tester.dragFrom(center, const Offset(40, 40));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.check));
      await tester.pumpAndSettle();
    });
  });
}
