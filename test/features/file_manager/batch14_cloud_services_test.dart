import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:oauth2/oauth2.dart' as oauth2;
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeGoogleSignInPlatform extends GoogleSignInPlatform
    with MockPlatformInterfaceMixin {
  final StreamController<AuthenticationEvent> eventsController =
      StreamController<AuthenticationEvent>.broadcast();

  bool shouldReturnNullLightweight = false;
  bool shouldReturnNullAuth = false;
  bool shouldReturnNullTokens = false;
  Exception? errorOnAuth;

  static const _user = GoogleSignInUserData(
    email: 'tester@example.com',
    id: 'user-123',
    displayName: 'Test User',
  );

  @override
  Stream<AuthenticationEvent> get authenticationEvents => eventsController.stream;

  @override
  Future<void> init(InitParameters params) async {}

  @override
  Future<AuthenticationResults?> attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) async {
    if (shouldReturnNullLightweight) return null;
    return AuthenticationResults(
      user: _user,
      authenticationTokens: const AuthenticationTokenData(idToken: 'id-tok'),
    );
  }

  @override
  Future<AuthenticationResults> authenticate(AuthenticateParameters params) async {
    if (errorOnAuth != null) throw errorOnAuth!;
    if (shouldReturnNullAuth) {
      throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
        description: 'Canceled',
      );
    }
    return AuthenticationResults(
      user: _user,
      authenticationTokens: const AuthenticationTokenData(idToken: 'id-tok'),
    );
  }

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async {
    if (shouldReturnNullTokens) return null;
    return ClientAuthorizationTokenData(accessToken: 'fake-access-token');
  }

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async =>
      null;

  @override
  Future<void> signOut(SignOutParams params) async {}

  @override
  Future<void> disconnect(DisconnectParams params) async {}

  @override
  bool supportsAuthenticate() => true;

  @override
  bool authorizationRequiresUserInteraction() => false;

  void dispose() {
    eventsController.close();
  }
}

typedef DriveRequestHandler = ({int statusCode, Map<String, String> headers, List<int> body})
    Function(String method, Uri uri, String requestBody);

class FakeHttpClient implements io.HttpClient {
  final DriveRequestHandler handler;
  FakeHttpClient(this.handler);

  @override
  Future<io.HttpClientRequest> openUrl(String method, Uri url) async {
    return FakeHttpClientRequest(method, url, handler);
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeHttpHeaders implements io.HttpHeaders {
  final Map<String, List<String>> _map = {};

  FakeHttpHeaders([Map<String, String>? initial]) {
    initial?.forEach((k, v) => _map[k.toLowerCase()] = [v]);
  }

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _map[name.toLowerCase()] = [value.toString()];
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _map.putIfAbsent(name.toLowerCase(), () => []).add(value.toString());
  }

  @override
  String? value(String name) => _map[name.toLowerCase()]?.first;

  @override
  List<String>? operator [](String name) => _map[name.toLowerCase()];

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _map.forEach(action);
  }

  @override
  io.ContentType? get contentType {
    final v = value(io.HttpHeaders.contentTypeHeader);
    return v != null ? io.ContentType.parse(v) : null;
  }

