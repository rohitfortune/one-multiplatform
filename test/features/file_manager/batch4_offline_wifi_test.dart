import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/domain/file_manager_enums.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/services/tls_certificate_helper.dart';
import 'package:one/features/file_manager/services/wifi_transfer_service.dart';

class _MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class _FakeFileManagerNotifier extends StateNotifier<FileManagerState>
    with Mock
    implements FileManagerNotifier {
  final Future<void> Function(FileItem item, String targetPath) onDownload;
  int refreshCount = 0;

  _FakeFileManagerNotifier(this.onDownload)
      : super(FileManagerState(currentTab: FileManagerTab.local, tabStates: const {}));

  @override
  Future<void> downloadFileToDevice(FileItem item, String targetPath) =>
      onDownload(item, targetPath);

  @override
  Future<void> refresh() async {
    refreshCount++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OfflineFilesNotifier full coverage', () {
    late Directory tempRoot;
    late Directory docsDir;
    late Directory tmpDir;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('offline_files_test_');
      docsDir = Directory(p.join(tempRoot.path, 'docs'))..createSync();
      tmpDir = Directory(p.join(tempRoot.path, 'tmp'))..createSync();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async {
          if (call.method == 'getApplicationDocumentsDirectory') {
            return docsDir.path;
          }
          if (call.method == 'getTemporaryDirectory') {
            return tmpDir.path;
          }
          return null;
        },
      );
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('makeOffline, prepareOfflineFileForOpening, removeOffline, clearOnLock, clearAllOfflineFiles', () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(db.close);

      final mockMp = _MockMasterPasswordService();
      final key = SecretKey(List.filled(32, 7));
      when(() => mockMp.activeKey).thenReturn(key);

      final fakeFm = _FakeFileManagerNotifier((item, targetPath) async {
        await File(targetPath).writeAsString('hello offline content');
      });

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          masterPasswordServiceProvider.overrideWithValue(mockMp),
          fileManagerProvider.overrideWith((ref) => fakeFm),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(offlineFilesProvider.notifier);
      await Future.delayed(Duration.zero);

      final dirItem = FileItem(
        id: 'd1',
        name: 'Folder',
        path: '/Folder',
        isDirectory: true,
        size: 0,
        systemType: FileSystemType.local,
      );
      await expectLater(() => notifier.makeOffline(dirItem), throwsException);

      final fileItem = FileItem(
        id: 'f1',
        name: 'secret.txt',
        path: '/secret.txt',
        isDirectory: false,
        size: 21,
        systemType: FileSystemType.local,
      );

      await notifier.makeOffline(fileItem);
      expect(container.read(offlineFilesProvider).value?.containsKey('f1'), isTrue);
      expect(fakeFm.refreshCount, 1);

      final encPath = container.read(offlineFilesProvider).value!['f1']!.localPath;
      final decryptedPath = await notifier.prepareOfflineFileForOpening(encPath);
      expect(await File(decryptedPath).readAsString(), 'hello offline content');

      // Plaintext path returns as-is
      expect(
        await notifier.prepareOfflineFileForOpening('/plain/file.txt'),
        '/plain/file.txt',
      );

      // Missing .enc file throws FileSystemException
      await expectLater(
        () => notifier.prepareOfflineFileForOpening('${docsDir.path}/missing.enc'),
        throwsA(isA<FileSystemException>()),
      );

      // removeOffline
      await notifier.removeOffline(fileItem);
      expect(container.read(offlineFilesProvider).value, isEmpty);

      // makeOffline again, then clearOnLock & clearAllOfflineFiles
      await notifier.makeOffline(fileItem);
      notifier.clearOnLock();
      expect(container.read(offlineFilesProvider).value, isEmpty);

      await notifier.clearAllOfflineFiles();
      expect(Directory(p.join(docsDir.path, 'offline_files')).existsSync(), isFalse);
    });

    test('throws when locked (db null or activeKey null)', () async {
      final mockMp = _MockMasterPasswordService();
      when(() => mockMp.activeKey).thenReturn(null);

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWith((ref) => null),
          masterPasswordServiceProvider.overrideWithValue(mockMp),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(offlineFilesProvider.notifier);
      await Future.delayed(Duration.zero);

      final fileItem = FileItem(
        id: 'f1',
        name: 'a.txt',
        path: '/a.txt',
        isDirectory: false,
        size: 21,
        systemType: FileSystemType.local,
      );
      await expectLater(() => notifier.makeOffline(fileItem), throwsException);
      await expectLater(() => notifier.removeOffline(fileItem), throwsException);
    });
  });

  group('WifiTransferService HTTP server & endpoints', () {
    late Directory rootDir;
    late WifiTransferService service;

    setUp(() async {
      rootDir = await Directory.systemTemp.createTemp('wifi_srv_test_');
      await File(p.join(rootDir.path, 'hello.txt')).writeAsString('world');
      await File(p.join(rootDir.path, 'secret.sqlite')).writeAsString('blocked');
      await Directory(p.join(rootDir.path, 'sub')).create();
      await File(p.join(rootDir.path, 'sub', 'nested.txt')).writeAsString('ok');
      service = WifiTransferService();
    });

    tearDown(() async {
      await service.stopServer();
      if (await rootDir.exists()) {
        await rootDir.delete(recursive: true);
      }
    });

    test('getLocalIpAddresses returns list cleanly', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/network_info'),
        (call) async => '192.168.1.50',
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/network_info'),
          null,
        );
      });
      final ips = await service.getLocalIpAddresses();
      expect(ips, contains('192.168.1.50'));
    });

    test('serves HTML, lists files, downloads, uploads, and enforces auth & path safety', () async {
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = prevOverrides);

      final bundle = await TlsCertificateHelper.createSelfSignedContext(
        ipAddresses: ['127.0.0.1'],
      );
      await service.startServer(
        rootDir.path,
        securityContext: bundle.securityContext,
      );
      expect(service.isRunning, isTrue);
      final port = service.serverPort;
      final client = HttpClient()..badCertificateCallback = (_, _, _) => true;
      addTearDown(client.close);

      // 1. Unauthenticated /api/files -> 401
      var req = await client.getUrl(Uri.parse('https://127.0.0.1:$port/api/files'));
      var resp = await req.close();
      expect(resp.statusCode, 401);
      await resp.drain();

      // Pair via QR flow
      req = await client.getUrl(Uri.parse('https://127.0.0.1:$port/'));
      resp = await req.close();
      expect(resp.statusCode, 200);
      final pairHtml = await utf8.decodeStream(resp);
      final pairingId =
          RegExp(r"const pairingId = '([^']+)';").firstMatch(pairHtml)!.group(1)!;
      expect(service.approvePairing('one-pair:$pairingId'), isTrue);

      req = await client.getUrl(
        Uri.parse('https://127.0.0.1:$port/api/pair/status?id=$pairingId'),
      );
      resp = await req.close();
      final cookie = resp.headers.value('set-cookie')!.split(';').first;
      await resp.drain();

      // 2. GET / -> 200 HTML
      req = await client.getUrl(Uri.parse('https://127.0.0.1:$port/'));
      req.headers.set('cookie', cookie);
      resp = await req.close();
      expect(resp.statusCode, 200);
      final html = await utf8.decodeStream(resp);
      expect(html, contains('One File Transfer'));
      final csrfToken =
          RegExp(r"const csrfToken = '([^']+)';").firstMatch(html)!.group(1)!;

      // 3. GET /api/files -> 200 JSON (excludes .sqlite)
      req = await client.getUrl(Uri.parse('https://127.0.0.1:$port/api/files'));
      req.headers.set('cookie', cookie);
      resp = await req.close();
      expect(resp.statusCode, 200);
      final list = jsonDecode(await utf8.decodeStream(resp)) as List;
      expect(list.any((e) => e['name'] == 'hello.txt'), isTrue);
      expect(list.any((e) => e['name'] == 'secret.sqlite'), isFalse);

      // 4. GET /api/files?path=.. -> 403
      req = await client.getUrl(
        Uri.parse('https://127.0.0.1:$port/api/files?path=..'),
      );
      req.headers.set('cookie', cookie);
      resp = await req.close();
      expect(resp.statusCode, 403);
      await resp.drain();

      // 5. GET /download?path=hello.txt -> 200
      req = await client.getUrl(
        Uri.parse('https://127.0.0.1:$port/download?path=hello.txt'),
      );
      req.headers.set('cookie', cookie);
      resp = await req.close();
      expect(resp.statusCode, 200);
      expect(await utf8.decodeStream(resp), 'world');

      // 6. GET /download?path=sub -> 404 (File.exists() is false for directory)
      req = await client.getUrl(
        Uri.parse('https://127.0.0.1:$port/download?path=sub'),
      );
      req.headers.set('cookie', cookie);
      resp = await req.close();
      expect(resp.statusCode, 404);
      await resp.drain();

      // 7. GET /download?path=missing.txt -> 404
      req = await client.getUrl(
        Uri.parse('https://127.0.0.1:$port/download?path=missing.txt'),
      );
      req.headers.set('cookie', cookie);
      resp = await req.close();
      expect(resp.statusCode, 404);
      await resp.drain();

      // 8. GET /download?path=secret.sqlite -> 403
      req = await client.getUrl(
        Uri.parse('https://127.0.0.1:$port/download?path=secret.sqlite'),
      );
      req.headers.set('cookie', cookie);
      resp = await req.close();
      expect(resp.statusCode, 403);
      await resp.drain();

      // 9. POST /upload (non-multipart -> 400)
      req = await client.postUrl(Uri.parse('https://127.0.0.1:$port/upload'));
      req.headers.set('cookie', cookie);
      req.headers.set('x-csrf-token', csrfToken);
      resp = await req.close();
      expect(resp.statusCode, 400);
      await resp.drain();

      // 10. POST /upload (multipart) -> 200
      const boundary = '----TestBoundary123';
      final body = '--$boundary\r\n'
          'Content-Disposition: form-data; name="path"\r\n\r\n'
          'sub\r\n'
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="file"; filename="up.txt"\r\n'
          'Content-Type: text/plain\r\n\r\n'
          'uploaded body\r\n'
          '--$boundary--\r\n';
      req = await client.postUrl(Uri.parse('https://127.0.0.1:$port/upload'));
      req.headers.set('cookie', cookie);
      req.headers.set('x-csrf-token', csrfToken);
      req.headers.set('content-type', 'multipart/form-data; boundary=$boundary');
      req.add(utf8.encode(body));
      resp = await req.close();
      expect(resp.statusCode, 200);
      await resp.drain();
      expect(
        await File(p.join(rootDir.path, 'sub', 'up.txt')).readAsString(),
        'uploaded body',
      );
    });
  });
}
