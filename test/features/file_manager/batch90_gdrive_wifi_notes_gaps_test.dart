import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:http/io_client.dart';
import 'package:one/features/file_manager/services/tls_certificate_helper.dart';
import 'package:one/features/file_manager/services/wifi_transfer_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context);
}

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

class FakeCrashReportingService extends Fake
    implements CrashReportingService {
  @override
  Future<void> logMessage(String message) async {}

  @override
  Future<void> recordError(
    dynamic exception,
    StackTrace? stack, {
    String? reason,
    bool fatal = false,
  }) async {}
}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockNotesRepository extends Mock implements NotesRepository {}

class _TestGoogleSignInPlatform extends GoogleSignInPlatform {
  final _ctrl = StreamController<AuthenticationEvent>.broadcast();

  @override
  Stream<AuthenticationEvent>? get authenticationEvents => _ctrl.stream;

  @override
  Future<void> init(InitParameters params) async {}

  @override
  Future<AuthenticationResults?> attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) async =>
      null;

  @override
  bool supportsAuthenticate() => true;

  @override
  bool authorizationRequiresUserInteraction() => false;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async =>
      const AuthenticationResults(
        user: GoogleSignInUserData(
          id: 'u1',
          email: 'u@example.com',
          displayName: 'User',
        ),
        authenticationTokens: AuthenticationTokenData(idToken: 'id'),
      );

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async =>
      const ClientAuthorizationTokenData(accessToken: 'tok-fresh');

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async =>
      null;

  @override
  Future<void> disconnect(DisconnectParams params) async {}

  @override
  Future<void> signOut(SignOutParams params) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 90: WifiTransfer, GDrive, and NoteEditor gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap90_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (call) async => null,
      );
    });

    tearDown(() {
      for (final ch in [
        'plugins.flutter.io/path_provider',
        'plugins.it_nomads.com/flutter_secure_storage',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(ch), null);
      }
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      'WifiTransferService restarts server, creates missing root, and reads form path field',
      () async {
        await HttpOverrides.runZoned(() async {
          final wifi = WifiTransferService();
          final missingRoot = p.join(tempDir.path, 'new_root');
          final bundle = await TlsCertificateHelper.createSelfSignedContext(
            ipAddresses: ['127.0.0.1'],
          );
          await wifi.startServer(
            missingRoot,
            securityContext: bundle.securityContext,
          );
          expect(Directory(missingRoot).existsSync(), isTrue);

          // Calling startServer again triggers stopServer()
          await wifi.startServer(
            missingRoot,
            securityContext: bundle.securityContext,
          );
          final port = wifi.serverPort;

          final rawClient = HttpClient()..badCertificateCallback = (_, _, _) => true;
          final client = IOClient(rawClient);
          try {
            final baseUrl = 'https://127.0.0.1:$port';
            final pairRes = await client.get(Uri.parse('$baseUrl/'));
            final pairingId = RegExp(r"const pairingId = '([^']+)';")
                .firstMatch(pairRes.body)!
                .group(1)!;
            expect(wifi.approvePairing('one-pair:$pairingId'), isTrue);
            final statusRes = await client.get(
              Uri.parse('$baseUrl/api/pair/status?id=$pairingId'),
            );
            final cookie = statusRes.headers['set-cookie']!.split(';').first;
            final homeRes = await client.get(
              Uri.parse('$baseUrl/'),
              headers: {'cookie': cookie},
            );
            final csrfToken = RegExp(r"const csrfToken = '([^']+)';")
                .firstMatch(homeRes.body)!
                .group(1)!;

            final req = http.MultipartRequest(
              'POST',
              Uri.parse('$baseUrl/upload'),
            );
            req.headers['cookie'] = cookie;
            req.headers['x-csrf-token'] = csrfToken;
            req.fields['path'] = 'sub';
            req.files.add(
              http.MultipartFile.fromBytes(
                'file',
                utf8.encode('hello'),
                filename: 'hello.txt',
              ),
            );
            final streamed = await client.send(req);
            expect(streamed.statusCode, 200);
            expect(
              File(p.join(missingRoot, 'sub', 'hello.txt')).existsSync(),
              isTrue,
            );
          } finally {
            client.close();
            await wifi.stopServer();
          }
        }, createHttpClient: (_) => _RealHttpOverrides().createHttpClient(null));
      },
    );

    test(
      'GDriveService uploadFile duplicate without extension',
      () async {
        GoogleSignInPlatform.instance = _TestGoogleSignInPlatform();
        int listCalls = 0;
        final gdrive = GDriveService(
          SettingsService(),
          FakeCrashReportingService(),
        );

        await HttpOverrides.runZoned(
          () async {
            await gdrive.authenticate(interactive: true);
            final noExtFile = File(p.join(tempDir.path, 'readme'))
              ..writeAsStringSync('data');
            await gdrive.uploadFile(noExtFile, 'root', overwrite: false);
          },
          createHttpClient: (_) => _FakeHttpClient((method, uri) async {
            if (method == 'GET' && uri.path.endsWith('/files')) {
              listCalls++;
              if (listCalls <= 2) {
                return _FakeHttpClientResponse(
                  200,
                  utf8.encode(jsonEncode({
                    'files': [
                      {'id': 'existing_$listCalls', 'name': 'readme'}
                    ],
                  })),
                );
              }
              return _FakeHttpClientResponse(
                200,
                utf8.encode(jsonEncode({'files': []})),
              );
            }
            return _FakeHttpClientResponse(
              200,
              utf8.encode(jsonEncode({'id': 'new_id', 'name': 'readme (2)'})),
            );
          }),
        );
      },
    );

    testWidgets(
      'NoteEditorScreen sketch long-press share',
      (tester) async {
        final mockMedia = MockMediaStorageService();
        final mockMaster = MockMasterPasswordService();
        final mockNotesRepo = MockNotesRepository();
        when(() => mockMaster.activeKey).thenReturn(null);
        when(() => mockNotesRepo.getAllNotes()).thenAnswer((_) async => []);

        final pngBytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        );
        final sketchData = jsonEncode({
          'preview': 'data:image/png;base64,${base64Encode(pngBytes)}',
          'width': 100.0,
          'height': 100.0,
          'strokes': [],
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              mediaStorageServiceProvider.overrideWithValue(mockMedia),
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              notesRepositoryProvider.overrideWithValue(mockNotesRepo),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                FlutterQuillLocalizations.delegate,
              ],
              home: NoteEditorScreen(
                note: NoteModel(
                  id: 'n1',
                  title: 'Test',
                  content: jsonEncode([
                    {'insert': {'sketch': sketchData}},
                    {'insert': '\n'},
                  ]),
                  createdAt: DateTime(2025),
                  updatedAt: DateTime(2025),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final images = find.byType(Image);
        if (images.evaluate().isNotEmpty) {
          await tester.longPress(images.last, warnIfMissed: false);
          await tester.pumpAndSettle();
        }
      },
    );
  });
}
