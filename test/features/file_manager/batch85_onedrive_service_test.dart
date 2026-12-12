import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:oauth2/oauth2.dart' as oauth2;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';

class MockAppLinks extends Mock implements AppLinks {}

class _FakeHttpHeaders extends Fake implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void forEach(void Function(String name, List<String> values) action) {}
}

class _FakeHttpClientResponse extends Fake implements HttpClientResponse {
  _FakeHttpClientResponse(this._statusCode, this._bodyBytes);
  final int _statusCode;
  final List<int> _bodyBytes;

  @override
  int get statusCode => _statusCode;

  @override
  bool get isRedirect => false;

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  bool get persistentConnection => true;

  @override
  String get reasonPhrase => 'OK';

  @override
  int get contentLength => _bodyBytes.length;

  @override
  HttpHeaders get headers => _FakeHttpHeaders();

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_bodyBytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}

class _FakeHttpClientRequest extends Fake implements HttpClientRequest {
  _FakeHttpClientRequest(this._response);
  final HttpClientResponse _response;

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  bool persistentConnection = true;

  @override
  HttpHeaders get headers => _FakeHttpHeaders();

  @override
  set contentLength(int value) {}

  @override
  void add(List<int> data) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await stream.drain<void>();
  }

  @override
  Future<HttpClientResponse> close() async => _response;
}

class _FakeHttpClient extends Fake implements HttpClient {
  _FakeHttpClient(this.handler);
  final Future<HttpClientResponse> Function(String method, Uri uri) handler;

  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    return _FakeHttpClientRequest(await handler(method, url));
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  oauth2.Client makeClient(
    Future<http.Response> Function(http.Request req) handler,
  ) {
    final creds = oauth2.Credentials(
      'access-tok',
      refreshToken: 'refresh-tok',
      tokenEndpoint: Uri.parse('https://example.com/token'),
      expiration: DateTime.now().add(const Duration(hours: 1)),
    );
    return oauth2.Client(creds, httpClient: MockClient(handler));
  }

  group('OneDriveService full API coverage', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('onedrive_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('isLoggedIn returns true when client is already valid', () async {
      final service = OneDriveService(
        client: makeClient((_) async => http.Response('{}', 200)),
      );
      expect(await service.isLoggedIn(), isTrue);
    });

    test('getDirectoryContents parses root, subfolder, and throws on error',
        () async {
      final service = OneDriveService(
        client: makeClient((req) async {
          if (req.url.path.contains('root/children')) {
            return http.Response(
              jsonEncode({
                'value': [
                  {
                    'id': 'dir1',
                    'name': 'Docs',
                    'folder': {},
                    'size': 0,
                    'lastModifiedDateTime': '2026-01-01T00:00:00Z',
                  },
                  {
                    'id': 'f1',
                    'name': 'note.txt',
                    'size': 42,
                  },
                ],
              }),
              200,
            );
          }
          if (req.url.path.contains('items/dir1/children')) {
            return http.Response('server error', 500);
          }
          return http.Response('{}', 404);
        }),
      );

      final items = await service.getDirectoryContents('root');
      expect(items.length, 2);
      expect(items[0].isDirectory, isTrue);
      expect(items[0].systemType, FileSystemType.onedrive);
      expect(items[1].name, 'note.txt');

      await expectLater(
        service.getDirectoryContents('dir1'),
        throwsException,
      );
    });

    test('getStorageSpace handles valid quota, missing quota, and non-200',
        () async {
      int call = 0;
      final service = OneDriveService(
        client: makeClient((req) async {
          call++;
          if (call == 1) {
            return http.Response(
              jsonEncode({
                'quota': {'total': '1000', 'used': 250},
              }),
              200,
            );
          }
          if (call == 2) {
            return http.Response(jsonEncode({}), 200);
          }
          return http.Response('err', 500);
        }),
      );

      final s1 = await service.getStorageSpace();
      expect(s1['total'], 1000);
      expect(s1['used'], 250);
      expect(s1['available'], 750);

      final s2 = await service.getStorageSpace();
      expect(s2['total'], 0);

      final s3 = await service.getStorageSpace();
      expect(s3['total'], 0);
    });

