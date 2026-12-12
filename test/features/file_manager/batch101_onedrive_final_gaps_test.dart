import 'dart:async';
import 'dart:convert';
import 'dart:io';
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
    this.streamError = false,
  });
  final int _statusCode;
  final List<int> _bodyBytes;
  final bool streamError;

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
    if (streamError) {
      return Stream<List<int>>.fromFuture(
        Future<List<int>>.error(const SocketException('stream err')),
      ).listen(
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

  group('Batch 101: OneDriveService final gaps', () {
    late Directory tempDir;
    final storageMap = <String, String>{};
    const storageChannel =
        MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    const urlLauncherChannel = MethodChannel('plugins.flutter.io/url_launcher');

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('onedrive101_');
      storageMap.clear();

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
          default:
            return null;
        }
      });

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(urlLauncherChannel, (call) async {
        if (call.method == 'launch' || call.method == 'launchUrl') return true;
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

    test('getDirectoryContents interactive:false unauthenticated throws NotConnectedException (line 372)',
        () async {
      final svc = OneDriveService(
        clientIdOverride: 'cid',
        appLinks: MockAppLinks(),
      );
      await expectLater(
        svc.getDirectoryContents('root', interactive: false),
        throwsException,
      );
    });

    test('PKCE authenticate onCredentialsRefreshed fires on expired token refresh (lines 232-235)',
        () async {
      final mockLinks = MockAppLinks();
      final ctrl = StreamController<Uri>.broadcast();
      when(() => mockLinks.uriLinkStream).thenAnswer((_) => ctrl.stream);
      final svc = OneDriveService(clientIdOverride: 'cid', appLinks: mockLinks);

      await HttpOverrides.runZoned(
        () async {
          final fut = svc.authenticate(interactive: true);
          await Future<void>.delayed(const Duration(milliseconds: 20));
          ctrl.add(Uri.parse('onevault://auth?code=pkce_refresh'));
          expect(await fut, isTrue);

          // Because expires_in was 0, credentials are expired; next call refreshes & writes storage
          final items = await svc.getDirectoryContents('root');
          expect(items, isEmpty);
          expect(storageMap['onedrive_credentials'], contains('refreshed_tok'));
        },
        createHttpClient: (_) => _FakeHttpClient((method, uri) async {
          if (uri.path.contains('token')) {
            final isRefresh = storageMap.containsKey('onedrive_credentials');
            return _FakeHttpClientResponse(
              200,
              utf8.encode(jsonEncode({
                'access_token': isRefresh ? 'refreshed_tok' : 'initial_tok',
                'refresh_token': 'ref_tok',
                'token_type': 'bearer',
                'expires_in': isRefresh ? 3600 : 0,
              })),
            );
          }
          return _FakeHttpClientResponse(
            200,
            utf8.encode(jsonEncode({'value': []})),
          );
        }),
      );
      await ctrl.close();
    });

    test('downloadFile deletes partial file when stream errors (lines 713, 715)',
        () async {
      final creds = oauth2.Credentials(
        'access-tok',
        refreshToken: 'refresh-tok',
        tokenEndpoint: Uri.parse('https://example.com/token'),
        expiration: DateTime.now().add(const Duration(hours: 1)),
      );
      final client = oauth2.Client(
        creds,
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({'@microsoft.graph.downloadUrl': 'https://dl.example.com/f'}),
            200,
          ),
        ),
      );
      final svc = OneDriveService(client: client, clientIdOverride: 'cid');
      final outFile = File(p.join(tempDir.path, 'partial.bin'));

      await HttpOverrides.runZoned(
        () async {
          await expectLater(
            svc.downloadFile('id1', outFile.path),
            throwsException,
          );
          expect(outFile.existsSync(), isFalse);
        },
        createHttpClient: (_) => _FakeHttpClient(
          (method, uri) async =>
              _FakeHttpClientResponse(200, [], streamError: true),
        ),
      );
    });
  });
}
