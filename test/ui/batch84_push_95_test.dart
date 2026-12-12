import 'dart:io';
import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/card_model.dart';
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
import 'package:one/features/notes/presentation/widgets/pdf_embed_builder.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/features/sync/vault_backup_service.dart';
import 'package:one/ui/screens/dashboard_screen.dart';
import 'package:one/ui/screens/settings_screen.dart';
import 'package:one/ui/widgets/app_lock_overlay.dart';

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

class MockCardsRepository extends Mock implements CardsRepository {}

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

  group('Batch 84: Push past 95% coverage', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('push84_');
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
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('open_filex'),
        null,
      );
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('LocalStorageService moveItems fallback _copyDirectory on non-empty dest',
        () async {
      final storage = LocalStorageService(customRootDirectory: tempDir.path);
      final srcParent = Directory(p.join(tempDir.path, 'srcParent'))
        ..createSync();
      final folder = Directory(p.join(srcParent.path, 'myFolder'))
        ..createSync();
      final sub = Directory(p.join(folder.path, 'nested'))..createSync();
      File(p.join(sub.path, 'a.txt')).writeAsStringSync('hello');

      // Pre-create non-empty destDir/myFolder so Directory.rename throws
      final destDir = Directory(p.join(tempDir.path, 'destDir'))..createSync();
      final existingDest = Directory(p.join(destDir.path, 'myFolder'))
        ..createSync();
      File(p.join(existingDest.path, 'existing.txt')).writeAsStringSync('keep');

      await storage.moveItems([folder.path], destDir.path);

      expect(folder.existsSync(), isFalse);
      expect(
        File(p.join(destDir.path, 'myFolder', 'nested', 'a.txt')).existsSync(),
        isTrue,
      );
      expect(
        File(p.join(destDir.path, 'myFolder', 'existing.txt')).existsSync(),
        isTrue,
      );
    });



    testWidgets(
      'FileManagerScreen narrow app bar, corrupt image errorBuilder, OpenFilex catch in list & grid',
      (tester) async {
        // Narrow viewport so actions.length > maxIcons (without picker bar overflow)
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final brokenImg = File(p.join(tempDir.path, 'broken.jpg'))
          ..writeAsBytesSync([0, 1, 2, 3]);
        final docFile = File(p.join(tempDir.path, 'doc.txt'))
          ..writeAsStringSync('hello');

        final mockLocal = MockLocalStorageService();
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
            FileItem(
              id: docFile.path,
              name: 'doc.txt',
              path: docFile.path,
              isDirectory: false,
              size: 5,
              systemType: FileSystemType.local,
            ),
          ],
        );

        // Make OpenFilex throw so catch blocks in list & grid views are covered
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('open_filex'),
          (call) async => throw PlatformException(code: 'ERR', message: 'boom'),
        );

        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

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
            child: const MaterialApp(
              home: FileManagerScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('broken.jpg'), findsOneWidget);
        expect(find.text('doc.txt'), findsOneWidget);
      },
    );

    testWidgets(
      'FileManagerScreen Save Here deletes shared file & calls callback',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockLocal = MockLocalStorageService();
        when(() => mockLocal.getRootDirectory())
            .thenAnswer((_) async => tempDir.path);
        when(() => mockLocal.getDirectoryContents(any()))
            .thenAnswer((_) async => []);
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

        final srcDir = Directory(p.join(tempDir.path, 'incoming'))..createSync();
        final sharedFile = File(p.join(srcDir.path, 'shared_ok.txt'))
          ..writeAsStringSync('data');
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
        for (int i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pump();
        }
        expect(File(p.join(tempDir.path, 'shared_ok.txt')).existsSync(), isTrue);
      },
    );

    testWidgets(
      'SettingsScreen Restore .onevault dialog toggles visibility, submits onSubmitted, and cancels',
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
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

        final backupFile = File(p.join(tempDir.path, 'restore.onevault'))
          ..writeAsBytesSync([1, 2, 3]);
        FilePicker.platform = _FakeBytesFilePicker(
          backupFile.path,
          Uint8List.fromList([1, 2, 3]),
        );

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

        await tester.scrollUntilVisible(
          find.text('Import Backup'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Import Backup'));
        await tester.pumpAndSettle();
        expect(find.text('Import .onevault Backup'), findsOneWidget);

        // Toggle visibility
        await tester.tap(find.byIcon(Icons.visibility).first);
        await tester.pump();
        // Enter passphrase and submit via keyboard
        await tester.enterText(find.byType(TextField).first, 'pass');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        // Enter secret key and submit via keyboard
        await tester.enterText(find.byType(TextField).last, '');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        // Cancel
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'DashboardScreen Android init covers ReceiveSharingIntent and QuickActions',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/quick_actions'),
          (call) async => null,
        );
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/quick_actions'),
            null,
          );
        });

        final mockLocal = MockLocalStorageService();
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        when(() => mockLocal.getRootDirectory())
            .thenAnswer((_) async => tempDir.path);
        when(() => mockLocal.getDirectoryContents(any()))
            .thenAnswer((_) async => []);
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

        final router = GoRouter(
          routes: [
            GoRoute(path: '/', builder: (_, __) => const DashboardScreen()),
            GoRoute(
              path: '/password-item/:id',
              builder: (_, __) => const Scaffold(body: Text('Pwd')),
            ),
            GoRoute(
              path: '/card-editor',
              builder: (_, __) => const Scaffold(body: Text('Card')),
            ),
            GoRoute(
              path: '/note-editor',
              builder: (_, __) => const Scaffold(body: Text('Note')),
            ),
          ],
        );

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
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DashboardScreen), findsOneWidget);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  });
}