  @override
  set contentType(io.ContentType? value) {
    if (value != null) {
      set(io.HttpHeaders.contentTypeHeader, value.toString());
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class FakeHttpClientRequest implements io.HttpClientRequest {
  @override
  final String method;
  @override
  final Uri uri;
  final DriveRequestHandler handler;

  @override
  final io.HttpHeaders headers = FakeHttpHeaders();
  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  int contentLength = -1;
  @override
  bool persistentConnection = true;

  final List<int> _body = [];

  FakeHttpClientRequest(this.method, this.uri, this.handler);

  @override
  void add(List<int> data) => _body.addAll(data);

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final chunk in stream) {
      _body.addAll(chunk);
    }
  }

  @override
  Future<io.HttpClientResponse> close() async {
    String bodyStr = '';
    try {
      bodyStr = utf8.decode(_body);
    } catch (_) {}
    final res = handler(method, uri, bodyStr);
    return FakeHttpClientResponse(res.statusCode, res.headers, res.body);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class FakeHttpClientResponse extends Stream<List<int>>
    implements io.HttpClientResponse {
  @override
  final int statusCode;
  @override
  final io.HttpHeaders headers;
  final List<int> _body;

  FakeHttpClientResponse(
    this.statusCode,
    Map<String, String> headersMap,
    this._body,
  ) : headers = FakeHttpHeaders(headersMap);

  @override
  String get reasonPhrase => 'OK';

  @override
  int get contentLength => _body.length;

  @override
  bool get isRedirect => false;

  @override
  List<io.RedirectInfo> get redirects => const [];

  @override
  bool get persistentConnection => true;

  @override
  io.HttpClientResponseCompressionState get compressionState =>
      io.HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.value(_body).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

({int statusCode, Map<String, String> headers, List<int> body}) _jsonResp(
  Object data, {
  int statusCode = 200,
}) =>
    (
      statusCode: statusCode,
      headers: {'content-type': 'application/json; charset=utf-8'},
      body: utf8.encode(jsonEncode(data)),
    );

({int statusCode, Map<String, String> headers, List<int> body}) _bytesResp(
  List<int> bytes, {
  int statusCode = 200,
}) =>
    (
      statusCode: statusCode,
      headers: {'content-type': 'application/octet-stream'},
      body: bytes,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GDriveService full API & auth coverage', () {
    late GoogleSignInPlatform originalPlatform;
    late FakeGoogleSignInPlatform fakeSignIn;
    late GDriveService service;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      originalPlatform = GoogleSignInPlatform.instance;
      fakeSignIn = FakeGoogleSignInPlatform();
      GoogleSignInPlatform.instance = fakeSignIn;
      service = GDriveService(SettingsService(), ConsoleCrashReporter());
    });

    tearDown(() {
      GoogleSignInPlatform.instance = originalPlatform;
      fakeSignIn.dispose();
      debugDefaultTargetPlatformOverride = null;
    });

    test('initialize on macOS & auth events update state', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await service.initialize();
      await service.initialize(); // cached _initFuture

      final events = <Object?>[];
      final sub = service.onCurrentUserChanged.listen(events.add);

      final user = FakeGoogleSignInPlatform._user;
      fakeSignIn.eventsController.add(
        AuthenticationEventSignIn(
          user: user,
          authenticationTokens: const AuthenticationTokenData(idToken: 'id-tok'),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      fakeSignIn.eventsController.add(AuthenticationEventSignOut());
      await Future<void>.delayed(Duration.zero);

      expect(events.length, 2);
      expect(events.first, isNotNull);
      expect(events.last, isNull);
      await sub.cancel();
    });

    test('isUserCanceled detects platform and string variants', () {
      expect(
        GDriveService.isUserCanceled(
          PlatformException(code: 'SIGN_IN_CANCELED'),
        ),
        isTrue,
      );
      expect(
        GDriveService.isUserCanceled(
          PlatformException(code: '12501'),
        ),
        isTrue,
      );
      expect(
        GDriveService.isUserCanceled(
          PlatformException(code: 'other', message: 'User cancelled the flow'),
        ),
        isTrue,
      );
      expect(
        GDriveService.isUserCanceled(Exception('sign_in_failed: 12501')),
        isTrue,
      );
      expect(
        GDriveService.isUserCanceled(Exception('network timeout')),
        isFalse,
      );
    });

    test('authenticate interactive/non-interactive, isLoggedIn, logout', () async {
      await SettingsService().setGoogleDriveConnected(true);
      fakeSignIn.shouldReturnNullTokens = true;
      expect(await service.authenticate(interactive: false), isFalse);

      fakeSignIn.shouldReturnNullTokens = false;
      expect(await service.authenticate(interactive: false), isTrue);
      expect(service.isReady, isTrue);

      await service.logout();
      expect(service.isReady, isFalse);

      expect(await service.authenticate(interactive: true), isTrue);
      expect(await service.isLoggedIn(), isTrue);

      fakeSignIn.errorOnAuth = Exception('unexpected');
      await service.logout();
      await expectLater(
        () => service.authenticate(interactive: true),
        throwsException,
      );
    });

    test('CRUD, upload, download, revisions, move, copy, share, space', () async {
      final tempDir = await io.Directory.systemTemp.createTemp('gdrive_test_');
      addTearDown(() => tempDir.delete(recursive: true));

      final localFile = io.File('${tempDir.path}/note.txt')
        ..writeAsStringSync('hello drive');

      var listCallCount = 0;
      var folderListCount = 0;

      await io.HttpOverrides.runZoned(
        () async {
          expect(await service.authenticate(interactive: true), isTrue);

          final items = await service.getDirectoryContents('root');
          expect(items.length, 2);
          expect(items.first.isDirectory, isTrue);
          expect(items.last.name, 'file.bin');

          final appData = await service.getDirectoryContents('appDataFolder');
          expect(appData.length, 2);

          final metaFound = await service.getFileMetadata('note.txt', 'root');
          expect(metaFound?['id'], 'f1');

          final metaMissing =
              await service.getFileMetadata('missing.txt', 'root');
          expect(metaMissing, isNull);

          // uploadFileAsBytes: create + overwrite update
          await service.uploadFileAsBytes(
            Uint8List.fromList([1, 2, 3]),
            'new.bin',
            'root',
          );
          await service.uploadFileAsBytes(
            Uint8List.fromList([4, 5]),
            'note.txt',
            'appDataFolder',
            overwrite: true,
          );

          // uploadFile: collision rename (1) + overwrite
          listCallCount = 0;
          await service.uploadFile(localFile, 'root', overwrite: false);
          await service.uploadFile(localFile, 'root', overwrite: true);

          // downloadFile & downloadFileAsBytes
          final savePath = '${tempDir.path}/downloaded.bin';
          await service.downloadFile('f1', savePath);
          expect(io.File(savePath).readAsBytesSync(), [9, 8, 7]);
          final dlBytes = await service.downloadFileAsBytes('f1');
          expect(dlBytes, [9, 8, 7]);

          // revisions
          final revs = await service.getFileRevisions('f1');
          expect(revs.length, 1);
          expect(revs.first.id, 'rev1');
          final revBytes = await service.downloadRevisionAsBytes('f1', 'rev1');
          expect(revBytes, [9, 8, 7]);

          // createFolder with duplicate name resolution
          folderListCount = 0;
          final createdId = await service.createFolder('root', 'Docs');
          expect(createdId, 'new-folder-id');

          // trash, rename, space, move, copy (file + recursive folder), share
          await service.trashFile('f1');
          await service.trashItems(['f1', 'f2']);
          await service.renameItem('f1', 'renamed.txt');

          final space = await service.getStorageSpace();
          expect(space['total'], 1000);
          expect(space['used'], 250);
          expect(space['available'], 750);

          await service.moveItems(['f1'], 'dest-folder');
          await service.copyItems(['f1', 'folder-src'], 'dest-folder');

          final links = await service.shareItems(['f1']);
          expect(links, ['https://drive.google.com/file/d/f1/view']);
        },
        createHttpClient: (_) => FakeHttpClient((method, uri, body) {
          final path = uri.path;
          final q = uri.queryParameters['q'] ?? '';
          final alt = uri.queryParameters['alt'];

          if (path.endsWith('/about')) {
            return _jsonResp({
              'storageQuota': {'limit': '1000', 'usage': '250'},
            });
          }
          if (path.endsWith('/permissions')) {
            return _jsonResp({'id': 'perm1', 'type': 'anyone', 'role': 'reader'});
          }
          if (path.endsWith('/revisions')) {
            return _jsonResp({
              'revisions': [
                {'id': 'rev1', 'size': '3'},
              ],
            });
          }
          if (path.contains('/revisions/')) {
            if (alt == 'media') return _bytesResp([9, 8, 7]);
            return _jsonResp({'id': 'rev1'});
          }
          if (path.endsWith('/files') && method == 'GET') {
            if (q.contains("name = 'missing.txt'")) {
              return _jsonResp({'files': []});
            }
            if (q.contains("name = 'note.txt'")) {
              listCallCount++;
              return _jsonResp({
                'files': [
                  {
                    'id': 'f1',
                    'name': 'note.txt',
                    'modifiedTime': '2026-01-01T00:00:00.000Z',
                  },
                ],
              });
            }
            if (q.contains("name = 'note (1).txt'")) {
              return _jsonResp({'files': []});
            }
            if (q.contains("mimeType = 'application/vnd.google-apps.folder'")) {
              folderListCount++;
              if (folderListCount == 1) {
                return _jsonResp({
                  'files': [
                    {'id': 'existing-dir'},
                  ],
                });
              }
              return _jsonResp({'files': []});
            }
            if (q.contains("'folder-src' in parents")) {
              return _jsonResp({
                'files': [
                  {
                    'id': 'child-file',
                    'name': 'child.txt',
                    'mimeType': 'text/plain',
                  },
                ],
              });
            }
            return _jsonResp({
              'files': [
                {
                  'id': 'dir1',
                  'name': 'FolderA',
                  'mimeType': 'application/vnd.google-apps.folder',
                },
                {
                  'id': 'f1',
                  'name': 'file.bin',
                  'mimeType': 'application/octet-stream',
                  'size': '128',
                  'modifiedTime': '2026-01-01T00:00:00.000Z',
                },
              ],
            });
          }
          if (path.endsWith('/files') && method == 'POST') {
            return _jsonResp({'id': 'new-folder-id', 'name': 'created'});
          }
          if (path.contains('/upload/drive/v3/files')) {
            return _jsonResp({'id': 'uploaded-id', 'name': 'uploaded'});
          }
          if (path.endsWith('/copy') && method == 'POST') {
            return _jsonResp({'id': 'copied-id', 'name': 'copied'});
          }
          if (path.contains('/files/') && method == 'GET') {
            if (alt == 'media') return _bytesResp([9, 8, 7]);
            final id = path.split('/').last;
            if (id == 'folder-src') {
              return _jsonResp({
                'id': 'folder-src',
                'name': 'SrcDir',
                'mimeType': 'application/vnd.google-apps.folder',
              });
            }
            return _jsonResp({
              'id': id,
              'name': 'file.bin',
              'mimeType': 'application/octet-stream',
              'parents': ['old-parent'],
              'webViewLink': 'https://drive.google.com/file/d/f1/view',
            });
          }
          if (path.contains('/files/') && method == 'PATCH') {
            return _jsonResp({'id': 'f1'});
          }
          return _jsonResp({});
        }),
      );
    });

    test('401 retry succeeds on refresh and insufficient_scopes logs out',
        () async {
      var callNum = 0;
      await io.HttpOverrides.runZoned(
        () async {
          await service.authenticate(interactive: true);
          final res = await service.getStorageSpace();
          expect(res['total'], 0); // empty quota falls back to zeros

          // Trigger insufficient_scopes -> logs out and throws Access Denied
          await expectLater(
            () => service.trashFile('bad-scope'),
            throwsException,
          );
          expect(service.isReady, isFalse);
        },
        createHttpClient: (_) => FakeHttpClient((method, uri, body) {
          if (method == 'PATCH' && uri.path.endsWith('/bad-scope')) {
            return _jsonResp(
              {
                'error': {
                  'code': 403,
                  'message': 'Insufficient Authentication Scopes',
                },
              },
              statusCode: 403,
            );
          }
          callNum++;
          if (callNum == 1) {
            return _jsonResp(
              {'error': {'code': 401, 'message': 'invalid_token'}},
              statusCode: 401,
            );
          }
          return _jsonResp({});
        }),
      );
    });
  });

  group('OneDriveService coverage', () {
    const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    final store = <String, String>{};

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      store.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        final args = call.arguments as Map?;
        final key = args?['key'] as String?;
        switch (call.method) {
          case 'read':
            return key != null ? store[key] : null;
          case 'write':
            if (key != null && args?['value'] != null) {
              store[key] = args!['value'] as String;
            }
            return null;
          case 'delete':
            if (key != null) store.remove(key);
            return null;
          default:
            return null;
        }
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('isLoggedIn, logout, and missing ONEDRIVE_CLIENT_ID guard', () async {
      final od = OneDriveService();
      expect(OneDriveService.encodePathSegment('a b/c'), 'a%20b%2Fc');

      // No stored credentials
      expect(await od.isLoggedIn(), isFalse);

      // Valid non-expired credentials in secure storage
      final validCreds = oauth2.Credentials(
        'access-tok',
        refreshToken: 'refresh-tok',
        tokenEndpoint: Uri.parse('https://login.microsoftonline.com/token'),
        expiration: DateTime.now().add(const Duration(hours: 1)),
      );
      store['onedrive_credentials'] = validCreds.toJson();
      expect(await od.isLoggedIn(), isTrue);

      // logout clears credentials
      await od.logout();
      expect(store.containsKey('onedrive_credentials'), isFalse);
      expect(await od.isLoggedIn(), isFalse);

      // authenticate & API methods fail cleanly when ONEDRIVE_CLIENT_ID is unset
      await expectLater(() => od.authenticate(), throwsException);
      await expectLater(() => od.getDirectoryContents('root'), throwsException);
      await expectLater(() => od.getStorageSpace(), throwsException);
    });
  });
}
