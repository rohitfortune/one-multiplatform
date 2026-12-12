import 'dart:convert';
import 'dart:io';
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
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/features/sync/vault_backup_service.dart';
import 'package:one/ui/screens/settings_screen.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

class MockVaultBackupService extends Mock implements VaultBackupService {}

class MockNotesRepository extends Mock implements NotesRepository {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class FakeFilePicker extends FilePicker with MockPlatformInterfaceMixin {
  FakeFilePicker(this.filePath);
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
      PlatformFile(
        name: p.basename(filePath),
        size: 3,
        path: filePath,
      ),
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
    registerFallbackValue(AppDatabase(e: NativeDatabase.memory()));
  });

  group('SettingsScreen AutoSync mismatch, export & import path gaps', () {
    testWidgets(
        'covers AutoSync mismatch Update Passphrase/Overwrite fail, export, and path import',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({
        'setting_sync_provider': 'gdrive',
        'setting_auto_sync': false,
      });

      final tempDir = Directory.systemTemp.createTempSync('set70_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final importFile = File(p.join(tempDir.path, 'vault.onevault'))
        ..writeAsBytesSync([1, 2, 3]);

      FilePicker.platform = FakeFilePicker(importFile.path);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => null,
      );

      final mockMaster = MockMasterPasswordService();
      final mockSecret = MockSecretKeyService();
      final mockBio = MockBiometricService();
      final mockGDrive = MockGDriveService();
      final mockOneDrive = MockOneDriveService();
      final mockSync = MockCloudSyncService();
      final mockBackup = MockVaultBackupService();

      when(() => mockMaster.activePassphrase).thenReturn('pass123');
      when(() => mockMaster.retrievePasswordForBiometrics())
          .thenAnswer((_) async => null);
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'K');
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => true);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(
        () => mockSync.sync(
          interactive: any(named: 'interactive'),
          onBeforeRestore: any(named: 'onBeforeRestore'),
        ),
      ).thenThrow(Exception('Master password does not match'));
      when(() => mockSync.forceBackup())
          .thenThrow(Exception('force backup fail'));

      var exportCalls = 0;
      when(() => mockBackup.exportBackupBytes(any())).thenAnswer((_) async {
        exportCalls++;
        if (exportCalls == 1) return Uint8List.fromList([1, 2, 3]);
        throw Exception('export err');
      });

      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(() async => db.close());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWith((ref) => db),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            cloudSyncServiceProvider.overrideWithValue(mockSync),
            vaultBackupServiceProvider.overrideWithValue(mockBackup),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Toggle Auto Sync ON -> Master mismatch -> Update Passphrase -> Cancel
      final autoSyncTile = find.widgetWithText(SwitchListTile, 'Auto Sync');
      await tester.ensureVisible(autoSyncTile);
      await tester.tap(autoSyncTile);
      await tester.pumpAndSettle();
      if (find.text('Update Passphrase').evaluate().isNotEmpty) {
        await tester.tap(find.text('Update Passphrase'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel').last);
        await tester.pumpAndSettle();
      }

      // 2. Toggle Auto Sync ON again -> Overwrite Cloud (fail)
      await tester.tap(autoSyncTile);
      await tester.pumpAndSettle();
      if (find.text('Overwrite Cloud').evaluate().isNotEmpty) {
        await tester.tap(find.text('Overwrite Cloud'));
        await tester.pumpAndSettle();
      }

      // 3. Export .onevault success then error
      final exportTile = find.text('Export Backup');
      await tester.ensureVisible(exportTile);
      await tester.tap(exportTile);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      await tester.tap(exportTile);
      await tester.pumpAndSettle();

      // 4. Import .onevault via file path (bytes == null) -> passphrase dialog -> Cancel
      final importTile = find.text('Import Backup');
      await tester.ensureVisible(importTile);
      await tester.tap(importTile);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      if (find.text('Cancel').evaluate().isNotEmpty) {
        await tester.tap(find.text('Cancel').last);
        await tester.pumpAndSettle();
      }
    });
  });

  group('NoteEditorScreen sketch edit & share error', () {
    testWidgets('edits sketch via DrawingScreen and handles share error',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => throw PlatformException(code: 'share_err'),
      );

      final mockRepo = MockNotesRepository();
      final mockMedia = MockMediaStorageService();
      final mockMaster = MockMasterPasswordService();
      when(() => mockMaster.activeKey).thenReturn(null);
      when(() => mockRepo.getAllNotes()).thenAnswer((_) async => []);
      when(() => mockRepo.saveNote(any())).thenAnswer((_) async {});

      const png1x1Base64 =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
      final sketchPayload = jsonEncode({
        'strokes': [
          {
            'points': [
              {'x': 10.0, 'y': 10.0},
              {'x': 20.0, 'y': 20.0},
            ],
            'color': 0xFF000000,
            'strokeWidth': 3.0,
          }
        ],
        'preview': png1x1Base64,
      });

      final note = NoteModel(
        id: 'n-sketch70',
        title: 'Sketch Edit',
        content: jsonEncode([
          {
            'insert': {'sketch': sketchPayload}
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
      await tester.pumpAndSettle();

      // Long press sketch -> triggers share error snackbar
      final sketchGesture = find
          .ancestor(
            of: find.byType(Image),
            matching: find.byType(GestureDetector),
          )
          .first;
      tester.widget<GestureDetector>(sketchGesture).onLongPress!();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      // Tap sketch -> opens DrawingScreen -> tap Save (Icons.check)
      tester.widget<GestureDetector>(sketchGesture).onTap!();
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.check));
      await tester.pumpAndSettle();
    });
  });
}