    test('getFileMetadata returns metadata for root/subfolder and null on 404',
        () async {
      final service = OneDriveService(
        client: makeClient((req) async {
          if (req.url.path.contains('root:/found.txt')) {
            return http.Response(
              jsonEncode({
                'id': 'id1',
                'lastModifiedDateTime': '2026-01-01T00:00:00Z',
              }),
              200,
            );
          }
          return http.Response('not found', 404);
        }),
      );

      final meta = await service.getFileMetadata('found.txt', 'root');
      expect(meta?['id'], 'id1');

      final missing = await service.getFileMetadata('missing.txt', 'folder1');
      expect(missing, isNull);
    });

    test('uploadFileAsBytes handles small upload, error, and large upload session',
        () async {
      int mode = 0;
      final service = OneDriveService(
        client: makeClient((req) async {
          if (req.url.path.contains('createUploadSession')) {
            if (mode == 2) return http.Response('bad session', 500);
            if (mode == 3) return http.Response(jsonEncode({}), 200);
            return http.Response(
              jsonEncode({'uploadUrl': 'https://upload.example.com/chunk'}),
              200,
            );
          }
          if (mode == 1) return http.Response('upload err', 500);
          return http.Response('{}', 201);
        }),
      );

      // Small upload success (root & subfolder)
      await service.uploadFileAsBytes(Uint8List(10), 'a.bin', 'root');
      await service.uploadFileAsBytes(Uint8List(10), 'b.bin', 'fld1');

      // Small upload error
      mode = 1;
      await expectLater(
        service.uploadFileAsBytes(Uint8List(10), 'c.bin', 'root'),
        throwsException,
      );

      // Large upload (> 4MB) with HttpOverrides for http.put
      mode = 0;
      await HttpOverrides.runZoned(
        () async {
          await service.uploadFileAsBytes(
            Uint8List(4 * 1024 * 1024 + 10),
            'big.bin',
            'root',
          );
        },
        createHttpClient: (_) => _FakeHttpClient(
          (method, uri) async => _FakeHttpClientResponse(201, []),
        ),
      );

      // Large upload session error
      mode = 2;
      await expectLater(
        service.uploadFileAsBytes(
          Uint8List(4 * 1024 * 1024 + 10),
          'big2.bin',
          'fld1',
        ),
        throwsException,
      );

      // Large upload missing uploadUrl
      mode = 3;
      await expectLater(
        service.uploadFileAsBytes(
          Uint8List(4 * 1024 * 1024 + 10),
          'big3.bin',
          'root',
        ),
        throwsException,
      );
    });

    test('uploadFile handles overwrite=false collision rename and errors',
        () async {
      final f1 = File(p.join(tempDir.path, 'doc.txt'))
        ..writeAsStringSync('hello');
      final f2 = File(p.join(tempDir.path, 'noext'))..writeAsStringSync('yo');

      int getCount = 0;
      bool failPut = false;
      final service = OneDriveService(
        client: makeClient((req) async {
          if (req.method == 'GET') {
            getCount++;
            // First check returns 200 (exists), second returns 404 (free)
            return http.Response('{}', getCount.isOdd ? 200 : 404);
          }
          if (failPut) return http.Response('err', 500);
          return http.Response('{}', 201);
        }),
      );

      await service.uploadFile(f1.path, 'root', overwrite: false);
      await service.uploadFile(f2.path, 'fld1', overwrite: false);

      failPut = true;
      await expectLater(
        service.uploadFile(f1.path, 'root', overwrite: true),
        throwsException,
      );
    });

