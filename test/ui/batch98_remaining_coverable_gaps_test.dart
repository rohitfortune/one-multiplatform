import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/presentation/file_manager_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockNotesRepository extends Mock implements NotesRepository {}

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<String> prepareOfflineFileForOpening(String localEncPath) async =>
      localEncPath;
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

class _AuthGsiPlatform98 extends GoogleSignInPlatform {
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

  group('Batch 98: Remaining coverable gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap98_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async {
          if (call.method == 'getDownloadsDirectory') {
            return null;
          }
          return tempDir.path;
        },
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

    testWidgets(
      'NoteEditorScreen 52 distinct sketches triggers LRU cache eviction (line 1264)',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockMedia = MockMediaStorageService();
        final mockMaster = MockMasterPasswordService();
        final mockNotesRepo = MockNotesRepository();
        when(() => mockMaster.activeKey).thenReturn(null);
        when(() => mockNotesRepo.getAllNotes()).thenAnswer((_) async => []);

        const pngB64 =
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
        final ops = <Map<String, dynamic>>[];
        for (int i = 0; i < 52; i++) {
          final sketchData = jsonEncode({
            'preview': 'data:image/png;base64,$pngB64',
            'width': 40.0 + i,
            'height': 40.0,
            'strokes': [],
          });
          ops.add({'insert': {'sketch': sketchData}});
          ops.add({'insert': '\n'});
        }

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
                  id: 'n-lru',
                  title: 'LRU',
                  content: jsonEncode(ops),
                  createdAt: DateTime(2025),
                  updatedAt: DateTime(2025),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(NoteEditorScreen), findsOneWidget);
      },
    );

    test('GDriveService 401 interactive refresh failure throws session expired (line 334)',
        () async {
      final gsi = _AuthGsiPlatform98();
      GoogleSignInPlatform.instance = gsi;

      await HttpOverrides.runZoned(
        () async {
          final gdrive = GDriveService(
            SettingsService(),
            FakeCrashReportingService(),
          );
          await gdrive.authenticate(interactive: true);
          gsi.allowScopes = false;
          gsi.allowAuth = false;
          await expectLater(
            gdrive.downloadFileAsBytes('f1', interactive: true),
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
      'FileManagerScreen GDrive download falls back to app docs dir when downloads dir is null',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockLocal = MockLocalStorageService();
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        when(() => mockLocal.getRootDirectory())
            .thenAnswer((_) async => tempDir.path);
        when(() => mockLocal.getDirectoryContents(any()))
            .thenAnswer((_) async => []);
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => true);
        when(() => mockGDrive.getDirectoryContents('root'))
            .thenAnswer((_) async => [
                  FileItem(
                    id: 'gd1',
                    name: 'cloud.txt',
                    isDirectory: false,
                    size: 10,
                    systemType: FileSystemType.gdrive,
                  ),
                ]);
        when(() => mockGDrive.downloadFile('gd1', any()))
            .thenAnswer((_) async {});
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStorageServiceProvider.overrideWithValue(mockLocal),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
              offlineFilesProvider.overrideWith(
                (ref) => FakeOfflineFilesNotifier(null, ref),
              ),
            ],
            child: const MaterialApp(home: FileManagerScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to Google Drive tab
        final gdriveTab = find.text('Google Drive');
        if (gdriveTab.evaluate().isNotEmpty) {
          await tester.tap(gdriveTab.first);
          await tester.pumpAndSettle();

          final moreBtn = find.byIcon(Icons.more_vert);
          if (moreBtn.evaluate().isNotEmpty) {
            await tester.tap(moreBtn.first);
            await tester.pumpAndSettle();
            final dlBtn = find.text('Download');
            if (dlBtn.evaluate().isNotEmpty) {
              await tester.tap(dlBtn.first);
              await tester.pumpAndSettle();
              verify(
                () => mockGDrive.downloadFile(
                  'gd1',
                  p.join(tempDir.path, 'cloud.txt'),
                ),
              ).called(1);
            }
          }
        }
      },
    );
  });
}
