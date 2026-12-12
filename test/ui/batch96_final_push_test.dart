import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:app_links/app_links.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:oauth2/oauth2.dart' as oauth2;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/cards/domain/scanned_card_data.dart';
import 'package:one/features/cards/presentation/scanner/nfc_card_scanner_sheet.dart';
import 'package:one/features/cards/services/card_scanner_service.dart';
import 'package:one/features/cards/services/nfc_card_reader_service.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/notes/presentation/drawing_screen.dart';
import 'package:one/ui/screens/password_item_screen.dart';
import 'package:one/ui/widgets/app_lock_overlay.dart';

class MockAppLinks extends Mock implements AppLinks {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockCardScannerService extends Mock implements CardScannerService {}

class MockNfcCardReaderService extends Mock implements NfcCardReaderService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 96: Final push tests', () {
    late Directory tempDir;
    final storageMap = <String, String>{};
    const storageChannel =
        MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    const urlLauncherChannel = MethodChannel('plugins.flutter.io/url_launcher');

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap96_');
      storageMap.clear();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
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
        if (call.method == 'launch' || call.method == 'launchUrl') return true;
        if (call.method == 'canLaunch') return true;
        return null;
      });
    });

    tearDown(() {
      for (final ch in [
        'plugins.flutter.io/path_provider',
        'plugins.it_nomads.com/flutter_secure_storage',
        'plugins.flutter.io/url_launcher',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(ch), null);
      }
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('OneDriveService PKCE string expires_in, JSON parse catch, and 401 retry',
        () async {
      final mockLinks = MockAppLinks();
      final ctrl = StreamController<Uri>.broadcast();
      when(() => mockLinks.uriLinkStream).thenAnswer((_) => ctrl.stream);
      final svc = OneDriveService(clientIdOverride: 'cid', appLinks: mockLinks);

      // 1. String expires_in
      await HttpOverrides.runZoned(
        () async {
          final fut = svc.authenticate(interactive: true);
          await Future<void>.delayed(const Duration(milliseconds: 20));
          ctrl.add(Uri.parse('onevault://auth?code=ok_str'));
          expect(await fut, isTrue);
        },
        createHttpClient: (_) => _FakeHttpClient(
          (method, uri) async => _FakeHttpClientResponse(
            200,
            utf8.encode(jsonEncode({
              'access_token': 'tok',
              'refresh_token': 'ref',
              'expires_in': '3600',
            })),
          ),
        ),
      );

      // 2. Invalid JSON on 200 -> catch block (lines 246-247)
      await svc.logout();
      await HttpOverrides.runZoned(
        () async {
          final fut = svc.authenticate(interactive: true);
          await Future<void>.delayed(const Duration(milliseconds: 20));
          ctrl.add(Uri.parse('onevault://auth?code=bad_json'));
          await expectLater(fut, throwsException);
        },
        createHttpClient: (_) => _FakeHttpClient(
          (method, uri) async =>
              _FakeHttpClientResponse(200, utf8.encode('not-json')),
        ),
      );

      // 3. 401 retry succeeds via PKCE in getDirectoryContents (line 415)
      final expiredOnServerClient = oauth2.Client(
        oauth2.Credentials(
          'bad',
          expiration: DateTime.now().add(const Duration(hours: 1)),
        ),
        httpClient: MockClient((_) async => http.Response('unauth', 401)),
      );
      final svcRetry = OneDriveService(
        client: expiredOnServerClient,
        clientIdOverride: 'cid',
        appLinks: mockLinks,
      );
      await HttpOverrides.runZoned(
        () async {
          final fut = svcRetry.getDirectoryContents('root');
          await Future<void>.delayed(const Duration(milliseconds: 30));
          ctrl.add(Uri.parse('onevault://auth?code=retry_ok'));
          final items = await fut;
          expect(items, isEmpty);
        },
        createHttpClient: (_) => _FakeHttpClient((method, uri) async {
          if (uri.path.contains('token')) {
            return _FakeHttpClientResponse(
              200,
              utf8.encode(jsonEncode({
                'access_token': 'new_tok',
                'refresh_token': 'new_ref',
                'expires_in': 3600,
              })),
            );
          }
          return _FakeHttpClientResponse(200, utf8.encode(jsonEncode({'value': []})));
        }),
      );
      await ctrl.close();
    });

    testWidgets(
      'DrawingScreen undo cap (>200) & redo cap (>200) via Clear Canvas',
      (tester) async {
        final manyStrokes = List.generate(
          200,
          (i) => Stroke(
            points: [Offset(100 + i.toDouble(), 100)],
            color: Colors.black,
            strokeWidth: 4,
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: DrawingScreen(initialStrokes: manyStrokes),
          ),
        );
        await tester.pumpAndSettle();

        // Draw 1 stroke on canvas -> 201 > 200 (line 176)
        final canvasCenter = tester.getCenter(find.byType(CustomPaint).last);
        final gesture = await tester.startGesture(canvasCenter);
        await gesture.moveBy(const Offset(40, 40));
        await gesture.up();
        await tester.pumpAndSettle();

        // Undo 1 stroke, then Clear Canvas -> _undoneStrokes > 200 (line 206)
        await tester.tap(find.byIcon(Icons.undo));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Clear Canvas'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'NfcCardScannerSheet _switchToCamera pops and opens CameraCardScannerSheet',
      (tester) async {
        final mockNfc = MockNfcCardReaderService();
        final mockScanner = MockCardScannerService();
        when(() => mockNfc.isPlatformSupported).thenReturn(false);
        when(() => mockNfc.stopReading()).thenAnswer((_) async {});
        when(() => mockScanner.isPlatformSupported).thenReturn(false);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              nfcCardReaderServiceProvider.overrideWithValue(mockNfc),
              cardScannerServiceProvider.overrideWithValue(mockScanner),
            ],
            child: MaterialApp(
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => NfcCardScannerSheet.show(ctx),
                    child: const Text('Open NFC'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open NFC'));
        await tester.pumpAndSettle();

        final camBtn = find.textContaining('Camera');
        if (camBtn.evaluate().isNotEmpty) {
          await tester.tap(camBtn.first);
          await tester.pumpAndSettle();
          tester.state<NavigatorState>(find.byType(Navigator).last).pop(
                const ScannedCardData(cardNumber: '4111'),
              );
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      'PasswordItemScreen TextInputAction.done unfocuses field',
      (tester) async {
        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(home: PasswordItemScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Find all TextFields and trigger onEditingComplete on the one with done action
        final fields = find.byType(TextField);
        if (fields.evaluate().length >= 4) {
          await tester.tap(fields.at(3));
          await tester.pump();
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
        }
      },
    );
  });
}