    test('downloadFileAsBytes and downloadFile handle success and errors',
        () async {
      int metaStatus = 200;
      String? dlUrl = 'https://dl.example.com/file';
      final service = OneDriveService(
        client: makeClient((req) async {
          if (metaStatus != 200) return http.Response('err', metaStatus);
          return http.Response(
            jsonEncode({
              if (dlUrl != null) '@microsoft.graph.downloadUrl': dlUrl,
            }),
            200,
          );
        }),
      );

      await HttpOverrides.runZoned(
        () async {
          final bytes = await service.downloadFileAsBytes('id1');
          expect(utf8.decode(bytes), 'file-content');

          final outPath = p.join(tempDir.path, 'out.txt');
          await service.downloadFile('id1', outPath);
          expect(File(outPath).readAsStringSync(), 'file-content');
        },
        createHttpClient: (_) => _FakeHttpClient(
          (method, uri) async =>
              _FakeHttpClientResponse(200, utf8.encode('file-content')),
        ),
      );

      // Missing downloadUrl
      dlUrl = null;
      await expectLater(service.downloadFileAsBytes('id1'), throwsException);
      await expectLater(
        service.downloadFile('id1', p.join(tempDir.path, 'x.txt')),
        throwsException,
      );

      // Metadata non-200
      metaStatus = 404;
      await expectLater(service.downloadFileAsBytes('id1'), throwsException);
      await expectLater(
        service.downloadFile('id1', p.join(tempDir.path, 'x.txt')),
        throwsException,
      );
    });

    test('createFolder, renameItem, moveItems, copyItems, trashItems, shareItems',
        () async {
      bool shouldFail = false;
      final service = OneDriveService(
        client: makeClient((req) async {
          if (shouldFail) return http.Response('err', 500);
          if (req.url.path.endsWith('/children') && req.method == 'POST') {
            return http.Response(jsonEncode({'id': 'new-fld'}), 201);
          }
          if (req.method == 'PATCH') {
            return http.Response('{}', 200);
          }
          if (req.url.path.endsWith('/copy')) {
            return http.Response('', 202);
          }
          if (req.method == 'DELETE') {
            return http.Response('', 204);
          }
          if (req.url.path.endsWith('/createLink')) {
            return http.Response(
              jsonEncode({
                'link': {'webUrl': 'https://1drv.ms/test'},
              }),
              201,
            );
          }
          return http.Response('{}', 200);
        }),
      );

      expect(await service.createFolder('root', 'New'), 'new-fld');
      expect(await service.createFolder('p1', 'Sub'), 'new-fld');
      await service.renameItem('f1', 'Renamed.txt');
      await service.moveItems(['f1'], 'dest1');
      await service.copyItems(['f1'], 'dest1');
      await service.trashItems(['f1']);
      final links = await service.shareItems(['f1']);
      expect(links, ['https://1drv.ms/test']);

      shouldFail = true;
      await expectLater(service.createFolder('root', 'X'), throwsException);
      await expectLater(service.renameItem('f1', 'X'), throwsException);
      await expectLater(service.moveItems(['f1'], 'd'), throwsException);
      await expectLater(service.copyItems(['f1'], 'd'), throwsException);
      await expectLater(service.trashItems(['f1']), throwsException);
      await expectLater(service.shareItems(['f1']), throwsException);
    });

