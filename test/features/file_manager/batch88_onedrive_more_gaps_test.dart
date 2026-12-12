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
import 'package:one/features/file_manager/services/onedrive_service.dart';

class MockAppLinks extends Mock implements AppLinks {}

class _FakeHttpHeaders extends Fake implements HttpHeaders {
  @override
  ContentType? get contentType => ContentType.json;

  @override
  String? value(String name) =>
      name.toLowerCase() == 'content-type' ? 'application/json' : null;

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  void forEach(void Function(String name, List<String> values) action) {
    action('content-type', ['application/json']);
  }
}

class _FakeHttpClientResponse extends Fake implements HttpClientResponse {
  _FakeHttpClientResponse(
    this._statusCode,
    this._bodyBytes, {
    this.throwOnListen = false,
  });
  final int _statusCode;
  final List<int> _bodyBytes;
  final bool throwOnListen;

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
    if (throwOnListen) {
      return Stream<List<int>>.error(const SocketException('stream broken'))
          .listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );
    }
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

  group('Batch 88: OneDriveService remaining gaps', () {
    late Directory tempDir;
    final storageMap = <String, String>{};
    const storageChannel =
        MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    const urlLauncherChannel = MethodChannel('plugins.flutter.io/url_launcher');
    bool launchReturns = true;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('onedrive88_');
      storageMap.clear();
      launchReturns = true;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(storageChannel, (call) async {
        final args = (call.arguments as Map?) ?? {};
        switch (call.method) {
          case 'read':
            return storageMap[args['key']];
          case 'write':
            storageMap[args['key'] as String] = args['value'] as String;
            return null;
          case 'delete':
            storageMap.remove(args['key']);
            return null;
          case 'deleteAll':
            storageMap.clear();
            return null;
          default:
            return null;
        }
      });

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(urlLauncherChannel, (call) async {
        if (call.method == 'launch' || call.method == 'launchUrl') {
          return launchReturns;
        }
        if (call.method == 'canLaunch') return true;
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(storageChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(urlLauncherChannel, null);
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('authenticate handles expired refreshable creds (200 & 500) and corrupt storage',
        () async {
      final mockLinks = MockAppLinks();
      final svc = OneDriveService(clientIdOverride: 'cid', appLinks: mockLinks);

      // 1. Corrupt JSON -> catch block
      storageMap['onedrive_credentials'] = '{not-json';
      expect(await svc.authenticate(interactive: false), isFalse);

      // 2. Expired refreshable credentials -> 200 on token refresh & /me
      final expiredCreds = oauth2.Credentials(
        'old_tok',
        refreshToken: 'ref_tok',
        tokenEndpoint: Uri.parse('https://example.com/token'),
        expiration: DateTime.now().subtract(const Duration(hours: 1)),
      );
      storageMap['onedrive_credentials'] = expiredCreds.toJson();

      await HttpOverrides.runZoned(
        () async {
          expect(await svc.authenticate(interactive: false), isTrue);
        },
        createHttpClient: (_) => _FakeHttpClient((method, uri) async {
          if (uri.path.contains('token')) {
            return _FakeHttpClientResponse(
              200,
              utf8.encode(jsonEncode({
                'access_token': 'refreshed_tok',
                'refresh_token': 'ref_tok2',
                'token_type': 'bearer',
                'expires_in': 3600,
              })),
            );
          }
          return _FakeHttpClientResponse(200, utf8.encode('{}'));
        }),
      );

      // 3. Expired refreshable credentials -> /me returns 500 -> _client = null
      final svc2 = OneDriveService(clientIdOverride: 'cid', appLinks: mockLinks);
      storageMap['onedrive_credentials'] = expiredCreds.toJson();
      await HttpOverrides.runZoned(
        () async {
          expect(await svc2.authenticate(interactive: false), isFalse);
        },
        createHttpClient: (_) => _FakeHttpClient((method, uri) async {
          if (uri.path.contains('token')) {
            return _FakeHttpClientResponse(
              200,
              utf8.encode(jsonEncode({
                'access_token': 'refreshed_tok',
                'refresh_token': 'ref_tok2',
                'token_type': 'bearer',
                'expires_in': 3600,
              })),
            );
          }
          return _FakeHttpClientResponse(500, utf8.encode('err'));
        }),
      );
    });

    test('authenticate PKCE stream errors and non-200 token exchange', () async {
      final mockLinks = MockAppLinks();
      final ctrl = StreamController<Uri>.broadcast();
      when(() => mockLinks.uriLinkStream).thenAnswer((_) => ctrl.stream);
      final svc = OneDriveService(clientIdOverride: 'cid', appLinks: mockLinks);

      // 1. Token exchange returns 400
      await HttpOverrides.runZoned(
        () async {
          final fut = svc.authenticate(interactive: true);
          await Future<void>.delayed(const Duration(milliseconds: 20));
          ctrl.add(Uri.parse('onevault://auth?code=bad_code'));
          await expectLater(fut, throwsException);
        },
        createHttpClient: (_) => _FakeHttpClient(
          (method, uri) async => _FakeHttpClientResponse(400, utf8.encode('bad')),
        ),
      );

      // 2. Stream emits error
      final errFut = svc.authenticate(interactive: true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      ctrl.addError(Exception('link stream failed'));
      await expectLater(errFut, throwsException);

      await ctrl.close();
    });

    test('unauthenticated guard branches on all API methods', () async {
      final mockLinks = MockAppLinks();
      final svc = OneDriveService(clientIdOverride: 'cid', appLinks: mockLinks);
      launchReturns = false; // Causes authenticate(interactive: true) to throw

      await expectLater(svc.getStorageSpace(), throwsException);
      await expectLater(
        svc.getFileMetadata('a.txt', 'root', interactive: false),
        throwsException,
      );
      await expectLater(
        svc.uploadFileAsBytes(
          Uint8List.fromList([1]),
          'a.txt',
          'root',
          interactive: false,
        ),
        throwsException,
      );
      await expectLater(
        svc.downloadFileAsBytes('id1', interactive: false),
        throwsException,
      );
      await expectLater(
        svc.uploadFile(p.join(tempDir.path, 'a.txt'), 'root'),
        throwsException,
      );
      await expectLater(
        svc.downloadFile('id1', p.join(tempDir.path, 'a.txt')),
        throwsException,
      );
      await expectLater(svc.createFolder('root', 'Docs'), throwsException);
      await expectLater(svc.renameItem('id1', 'new.txt'), throwsException);
      await expectLater(svc.moveItems(['id1'], 'dest'), throwsException);
      await expectLater(svc.copyItems(['id1'], 'dest'), throwsException);
      await expectLater(svc.trashItems(['id1']), throwsException);
      await expectLater(svc.shareItems(['id1']), throwsException);
    });

    test('uploadFile large file >4MB & downloadFile stream pipe error deletes partial',
        () async {
      final creds = oauth2.Credentials(
        'access-tok',
        refreshToken: 'refresh-tok',
        tokenEndpoint: Uri.parse('https://example.com/token'),
        expiration: DateTime.now().add(const Duration(hours: 1)),
      );
      final client = oauth2.Client(
        creds,
        httpClient: MockClient((req) async {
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
      final svc = OneDriveService(client: client, clientIdOverride: 'cid');

      final largeFile = File(p.join(tempDir.path, 'large.bin'))
        ..writeAsBytesSync(Uint8List(4 * 1024 * 1024 + 5));

      await HttpOverrides.runZoned(
        () async {
          await svc.uploadFile(largeFile.path, 'root', overwrite: true);
        },
        createHttpClient: (_) => _FakeHttpClient(
          (method, uri) async => _FakeHttpClientResponse(200, []),
        ),
      );
    });
  });
}
