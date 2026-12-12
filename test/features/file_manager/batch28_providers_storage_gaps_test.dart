import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:one/core/providers.dart';
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:http/io_client.dart';
import 'package:one/features/file_manager/services/tls_certificate_helper.dart';
import 'package:one/features/file_manager/services/wifi_transfer_service.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockCryptoService extends Mock implements CryptoService {}

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class FakeFile extends Fake implements File {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(FakeFile());
    registerFallbackValue(SecretKey(List.filled(32, 1)));
    registerFallbackValue(
      FileItem(
        id: 'fake',
        name: 'fake',
        isDirectory: false,
        size: 0,
        systemType: FileSystemType.local,
      ),
    );
  });

  group('OfflineFilesNotifier gaps', () {
    late Directory tempDir;
    late AppDatabase db;
    late MockMasterPasswordService mockMaster;
    late MockCryptoService mockCrypto;
    late MockGDriveService mockGDrive;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('offline_gaps_');
      db = AppDatabase(e: NativeDatabase.memory());
      mockMaster = MockMasterPasswordService();
      mockCrypto = MockCryptoService();
      mockGDrive = MockGDriveService();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      await db.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('prunes dangling offline records and validates key/temp/encrypt failures',
        () async {
      // Insert a dangling record whose localPath doesn't exist
      await db.into(db.offlineFiles).insert(
            OfflineFilesCompanion.insert(
              id: 'dangling-1',
              systemType: 'gdrive',
              localPath: p.join(tempDir.path, 'does_not_exist.enc'),
              name: 'ghost.txt',
              createdAt: Value(DateTime.now()),
            ),
          );

      when(() => mockMaster.activeKey).thenReturn(null);

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          masterPasswordServiceProvider.overrideWithValue(mockMaster),
          cryptoServiceProvider.overrideWithValue(mockCrypto),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
        ],
      );
      addTearDown(container.dispose);

      // Trigger load and let microtasks settle
      container.read(offlineFilesProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final map = container.read(offlineFilesProvider).valueOrNull ?? {};
      expect(map.containsKey('dangling-1'), isFalse);

      final notifier = container.read(offlineFilesProvider.notifier);
      final gItem = FileItem(
        id: 'gd-1',
        name: 'doc.txt',
        isDirectory: false,
        size: 5,
        systemType: FileSystemType.gdrive,
      );

      // Vault locked -> throws
      await expectLater(notifier.makeOffline(gItem), throwsException);

      // Vault unlocked, but downloadFile doesn't create temp file -> throws
      final key = SecretKey(List.filled(32, 7));
      when(() => mockMaster.activeKey).thenReturn(key);
      when(() => mockGDrive.downloadFile('gd-1', any()))
          .thenAnswer((_) async {});
      await expectLater(notifier.makeOffline(gItem), throwsException);

      // Download creates temp file, but encryptFileStream fails and partial enc is cleaned up
      when(() => mockGDrive.downloadFile('gd-1', any()))
          .thenAnswer((inv) async {
        final target = inv.positionalArguments[1] as String;
        File(target).writeAsStringSync('plain');
      });
      when(() => mockCrypto.encryptFileStream(any(), any(), any()))
          .thenAnswer((inv) async {
        final encFile = inv.positionalArguments[1] as File;
        encFile.writeAsStringSync('partial');
        throw Exception('encrypt boom');
      });
      await expectLater(notifier.makeOffline(gItem), throwsException);
      final encPath = p.join(tempDir.path, 'offline_files', 'gd-1_doc.txt.enc');
      expect(File(encPath).existsSync(), isFalse);

      // prepareOfflineFileForOpening error paths
      when(() => mockMaster.activeKey).thenReturn(null);
      final existingEnc = File(encPath)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('cipher');
      await expectLater(
        notifier.prepareOfflineFileForOpening(existingEnc.path),
        throwsException,
      );

      // decryptFileStream failure cleans up partial decrypted file
      when(() => mockMaster.activeKey).thenReturn(key);
      when(() => mockCrypto.decryptFileStream(any(), any(), any()))
          .thenAnswer((inv) async {
        final outFile = inv.positionalArguments[1] as File;
        outFile.writeAsStringSync('partial-dec');
        throw Exception('decrypt boom');
      });
      await expectLater(
        notifier.prepareOfflineFileForOpening(existingEnc.path),
        throwsException,
      );
      final decPath = p.join(tempDir.path, 'OneDecryptedFiles', 'gd-1_doc.txt');
      expect(File(decPath).existsSync(), isFalse);
    });
  });

  group('FileManagerNotifier compression, extraction, and cross-cloud paste',
      () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('fm_gaps_');
      mockLocal = MockLocalStorageService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      when(() => mockLocal.getRootDirectory())
          .thenAnswer((_) async => tempDir.path);
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => []);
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

    test('compressSelected collisions/errors and extractArchive collision',
        () async {
      final f1 = File(p.join(tempDir.path, 'note.txt'))..writeAsStringSync('1');
      final f2 = File(p.join(tempDir.path, 'pic.png'))..writeAsStringSync('2');
      // Pre-create note.zip to force note_1.zip collision
      File(p.join(tempDir.path, 'note.zip')).writeAsStringSync('existing');
      Directory(p.join(tempDir.path, 'bundle')).createSync();

      final items = <FileItem>[
        FileItem(
          id: f1.path,
          name: 'note.txt',
          isDirectory: false,
          size: 1,
          path: f1.path,
          systemType: FileSystemType.local,
        ),
        FileItem(
          id: f2.path,
          name: 'pic.png',
          isDirectory: false,
          size: 1,
          path: f2.path,
          systemType: FileSystemType.local,
        ),
      ];
      when(() => mockLocal.getDirectoryContents(tempDir.path))
          .thenAnswer((_) async => items);

      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(mockLocal),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(fileManagerProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Single item compress with default name -> note_1.zip
      when(() => mockLocal.compressItems(any(), any()))
          .thenAnswer((_) async {});
      await notifier.compressSelectedItems([items[0]]);
      verify(
        () => mockLocal.compressItems(
          [f1.path],
          p.join(tempDir.path, 'note_1.zip'),
        ),
      ).called(1);

      // Multi-item compress -> Archive.zip, throws and cleans up partial file
      when(() => mockLocal.compressItems(any(), any()))
          .thenAnswer((inv) async {
        final zipPath = inv.positionalArguments[1] as String;
        File(zipPath).writeAsStringSync('bad');
        throw Exception('zip fail');
      });
      await expectLater(
        notifier.compressSelectedItems(items),
        throwsException,
      );
      expect(File(p.join(tempDir.path, 'Archive.zip')).existsSync(), isFalse);

      // extractArchive collision -> bundle_1
      final zipItem = FileItem(
        id: 'z1',
        name: 'bundle.zip',
        isDirectory: false,
        size: 10,
        path: p.join(tempDir.path, 'bundle.zip'),
        systemType: FileSystemType.local,
      );
      when(() => mockLocal.extractArchive(any(), any()))
          .thenAnswer((_) async {});
      await notifier.extractArchive(zipItem);
      verify(
        () => mockLocal.extractArchive(
          zipItem.path!,
          p.join(tempDir.path, 'bundle_1'),
        ),
      ).called(1);
    });

    test('cross-cloud pasteClipboard moves folders/files across local, gdrive, onedrive',
        () async {
      final localSub = Directory(p.join(tempDir.path, 'sub'))..createSync();
      final localFile = File(p.join(localSub.path, 'hello.txt'))
        ..writeAsStringSync('hi');

      final localFolderItem = FileItem(
        id: localSub.path,
        name: 'sub',
        isDirectory: true,
        size: 0,
        path: localSub.path,
        systemType: FileSystemType.local,
      );
      final localChildFile = FileItem(
        id: localFile.path,
        name: 'hello.txt',
        isDirectory: false,
        size: 2,
        path: localFile.path,
        systemType: FileSystemType.local,
      );

      when(() => mockLocal.getDirectoryContents(localSub.path))
          .thenAnswer((_) async => [localChildFile]);
      when(() => mockLocal.trashItems(any())).thenAnswer((_) async {});

      when(() => mockGDrive.getDirectoryContents(any()))
          .thenAnswer((_) async => []);
      when(() => mockGDrive.createFolder(any(), any()))
          .thenAnswer((_) async => 'gd-new-folder');
      when(() => mockGDrive.uploadFile(any(), any()))
          .thenAnswer((_) async => 'gd-uploaded');
      when(() => mockGDrive.trashItems(any())).thenAnswer((_) async {});

      when(() => mockOneDrive.getDirectoryContents(any()))
          .thenAnswer((_) async => []);
      when(() => mockOneDrive.createFolder(any(), any()))
          .thenAnswer((_) async => 'od-new-folder');
      when(() => mockOneDrive.downloadFile(any(), any()))
          .thenAnswer((inv) async {
        final dest = inv.positionalArguments[1] as String;
        File(dest).writeAsStringSync('od-bytes');
      });
      when(() => mockOneDrive.trashItems(any())).thenAnswer((_) async {});

      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(mockLocal),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(fileManagerProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 1. Cut local folder -> paste into GDrive
      notifier.setClipboard([localFolderItem], isMove: true);
      notifier.switchTab(FileManagerTab.gDrive);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await notifier.pasteClipboard();

      verify(() => mockGDrive.createFolder('root', 'sub')).called(1);
      verify(() => mockGDrive.uploadFile(any(), 'gd-new-folder')).called(1);
      verify(() => mockLocal.trashItems([localSub.path])).called(1);

      // 2. Cut OneDrive folder (with child file) -> paste into Local
      final odFolder = FileItem(
        id: 'od-dir',
        name: 'od_sub',
        isDirectory: true,
        size: 0,
        systemType: FileSystemType.onedrive,
      );
      final odChild = FileItem(
        id: 'od-f1',
        name: 'remote.txt',
        isDirectory: false,
        size: 8,
        systemType: FileSystemType.onedrive,
      );
      when(() => mockOneDrive.getDirectoryContents('od-dir'))
          .thenAnswer((_) async => [odChild]);
      when(() => mockLocal.createFolder(tempDir.path, 'od_sub'))
          .thenAnswer((_) async => p.join(tempDir.path, 'od_sub_dest'));
      Directory(p.join(tempDir.path, 'od_sub_dest')).createSync();

      notifier.switchTab(FileManagerTab.oneDrive);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      notifier.setClipboard([odFolder], isMove: true);

      notifier.switchTab(FileManagerTab.local);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await notifier.pasteClipboard();

      expect(
        File(p.join(tempDir.path, 'od_sub_dest', 'remote.txt')).existsSync(),
        isTrue,
      );
      verify(() => mockOneDrive.trashItems(['od-dir'])).called(1);
    });
  });

  group('WifiTransferService HTTP edge cases', () {
    late Directory tempDir;
    late WifiTransferService service;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('wifi_gaps_');
      service = WifiTransferService();
    });

    tearDown(() async {
      await service.stopServer();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('download/upload error branches and multipart upload with path field',
        () async {
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      try {
        Directory(p.join(tempDir.path, 'subdir')).createSync();
        final bundle = await TlsCertificateHelper.createSelfSignedContext(
          ipAddresses: ['127.0.0.1'],
        );
        await service.startServer(
          tempDir.path,
          securityContext: bundle.securityContext,
        );
        final baseUrl = 'https://127.0.0.1:${service.serverPort}';
        final rawClient = HttpClient()..badCertificateCallback = (_, _, _) => true;
        final ioClient = IOClient(rawClient);
        addTearDown(ioClient.close);

        final pairRes = await ioClient.get(Uri.parse('$baseUrl/'));
        final pairingId = RegExp(r"const pairingId = '([^']+)';")
            .firstMatch(pairRes.body)!
            .group(1)!;
        expect(service.approvePairing('one-pair:$pairingId'), isTrue);
        final statusRes = await ioClient.get(
          Uri.parse('$baseUrl/api/pair/status?id=$pairingId'),
        );
        final cookie = statusRes.headers['set-cookie']!.split(';').first;
        final homeRes = await ioClient.get(
          Uri.parse('$baseUrl/'),
          headers: {'cookie': cookie},
        );
        final csrfToken = RegExp(r"const csrfToken = '([^']+)';")
            .firstMatch(homeRes.body)!
            .group(1)!;
        final authHeaders = {'cookie': cookie, 'x-csrf-token': csrfToken};

        // Download missing file -> 404
        final missingRes = await ioClient.get(
          Uri.parse('$baseUrl/download?path=nope.txt'),
          headers: authHeaders,
        );
        expect(missingRes.statusCode, 404);

        // Download directory -> File.exists() is false so returns 404
        final dirRes = await ioClient.get(
          Uri.parse('$baseUrl/download?path=subdir'),
          headers: authHeaders,
        );
        expect(dirRes.statusCode, 404);

        // Download traversal -> 403
        final travRes = await ioClient.get(
          Uri.parse('$baseUrl/download?path=../escape.txt'),
          headers: authHeaders,
        );
        expect(travRes.statusCode, 403);

        // Upload non-multipart -> 400
        final badUpload = await ioClient.post(
          Uri.parse('$baseUrl/upload'),
          headers: authHeaders,
          body: 'plain',
        );
        expect(badUpload.statusCode, 400);

        // Upload multipart with `path` form field -> creates nested dir and writes file
        final req = http.MultipartRequest(
          'POST',
          Uri.parse('$baseUrl/upload'),
        );
        req.headers.addAll(authHeaders);
        req.fields['path'] = 'nested/dir';
        req.files.add(
          http.MultipartFile.fromBytes(
            'file',
            utf8.encode('uploaded content'),
            filename: 'hello.txt',
          ),
        );
        final streamed = await ioClient.send(req);
        expect(streamed.statusCode, 200);
        expect(
          File(p.join(tempDir.path, 'nested', 'dir', 'hello.txt'))
              .readAsStringSync(),
          'uploaded content',
        );

        // Upload collision with existing directory name -> auto-renames safely
        final dirCollisionReq = http.MultipartRequest(
          'POST',
          Uri.parse('$baseUrl/upload'),
        );
        dirCollisionReq.headers.addAll(authHeaders);
        dirCollisionReq.files.add(
          http.MultipartFile.fromBytes(
            'file',
            utf8.encode('x'),
            filename: 'subdir',
          ),
        );
        final dirCollisionRes = await ioClient.send(dirCollisionReq);
        expect(dirCollisionRes.statusCode, 200);
        expect(File(p.join(tempDir.path, 'subdir (1)')).existsSync(), isTrue);
      } finally {
        HttpOverrides.global = prevOverrides;
      }
    });
  });
}
