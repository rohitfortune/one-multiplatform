import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/scanned_card_data.dart';
import 'package:one/features/cards/presentation/cards_list_screen.dart';
import 'package:one/features/cards/services/card_scanner_service.dart';
import 'package:one/features/cards/services/nfc_card_reader_service.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';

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

class MockCardsRepository extends Mock implements CardsRepository {}

class MockCardScannerService extends Mock implements CardScannerService {}

class MockNfcCardReaderService extends Mock implements NfcCardReaderService {}

class _AuthGsiPlatform extends GoogleSignInPlatform {
  final _ctrl = StreamController<AuthenticationEvent>.broadcast();
  bool allowAuth = true;
  bool allowScopes = true;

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
  ) async {
    if (!allowAuth) {
      throw const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
      );
    }
    return const AuthenticationResults(
      user: GoogleSignInUserData(
        id: 'u1',
        email: 'u@example.com',
        displayName: 'User',
      ),
      authenticationTokens: AuthenticationTokenData(idToken: 'id'),
    );
  }

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async {
    if (!allowScopes) return null;
    return const ClientAuthorizationTokenData(accessToken: 'tok-fresh');
  }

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

  group('Batch 95: GDrive & CardsListScreen gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap95_');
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

    test('GDriveService copyItems nested folder & 401 retry/expired paths',
        () async {
      final gsi = _AuthGsiPlatform();
      GoogleSignInPlatform.instance = gsi;
      final gdrive = GDriveService(
        SettingsService(),
        FakeCrashReportingService(),
      );

      // 1. copyItems on a folder with a nested subfolder
      await HttpOverrides.runZoned(
        () async {
          await gdrive.authenticate(interactive: true);
          await gdrive.copyItems(['folder_1'], 'dest_parent');
        },
        createHttpClient: (_) => _FakeHttpClient((method, uri) async {
          if (method == 'GET' && uri.path.endsWith('/files/folder_1')) {
            return _FakeHttpClientResponse(
              200,
              utf8.encode(jsonEncode({
                'id': 'folder_1',
                'name': 'RootFolder',
                'mimeType': 'application/vnd.google-apps.folder',
              })),
            );
          }
          if (method == 'POST' && uri.path.endsWith('/files')) {
            return _FakeHttpClientResponse(
              200,
              utf8.encode(jsonEncode({'id': 'new_folder', 'name': 'Copy'})),
            );
          }
          if (method == 'GET' && uri.path.endsWith('/files')) {
            final q = uri.queryParameters['q'] ?? '';
            if (q.contains("'folder_1'")) {
              return _FakeHttpClientResponse(
                200,
                utf8.encode(jsonEncode({
                  'files': [
                    {
                      'id': 'sub_1',
                      'name': 'SubFolder',
                      'mimeType': 'application/vnd.google-apps.folder',
                    }
                  ],
                })),
              );
            }
            return _FakeHttpClientResponse(
              200,
              utf8.encode(jsonEncode({'files': []})),
            );
          }
          return _FakeHttpClientResponse(200, utf8.encode('{}'));
        }),
      );

      // 2. 401 error -> refresh fails (!interactive -> NotConnectedException, interactive -> Exception)
      await HttpOverrides.runZoned(
        () async {
          final gdrive2 = GDriveService(
            SettingsService(),
            FakeCrashReportingService(),
          );
          await gdrive2.authenticate(interactive: true);
          gsi.allowScopes = false;
          gsi.allowAuth = false;
          await expectLater(
            gdrive2.downloadFileAsBytes('f1', interactive: false),
            throwsA(isA<NotConnectedException>()),
          );

          gsi.allowAuth = true;
          gsi.allowScopes = true;
          await gdrive2.authenticate(interactive: true);
          await expectLater(
            gdrive2.downloadFileAsBytes('f1', interactive: true),
            throwsException,
          );
        },
        createHttpClient: (_) => _FakeHttpClient(
          (method, uri) async => _FakeHttpClientResponse(
            401,
            utf8.encode(jsonEncode({
              'error': {'code': 401, 'message': 'Invalid Credentials'},
            })),
          ),
        ),
      );
    });

    testWidgets(
      'CardsListScreen camera & NFC scan pop non-null ScannedCardData -> pushes card-editor',
      (tester) async {
        final mockRepo = MockCardsRepository();
        when(() => mockRepo.getAllCards()).thenAnswer((_) async => []);
        final mockScanner = MockCardScannerService();
        when(() => mockScanner.isPlatformSupported).thenReturn(false);
        final mockNfc = MockNfcCardReaderService();
        when(() => mockNfc.isPlatformSupported).thenReturn(false);
        when(() => mockNfc.stopReading()).thenAnswer((_) async {});

        final pushed = <String>[];
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, __) => const Scaffold(body: CardsListScreen()),
            ),
            GoRoute(
              path: '/card-editor',
              builder: (_, __) {
                pushed.add('editor');
                return const Scaffold(body: Text('Card Editor'));
              },
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cardsRepositoryProvider.overrideWithValue(mockRepo),
              cardScannerServiceProvider.overrideWithValue(mockScanner),
              nfcCardReaderServiceProvider.overrideWithValue(mockNfc),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        // Camera scan
        await tester.tap(find.byTooltip('Scan Card with Camera'));
        await tester.pumpAndSettle();
        tester.state<NavigatorState>(find.byType(Navigator).last).pop(
              const ScannedCardData(cardNumber: '4111111111111111'),
            );
        await tester.pumpAndSettle();
        router.pop();
        await tester.pumpAndSettle();

        // NFC scan
        await tester.tap(find.byTooltip('Tap Card via NFC'));
        await tester.pumpAndSettle();
        tester.state<NavigatorState>(find.byType(Navigator).last).pop(
              const ScannedCardData(cardNumber: '5500000000000004'),
            );
        await tester.pumpAndSettle();
        expect(pushed.length, 2);
      },
    );
  });
}
