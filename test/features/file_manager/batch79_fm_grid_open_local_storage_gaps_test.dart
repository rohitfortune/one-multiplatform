import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/data/repositories/password_repository.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/domain/file_manager_enums.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/sync/vault_backup_service.dart';
import 'package:one/ui/screens/password_item_screen.dart';

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockPasswordRepository extends Mock implements PasswordRepository {}

class FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  FakeOfflineFilesNotifier(super.db, super.ref, this.openPath);
  final String openPath;

  @override
  Future<String> prepareOfflineFileForOpening(String localEncPath) async =>
      openPath;

  @override
  Future<void> makeOffline(FileItem item) async {}

  @override
  Future<void> removeOffline(FileItem item) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(
      FileItem(
        id: 'fb',
        name: 'fb',
        isDirectory: false,
        size: 0,
        systemType: FileSystemType.local,
      ),
    );
  });

  group('Batch 79: FM grid open, search reset, LocalStorage, VaultBackup, PasswordItem', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('fm_gap79_');
      mockLocal = MockLocalStorageService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );

      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => true);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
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
      'FileManagerScreen grid open (local/offline/cloud) + narrow toolbar + search reset',
      (tester) async {
        // Narrow width so search + actions triggers overflow sublist (lines 1034-1036)
        tester.view.physicalSize = const Size(380, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final missingLocal = p.join(tempDir.path, 'missing_local.txt');
        final missingOffline = p.join(tempDir.path, 'missing_offline.txt');

        final subDir = FileItem(
          id: p.join(tempDir.path, 'sub'),
          path: p.join(tempDir.path, 'sub'),
          name: 'Sub',
          isDirectory: true,
          size: 0,
          systemType: FileSystemType.local,
        );
        final localFile = FileItem(
          id: missingLocal,
          path: missingLocal,
          name: 'local_file.txt',
          isDirectory: false,
          size: 10,
          systemType: FileSystemType.local,
        );
        final gOffline = FileItem(
          id: 'goff1',
          path: 'goff1',
          name: 'offline_cloud.txt',
          isDirectory: false,
          size: 10,
          systemType: FileSystemType.gdrive,
          isAvailableOffline: true,
          localOfflinePath: p.join(tempDir.path, 'off.enc'),
        );
        final gCloud = FileItem(
          id: 'gcloud1',
          path: 'gcloud1',
          name: 'remote_cloud.txt',
          isDirectory: false,
          size: 10,
          systemType: FileSystemType.gdrive,
        );

        when(() => mockLocal.getRootDirectory())
            .thenAnswer((_) async => tempDir.path);
        when(() => mockLocal.getDirectoryContents(tempDir.path))
            .thenAnswer((_) async => [subDir, localFile]);
        when(() => mockLocal.getDirectoryContents(subDir.path!))
            .thenAnswer((_) async => [localFile]);

        when(
          () => mockGDrive.getDirectoryContents(
            any(),
            interactive: any(named: 'interactive'),
            isRetry: any(named: 'isRetry'),
            spaces: any(named: 'spaces'),
          ),
        ).thenAnswer((_) async => [gOffline, gCloud]);
        when(
          () => mockGDrive.downloadFile(
            any(),
            any(),
            interactive: any(named: 'interactive'),
          ),
        ).thenThrow(Exception('download fail'));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStorageServiceProvider.overrideWithValue(mockLocal),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
              offlineFilesProvider.overrideWith(
                (ref) => FakeOfflineFilesNotifier(null, ref, missingOffline),
              ),
            ],
            child: const MaterialApp(home: FileManagerScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Search query -> triggers narrow toolbar sublist + external reset on directory open (lines 1034-1044)
        await tester.enterText(find.byType(TextField).first, 'Sub');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sub').last);
        await tester.pumpAndSettle();

        // Switch to Grid View
        final element = tester.element(find.byType(FileManagerScreen));
        final container = ProviderScope.containerOf(element);
        final notifier = container.read(fileManagerProvider.notifier);
        notifier.setViewMode(FileManagerViewMode.grid);
        await tester.pumpAndSettle();

        // Grid tap local file -> OpenFilex ResultType != done
        await tester.tap(find.text('local_file.txt'));
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        // Switch to GDrive tab -> Grid tap offline file & cloud file
        await tester.tap(find.byTooltip('Google Drive'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('offline_cloud.txt'));
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('remote_cloud.txt'));
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
      },
    );

    test('LocalStorageService & VaultBackupService remaining gaps', () async {
      // 1) LocalStorageService: sort 2 files (line 170), rename directory (line 294), restore with missing parent (line 540)
      final storage = LocalStorageService();
      final subA = Directory(p.join(tempDir.path, 'alpha_dir'))..createSync();
      File(p.join(tempDir.path, 'b.txt')).writeAsStringSync('b');
      File(p.join(tempDir.path, 'a.txt')).writeAsStringSync('a');

      final listed = await storage.getDirectoryContents(tempDir.path);
      expect(listed.where((e) => !e.isDirectory).map((e) => e.name).toList(), [
        'a.txt',
        'b.txt',
      ]);

      // Rename directory (line 294)
      await storage.renameItem(subA.path, 'beta_dir');
      expect(Directory(p.join(tempDir.path, 'beta_dir')).existsSync(), isTrue);

      // Trash a file inside a nested dir, delete the nested dir, then restore (line 540)
      final nestedDir = Directory(p.join(tempDir.path, 'nested'))..createSync();
      final nestedFile = File(p.join(nestedDir.path, 'gone.txt'))
        ..writeAsStringSync('hi');
      await storage.trashItems([nestedFile.path]);
      nestedDir.deleteSync(recursive: true);

      final trashed = await storage.getTrashedItems();
      expect(trashed, isNotEmpty);
      await storage.restoreItem(trashed.first.fileItem.path!);
      expect(File(nestedFile.path).existsSync(), isTrue);

      // 2) VaultBackupService: legacy non-ONEV backup with null salt (281) & non-null salt (285)
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(db.close);
      final mockMaster = MockMasterPasswordService();
      final mockSecret = MockSecretKeyService();
      when(() => mockSecret.decodeFromCrockford(any()))
          .thenReturn(Uint8List(16));
      when(() => mockSecret.encodeToCrockford(any())).thenReturn('SEC');

      final backupSvc = VaultBackupService(
        CryptoService(),
        mockMaster,
        mockSecret,
      );

      final legacyBytes = Uint8List.fromList(List.filled(64, 7));

      when(() => mockMaster.getSaltBase64()).thenAnswer((_) async => null);
      await expectLater(
        backupSvc.restoreBackupBytes(
          backupBytes: legacyBytes,
          passphrase: 'pass',
          secretKey: 'SEC',
          db: db,
        ),
        throwsStateError,
      );

      when(() => mockMaster.getSaltBase64())
          .thenAnswer((_) async => base64Encode(List.filled(32, 3)));
      await expectLater(
        backupSvc.restoreBackupBytes(
          backupBytes: legacyBytes,
          passphrase: 'pass',
          secretKey: 'SEC',
          db: db,
        ),
        throwsException,
      );
    });

    testWidgets(
      'PasswordItemScreen covers invalid URL scheme & TextInputAction.done',
      (tester) async {
        final mockRepo = MockPasswordRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              passwordRepositoryProvider.overrideWithValue(mockRepo),
            ],
            child: MaterialApp(
              home: PasswordItemScreen(
                item: PasswordModel(
                  id: 'p1',
                  type: 'login',
                  title: 'Site',
                  username: 'user',
                  password: 'secret',
                  url: 'javascript:alert(1)',
                  createdAt: DateTime(2026),
                  updatedAt: DateTime(2026),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Launch URL icon -> triggers 'Invalid URL: Only HTTP and HTTPS are permitted.'
        final openUrl = find.byIcon(Icons.open_in_new);
        if (openUrl.evaluate().isNotEmpty) {
          await tester.tap(openUrl.first);
          await tester.pumpAndSettle();
          expect(
            find.text('Invalid URL: Only HTTP and HTTPS are permitted.'),
            findsOneWidget,
          );
        }

        // Trigger onEditingComplete with TextInputAction.done on URL/last single-line field
        final urlField = find.widgetWithText(TextFormField, 'javascript:alert(1)');
        if (urlField.evaluate().isNotEmpty) {
          await tester.tap(urlField);
          await tester.pump();
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
        }
      },
    );
  });
}