    test('authenticate flows: cached creds, non-interactive, and PKCE redirect',
        () async {
      const storageChannel =
          MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      const urlLauncherChannel =
          MethodChannel('plugins.flutter.io/url_launcher');
      final Map<String, String> storageMap = {};

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(storageChannel, (call) async {
        final args = call.arguments as Map<dynamic, dynamic>?;
        final key = args?['key'] as String?;
        if (call.method == 'read' && key != null) return storageMap[key];
        if (call.method == 'write' && key != null) {
          storageMap[key] = args?['value'] as String? ?? '';
        } else if (call.method == 'delete' && key != null) {
          storageMap.remove(key);
        }
        return null;
      });

      bool launchReturns = true;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(urlLauncherChannel, (call) async {
        if (call.method == 'canLaunch') return true;
        if (call.method == 'launch' || call.method == 'launchUrl') {
          return launchReturns;
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(storageChannel, null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(urlLauncherChannel, null);
      });

      // 1. Already authenticated client
      final alreadyAuthed = OneDriveService(
        client: makeClient((_) async => http.Response('{}', 200)),
        clientIdOverride: 'cid',
      );
      expect(await alreadyAuthed.authenticate(interactive: false), isTrue);

      // 2. Non-interactive with empty storage -> false
      final mockLinks = MockAppLinks();
      final svc = OneDriveService(clientIdOverride: 'cid', appLinks: mockLinks);
      expect(await svc.authenticate(interactive: false), isFalse);

      // 3. Cached valid credentials -> true
      final validCreds = oauth2.Credentials(
        'tok',
        refreshToken: 'ref',
        tokenEndpoint: Uri.parse('https://example.com/token'),
        expiration: DateTime.now().add(const Duration(hours: 1)),
      );
      storageMap['onedrive_credentials'] = validCreds.toJson();
      expect(await svc.authenticate(interactive: false), isTrue);
      await svc.logout();

      // 4. Interactive: launchUrl returns false -> throws
      launchReturns = false;
      await expectLater(svc.authenticate(interactive: true), throwsException);
      launchReturns = true;

      // 5. Interactive: redirect with error -> throws
      final ctrl = StreamController<Uri>.broadcast();
      when(() => mockLinks.uriLinkStream).thenAnswer((_) => ctrl.stream);
      final errFuture = svc.authenticate(interactive: true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      ctrl.add(Uri.parse('onevault://auth?error=access_denied&error_description=no'));
      await expectLater(errFuture, throwsException);

      // 6. Interactive: redirect missing code -> throws
      final noCodeFuture = svc.authenticate(interactive: true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      ctrl.add(Uri.parse('onevault://auth'));
      await expectLater(noCodeFuture, throwsException);

      // 7. Interactive: redirect with code -> token exchange 200 -> true
      await HttpOverrides.runZoned(
        () async {
          final okFuture = svc.authenticate(interactive: true);
          await Future<void>.delayed(const Duration(milliseconds: 20));
          ctrl.add(Uri.parse('onevault://auth?code=auth_code_123'));
          expect(await okFuture, isTrue);
        },
        createHttpClient: (_) => _FakeHttpClient(
          (method, uri) async => _FakeHttpClientResponse(
            200,
            utf8.encode(jsonEncode({
              'access_token': 'new_tok',
              'refresh_token': 'new_ref',
              'expires_in': 3600,
              'scope': 'Files.ReadWrite.All offline_access',
            })),
          ),
        ),
      );
      await ctrl.close();
    });

    test('getDirectoryContents 401 retry & upload/download HTTP failure branches',
        () async {
      // 401 triggers logout and retry (which throws because no clientId)
      final svc401 = OneDriveService(
        client: makeClient((_) async => http.Response('unauth', 401)),
      );
      await expectLater(svc401.getDirectoryContents('root'), throwsException);

      // Large chunk upload failure (500) & download file HTTP failure (500)
      final svc = OneDriveService(
        client: makeClient((req) async {
          if (req.url.path.contains('createUploadSession')) {
            return http.Response(
              jsonEncode({'uploadUrl': 'https://upload.example.com/chunk'}),
              200,
            );
          }
          return http.Response(
            jsonEncode({'@microsoft.graph.downloadUrl': 'https://dl.example.com/f'}),
            200,
          );
        }),
      );

      await HttpOverrides.runZoned(
        () async {
          await expectLater(
            svc.uploadFileAsBytes(
              Uint8List(4 * 1024 * 1024 + 10),
              'fail.bin',
              'root',
            ),
            throwsException,
          );
          await expectLater(svc.downloadFileAsBytes('id1'), throwsException);
          await expectLater(
            svc.downloadFile('id1', p.join(tempDir.path, 'fail.txt')),
            throwsException,
          );
        },
        createHttpClient: (_) => _FakeHttpClient(
          (method, uri) async => _FakeHttpClientResponse(500, []),
        ),
      );
    });
  });
}
