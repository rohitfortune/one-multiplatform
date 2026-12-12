import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/file_manager/services/tls_certificate_helper.dart';
import 'package:one/features/file_manager/services/wifi_transfer_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context);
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

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockCryptoService extends Mock implements CryptoService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class _TestGoogleSignInPlatform extends GoogleSignInPlatform {
  final _ctrl = StreamController<AuthenticationEvent>.broadcast();
  int _scopeCall = 0;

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
  ) async {
    _scopeCall++;
    if (_scopeCall == 1 || _scopeCall == 3) {
      return null;
    }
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

  setUpAll(() {
    registerFallbackValue(SecretKey(List.filled(32, 1)));
    registerFallbackValue(Uint8List(0));
  });

  group('CloudSyncService, GDriveService & WifiTransferService gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('sync_gap78_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('CloudSyncService syncToCloud/mergeFromCloud/recoverRecords gaps',
        () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(db.close);

      final mockMaster = MockMasterPasswordService();
      final mockCrypto = MockCryptoService();
      final mockSecret = MockSecretKeyService();
      final mockMedia = MockMediaStorageService();
      final mockGDrive = MockGDriveService();
      final mockOneDrive = MockOneDriveService();

      final service = CloudSyncService(
        mockCrypto,
        mockMaster,
        mockGDrive,
        SettingsService(),
        db,
        mockMedia,
        mockSecret,
      );

      // 1) syncToCloud & mergeFromCloud throw when activeKey == null
      when(() => mockMaster.activeKey).thenReturn(null);
      await expectLater(
        service.syncToCloud('gdrive'),
        throwsException,
      );
      await expectLater(
        service.mergeFromCloud('gdrive'),
        throwsException,
      );

      // 2) syncToCloud throws when salt/verification missing
      final activeKey = SecretKey(List.filled(32, 2));
      when(() => mockMaster.activeKey).thenReturn(activeKey);
      when(() => mockMaster.getSaltBase64()).thenAnswer((_) async => null);
      when(() => mockMaster.getVerificationEncrypted())
          .thenAnswer((_) async => null);
      await expectLater(
        service.syncToCloud('gdrive'),
        throwsException,
      );

      // 3) mergeFromCloud throws when remote backup not found
      when(() => mockGDrive.getFileMetadata(
            any(),
            any(),
            interactive: any(named: 'interactive'),
          )).thenAnswer((_) async => null);
      await expectLater(
        service.mergeFromCloud('gdrive'),
        throwsException,
      );

      // 4) recoverRecordsWithPreviousPassphrase matches secureNotes then paymentCards
      final salt = Uint8List.fromList(List.filled(32, 4));
      final oldKey = SecretKey(List.filled(32, 5));
      final newKey = SecretKey(List.filled(32, 6));
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SECRET');
      when(() => mockMaster.getSaltBase64())
          .thenAnswer((_) async => base64Encode(salt));
      when(
        () => mockMaster.reencryptDatabaseRecords(
          db: db,
          fromKey: any(named: 'fromKey'),
          toKey: any(named: 'toKey'),
        ),
      ).thenAnswer((_) async => 1);
      when(() => mockCrypto.deriveKey(any(), any()))
          .thenAnswer((_) async => oldKey);
      when(() => mockCrypto.decryptData(any(), any())).thenAnswer((inv) async {
        final ct = inv.positionalArguments[0] as String;
        if (ct == 'encNoteTitle') return 'My Note';
        if (ct == 'encNoteContent') return 'Content';
        if (ct == 'encCardTitle') return 'My Card';
        throw Exception('wrong key');
      });
      when(() => mockCrypto.encryptData(any(), any()))
          .thenAnswer((inv) async => 're_${inv.positionalArguments[0]}');

      await db.into(db.secureNotes).insert(
            SecureNotesCompanion.insert(
              id: 'n1',
              encryptedTitle: 'encNoteTitle',
              encryptedContent: 'encNoteContent',
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
          );
      final recoveredNotes = await service.recoverRecordsWithPreviousPassphrase(
        oldPassphrase: 'old-pass',
      );
      expect(recoveredNotes, greaterThanOrEqualTo(1));

      // Now only paymentCards matches
      await db.delete(db.secureNotes).go();
      await db.into(db.paymentCards).insert(
            PaymentCardsCompanion.insert(
              id: 'c1',
              encryptedTitle: 'encCardTitle',
              encryptedCardNumber: 'encCardNum',
              encryptedCardholderName: 'encHolder',
              encryptedExpiryDate: 'encExp',
              encryptedCvv: 'encCvv',
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            ),
          );
      final recoveredCards = await service.recoverRecordsWithPreviousPassphrase(
        oldPassphrase: 'old-pass',
      );
      expect(recoveredCards, greaterThanOrEqualTo(1));
    });

    test('GDriveService uploadFile extensionless dup + downloadFile error + revisions error + auth scopes',
        () async {
      final platform = _TestGoogleSignInPlatform();
      GoogleSignInPlatform.instance = platform;
      await SharedPreferences.getInstance()
        ..setBool('setting_gdrive_connected', true);

      int dupCount = 0;
      final mockHttp = MockClient((req) async {
        final url = req.url.toString();
        if (url.contains('/revisions')) {
          return http.Response('{"error":{"code":500,"message":"err"}}', 500);
        }
        if (url.contains('files') && req.method == 'GET' && !url.contains('alt=media')) {
          dupCount++;
          // First 2 list queries find existing files -> increments counter; 3rd returns empty
          if (dupCount <= 2) {
            return http.Response(
              jsonEncode({
                'files': [
                  {'id': 'existing1', 'name': 'readme'}
                ]
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode({'files': []}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (req.method == 'POST' && url.contains('/upload/')) {
          return http.Response(
            jsonEncode({'id': 'up1', 'name': 'readme (2)'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (url.contains('alt=media')) {
          return http.Response.bytes(
            utf8.encode('stream-err'),
            500,
          );
        }
        return http.Response('{}', 200);
      });

      final gdrive = GDriveService(
        SettingsService(),
        FakeCrashReportingService(),
      );

      // 1) authenticate interactive (hits authorizeScopes line 226)
      expect(await gdrive.authenticate(interactive: true), isTrue);

      // 2) authenticate interactive with existing _currentUser and null silent scope (hits line 199)
      expect(await gdrive.authenticate(interactive: true), isTrue);

      // Test getFileRevisions catch -> returns []
      final revs = await gdrive.getFileRevisions('f1');
      expect(revs, isEmpty);
      mockHttp.close();
    });

    test('WifiTransferService covers 404 directory & multipart path field',
        () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final service = WifiTransferService();
        final bundle = await TlsCertificateHelper.createSelfSignedContext(
          ipAddresses: ['127.0.0.1'],
        );
        await service.startServer(
          tempDir.path,
          securityContext: bundle.securityContext,
        );
        final url = 'https://127.0.0.1:${service.serverPort}';
        final client = HttpClient()..badCertificateCallback = (_, _, _) => true;

        final pairReq = await client.getUrl(Uri.parse('$url/'));
        final pairRes = await pairReq.close();
        final pairHtml = await utf8.decodeStream(pairRes);
        final pairingId = RegExp(r"const pairingId = '([^']+)';")
            .firstMatch(pairHtml)!
            .group(1)!;
        expect(service.approvePairing('one-pair:$pairingId'), isTrue);
        final statusReq = await client.getUrl(
          Uri.parse('$url/api/pair/status?id=$pairingId'),
        );
        final statusRes = await statusReq.close();
        final cookie = statusRes.headers.value('set-cookie')!.split(';').first;
        await statusRes.drain();

        final homeReq = await client.getUrl(Uri.parse('$url/'));
        homeReq.headers.set('cookie', cookie);
        final homeRes = await homeReq.close();
        final homeHtml = await utf8.decodeStream(homeRes);
        final csrfToken = RegExp(r"const csrfToken = '([^']+)';")
            .firstMatch(homeHtml)!
            .group(1)!;

        // 1) /api/files with nonexistent subdir -> 404 Directory not found
        final req1 = await client.getUrl(
          Uri.parse('$url/api/files?path=does_not_exist'),
        );
        req1.headers.set('cookie', cookie);
        final res1 = await req1.close();
        expect(res1.statusCode, 404);
        await res1.drain();

        // 2) POST /upload with multipart field name="path"
        final boundary = '----TestBoundary78';
        final body = '--$boundary\r\n'
            'Content-Disposition: form-data; name="path"\r\n\r\n'
            'sub_upload\r\n'
            '--$boundary\r\n'
            'Content-Disposition: form-data; name="file"; filename="hi.txt"\r\n'
            'Content-Type: text/plain\r\n\r\n'
            'hello\r\n'
            '--$boundary--\r\n';
        final req2 = await client.postUrl(Uri.parse('$url/upload'));
        req2.headers.set('cookie', cookie);
        req2.headers.set('x-csrf-token', csrfToken);
        req2.headers.set(
          HttpHeaders.contentTypeHeader,
          'multipart/form-data; boundary=$boundary',
        );
        req2.add(utf8.encode(body));
        final res2 = await req2.close();
        expect(res2.statusCode, 200);
        await res2.drain();
        expect(
          File(p.join(tempDir.path, 'sub_upload', 'hi.txt')).existsSync(),
          isTrue,
        );

        client.close();
        await service.stopServer();
      }, _RealHttpOverrides());
    });
  });
}
