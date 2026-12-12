import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';

class MockGoogleSignInPlatform extends GoogleSignInPlatform {
  final _eventsController = StreamController<AuthenticationEvent>.broadcast();

  bool authenticateCalled = false;
  bool attemptLightweightAuthenticationCalled = false;
  bool authorizeScopesCalled = false;

  @override
  Stream<AuthenticationEvent>? get authenticationEvents => _eventsController.stream;

  @override
  Future<void> init(InitParameters params) async {}

  @override
  Future<AuthenticationResults?> attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) async {
    attemptLightweightAuthenticationCalled = true;
    return null;
  }

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<AuthenticationResults> authenticate(AuthenticateParameters params) async {
    authenticateCalled = true;
    throw const GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
      description: 'Mock user cancelled',
    );
  }

  @override
  bool authorizationRequiresUserInteraction() => false;

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async {
    if (params.request.promptIfUnauthorized) {
      authorizeScopesCalled = true;
    }
    return null;
  }

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async {
    return null;
  }

  @override
  Future<void> signOut(SignOutParams params) async {}

  @override
  Future<void> disconnect(DisconnectParams params) async {}

  @override
  Future<void> clearAuthorizationToken(ClearAuthorizationTokenParams params) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('GDriveService Silent Authentication Tests', () {
    late SettingsService settingsService;
    late ConsoleCrashReporter crashReporter;
    late GDriveService gdriveService;
    late MockGoogleSignInPlatform mockPlatform;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      mockPlatform = MockGoogleSignInPlatform();
      GoogleSignInPlatform.instance = mockPlatform;

      settingsService = SettingsService();
      crashReporter = ConsoleCrashReporter();
      gdriveService = GDriveService(settingsService, crashReporter);
    });

    test('authenticate(interactive: false) returns false silently without calling authenticate() when not connected', () async {
      await settingsService.setGoogleDriveConnected(false);

      final result = await gdriveService.authenticate(interactive: false);
      expect(result, isFalse);
      expect(mockPlatform.authenticateCalled, isFalse);
      expect(mockPlatform.authorizeScopesCalled, isFalse);
      expect(await settingsService.isGoogleDriveConnected(), isFalse);
    });

    test('authenticate(interactive: false) does NOT call interactive authenticate() even when connected but silent fails', () async {
      await settingsService.setGoogleDriveConnected(true);

      final result = await gdriveService.authenticate(interactive: false);
      expect(result, isFalse);
      // Crucial: interactive authenticate() and attemptLightweightAuthentication() must NOT be triggered when interactive is false
      expect(mockPlatform.attemptLightweightAuthenticationCalled, isFalse);
      expect(mockPlatform.authenticateCalled, isFalse);
      expect(mockPlatform.authorizeScopesCalled, isFalse);
      // Connection flag should NOT be wiped on transient/silent failure
      expect(await settingsService.isGoogleDriveConnected(), isTrue);
    });

    test('isLoggedIn() returns true silently without calling attemptLightweightAuthentication when connected and authorized', () async {
      await settingsService.setGoogleDriveConnected(true);
      final authPlatform = _TokenRefreshMockGoogleSignInPlatform();
      GoogleSignInPlatform.instance = authPlatform;

      final loggedIn = await gdriveService.isLoggedIn();
      expect(loggedIn, isTrue);
      expect(authPlatform.attemptLightweightAuthenticationCalled, isFalse);
      expect(authPlatform.authenticateCalled, isFalse);
    });

    test('isLoggedIn() returns false without calling logout() when not connected', () async {
      await settingsService.setGoogleDriveConnected(false);

      final loggedIn = await gdriveService.isLoggedIn();
      expect(loggedIn, isFalse);
      expect(await settingsService.isGoogleDriveConnected(), isFalse);
    });

    test('getFileMetadata with interactive: false throws NotConnectedException without interactive popup', () async {
      await settingsService.setGoogleDriveConnected(false);

      expect(
        () => gdriveService.getFileMetadata('test.enc', 'appDataFolder', interactive: false),
        throwsA(isA<NotConnectedException>()),
      );
      expect(mockPlatform.authenticateCalled, isFalse);
      expect(await settingsService.isGoogleDriveConnected(), isFalse);
    });

    test('getDirectoryContents with interactive: false throws NotConnectedException without interactive popup', () async {
      await settingsService.setGoogleDriveConnected(false);

      expect(
        () => gdriveService.getDirectoryContents('root', interactive: false),
        throwsA(isA<NotConnectedException>()),
      );
      expect(mockPlatform.authenticateCalled, isFalse);
      expect(await settingsService.isGoogleDriveConnected(), isFalse);
    });

    test('getStorageSpace with interactive: false throws NotConnectedException without interactive popup', () async {
      await settingsService.setGoogleDriveConnected(false);

      expect(
        () => gdriveService.getStorageSpace(interactive: false),
        throwsA(isA<NotConnectedException>()),
      );
      expect(mockPlatform.authenticateCalled, isFalse);
      expect(await settingsService.isGoogleDriveConnected(), isFalse);
    });

    test('authenticate(interactive: true) returns false cleanly when user cancels sign-in flow', () async {
      final result = await gdriveService.authenticate(interactive: true);
      expect(result, isFalse);
      expect(mockPlatform.authenticateCalled, isTrue);
    });
  });

  group('GDriveService Token Refresh & Invalid Token Recovery Tests', () {
    test('isTokenExpiredError detects AccessDeniedException invalid_token and excludes insufficient_scopes', () {
      expect(
        GDriveService.isTokenExpiredError(
          'AccessDeniedException: Access was denied (www-authenticate header was: Bearer realm="https://accounts.google.com/", error="invalid_token").',
        ),
        isTrue,
      );
      expect(GDriveService.isTokenExpiredError('DetailedApiRequestError(status: 401)'), isTrue);
      expect(GDriveService.isTokenExpiredError('invalid_grant'), isTrue);
      expect(
        GDriveService.isTokenExpiredError('insufficient authentication scopes'),
        isFalse,
      );
      expect(
        GDriveService.isTokenExpiredError('SocketException: Failed host lookup'),
        isFalse,
      );
    });

    test('getFileMetadata clears stale token, refreshes auth, and retries on invalid_token', () async {
      SharedPreferences.setMockInitialValues({'gdrive_connected': true});
      final authPlatform = _TokenRefreshMockGoogleSignInPlatform();
      GoogleSignInPlatform.instance = authPlatform;

      final settingsService = SettingsService();
      final crashReporter = ConsoleCrashReporter();
      final gdriveService = GDriveService(settingsService, crashReporter);

      int httpCallCount = 0;
      final mockHttpClient = MockClient((request) async {
        httpCallCount++;
        final authHeader = request.headers['Authorization'];
        if (authHeader == 'Bearer stale_token') {
          return http.Response(
            '{"error":{"code":401,"message":"Invalid Credentials"}}',
            401,
            headers: {
              'www-authenticate':
                  'Bearer realm="https://accounts.google.com/", error="invalid_token"',
            },
          );
        }
        if (authHeader == 'Bearer fresh_token') {
          return http.Response(
            jsonEncode({
              'files': [
                {
                  'id': 'file_123',
                  'modifiedTime': '2026-11-25T12:00:00.000Z',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('Unexpected auth header: $authHeader', 500);
      });

      final metadata = await http.runWithClient(
        () => gdriveService.getFileMetadata(
          'vault_backup.enc',
          'appDataFolder',
          interactive: true,
        ),
        () => mockHttpClient,
      );

      expect(metadata, isNotNull);
      expect(metadata!['id'], equals('file_123'));
      expect(httpCallCount, equals(2));
      expect(authPlatform.clearedTokens, contains('stale_token'));
      expect(await settingsService.isGoogleDriveConnected(), isTrue);
    });

    test('getDirectoryContents clears stale token, refreshes auth, and retries on invalid_token', () async {
      SharedPreferences.setMockInitialValues({'gdrive_connected': true});
      final authPlatform = _TokenRefreshMockGoogleSignInPlatform();
      GoogleSignInPlatform.instance = authPlatform;

      final settingsService = SettingsService();
      final crashReporter = ConsoleCrashReporter();
      final gdriveService = GDriveService(settingsService, crashReporter);

      int httpCallCount = 0;
      final mockHttpClient = MockClient((request) async {
        httpCallCount++;
        final authHeader = request.headers['Authorization'];
        if (authHeader == 'Bearer stale_token') {
          return http.Response(
            '{"error":{"code":401,"message":"Invalid Credentials"}}',
            401,
            headers: {
              'www-authenticate':
                  'Bearer realm="https://accounts.google.com/", error="invalid_token"',
            },
          );
        }
        return http.Response(
          jsonEncode({
            'files': [
              {
                'id': 'doc_1',
                'name': 'notes.txt',
                'mimeType': 'text/plain',
                'size': '42',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final items = await http.runWithClient(
        () => gdriveService.getDirectoryContents('root', interactive: true),
        () => mockHttpClient,
      );

      expect(items, hasLength(1));
      expect(items.first.id, equals('doc_1'));
      expect(items.first.name, equals('notes.txt'));
      expect(httpCallCount, equals(2));
      expect(authPlatform.clearedTokens, contains('stale_token'));
      expect(await settingsService.isGoogleDriveConnected(), isTrue);
    });
  });
}

class _TokenRefreshMockGoogleSignInPlatform extends GoogleSignInPlatform {
  final _eventsController = StreamController<AuthenticationEvent>.broadcast();
  final List<String> clearedTokens = [];
  bool attemptLightweightAuthenticationCalled = false;
  bool authenticateCalled = false;
  String _currentToken = 'stale_token';

  @override
  Stream<AuthenticationEvent>? get authenticationEvents =>
      _eventsController.stream;

  @override
  Future<void> init(InitParameters params) async {}

  @override
  Future<AuthenticationResults?> attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) async {
    attemptLightweightAuthenticationCalled = true;
    return AuthenticationResults(
      user: const GoogleSignInUserData(
        email: 'user@example.com',
        id: 'user_123',
        displayName: 'Test User',
      ),
      authenticationTokens: const AuthenticationTokenData(
        idToken: 'mock_id_token',
      ),
    );
  }

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async {
    authenticateCalled = true;
    return (await attemptLightweightAuthentication(
      const AttemptLightweightAuthenticationParameters(),
    ))!;
  }

  @override
  bool authorizationRequiresUserInteraction() => false;

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async {
    return ClientAuthorizationTokenData(accessToken: _currentToken);
  }

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async {
    return null;
  }

  @override
  Future<void> signOut(SignOutParams params) async {}

  @override
  Future<void> disconnect(DisconnectParams params) async {}

  @override
  Future<void> clearAuthorizationToken(
    ClearAuthorizationTokenParams params,
  ) async {
    clearedTokens.add(params.accessToken);
    _currentToken = 'fresh_token';
  }
}
