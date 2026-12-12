import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/file_manager/services/tls_certificate_helper.dart';
import 'package:one/features/file_manager/services/wifi_transfer_service.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/features/sync/vault_backup_service.dart';
import 'package:one/ui/screens/settings_screen.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

class MockVaultBackupService extends Mock implements VaultBackupService {}

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WifiTransferService HTTP edge cases', () {
    late Directory tempDir;
    late WifiTransferService wifi;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('wifi64_');
      File(p.join(tempDir.path, 'B.txt')).writeAsStringSync('b');
      File(p.join(tempDir.path, 'a.txt')).writeAsStringSync('a');
      Directory(p.join(tempDir.path, 'subdir')).createSync();
      wifi = WifiTransferService();
      final bundle = await TlsCertificateHelper.createSelfSignedContext(
        ipAddresses: ['127.0.0.1'],
      );
      await wifi.startServer(
        tempDir.path,
        securityContext: bundle.securityContext,
      );
    });

    tearDown(() async {
      await wifi.stopServer();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('handles list sort, missing/dir download, and multipart upload edges',
        () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final client = HttpClient()..badCertificateCallback = (_, _, _) => true;

        final pairReq = await client.getUrl(
          Uri.parse('https://127.0.0.1:${wifi.serverPort}/'),
        );
        final pairRes = await pairReq.close();
        final pairHtml = await utf8.decodeStream(pairRes);
        final pairingId = RegExp(r"const pairingId = '([^']+)';")
            .firstMatch(pairHtml)!
            .group(1)!;
        expect(wifi.approvePairing('one-pair:$pairingId'), isTrue);
        final statusReq = await client.getUrl(
          Uri.parse('https://127.0.0.1:${wifi.serverPort}/api/pair/status?id=$pairingId'),
        );
        final statusRes = await statusReq.close();
        final cookie = statusRes.headers.value('set-cookie')!.split(';').first;
        await statusRes.drain();

        final homeReq = await client.getUrl(
          Uri.parse('https://127.0.0.1:${wifi.serverPort}/'),
        );
        homeReq.headers.set('cookie', cookie);
        final homeRes = await homeReq.close();
        final homeHtml = await utf8.decodeStream(homeRes);
        final csrfToken = RegExp(r"const csrfToken = '([^']+)';")
            .firstMatch(homeHtml)!
            .group(1)!;

      Future<(int, String)> sendReq(
        String method,
        String path, {
        List<int>? body,
        String? contentType,
      }) async {
        final req = await client.openUrl(
          method,
          Uri.parse('https://127.0.0.1:${wifi.serverPort}$path'),
        );
        req.headers.set('cookie', cookie);
        req.headers.set('x-csrf-token', csrfToken);
        if (contentType != null) {
          req.headers.set('content-type', contentType);
        }
        if (body != null) {
          req.add(body);
        }
        final res = await req.close();
        final text = await utf8.decodeStream(res);
        return (res.statusCode, text);
      }

      // 1. List files -> exercises case-insensitive sort
      final listRes = await sendReq('GET', '/api/files');
      expect(listRes.$1, 200);
      expect(listRes.$2, contains('a.txt'));

      // 2. Download without path -> 400
      final noPathRes = await sendReq('GET', '/download');
      expect(noPathRes.$1, 400);

      // 3. Download a directory -> 404 (File.exists() is false for dirs)
      final dirRes = await sendReq('GET', '/download?path=subdir');
      expect(dirRes.$1, 404);

      // 4. Upload with multipart 'path' field + valid file + '..' filename
      const boundary = '----testBoundary64';
      final multipartBody = utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="path"\r\n\r\n'
        'subdir\r\n'
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="file"; filename="u.txt"\r\n'
        'Content-Type: text/plain\r\n\r\n'
        'hello\r\n'
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="file"; filename=".."\r\n'
        'Content-Type: text/plain\r\n\r\n'
        'skip\r\n'
        '--$boundary--\r\n',
      );
      final upRes = await sendReq(
        'POST',
        '/upload',
        body: multipartBody,
        contentType: 'multipart/form-data; boundary=$boundary',
      );
      expect(upRes.$1, 200);
      expect(File(p.join(tempDir.path, 'subdir', 'u.txt')).existsSync(), true);

      // 5. Upload with traversal path -> 403
      final badPathBody = utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="file"; filename="evil.txt"\r\n\r\n'
        'x\r\n'
        '--$boundary--\r\n',
      );
      final evilRes = await sendReq(
        'POST',
        '/upload?path=../../evil',
        body: badPathBody,
        contentType: 'multipart/form-data; boundary=$boundary',
      );
      expect(evilRes.$1, 403);

      client.close(force: true);
      }, _RealHttpOverrides());
    });
  });

  group('SettingsScreen master password mismatch Overwrite Cloud', () {
    testWidgets('handles Overwrite Cloud success and error', (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({
        'setting_sync_provider': 'gdrive',
        'setting_auto_sync': true,
      });

      final mockMaster = MockMasterPasswordService();
      final mockSecret = MockSecretKeyService();
      final mockBio = MockBiometricService();
      final mockGDrive = MockGDriveService();
      final mockOneDrive = MockOneDriveService();
      final mockSync = MockCloudSyncService();
      final mockBackup = MockVaultBackupService();

      when(() => mockMaster.activePassphrase).thenReturn('pass');
      when(() => mockMaster.retrievePasswordForBiometrics())
          .thenAnswer((_) async => null);
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
      when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'K');
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => true);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(
        () => mockSync.sync(
          interactive: any(named: 'interactive'),
          onBeforeRestore: any(named: 'onBeforeRestore'),
        ),
      ).thenThrow(Exception('Master password does not match'));

      var forceCalls = 0;
      when(() => mockSync.forceBackup()).thenAnswer((_) async {
        forceCalls++;
        if (forceCalls == 2) {
          throw Exception('overwrite fail');
        }
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWith((ref) => null),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            cloudSyncServiceProvider.overrideWithValue(mockSync),
            vaultBackupServiceProvider.overrideWithValue(mockBackup),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Sync Now -> mismatch dialog -> Overwrite Cloud (success)
      await tester.ensureVisible(find.text('Sync Now'));
      await tester.tap(find.text('Sync Now'));
      await tester.pumpAndSettle();
      expect(find.text('Passphrase Mismatch'), findsOneWidget);
      await tester.tap(find.text('Overwrite Cloud'));
      await tester.pumpAndSettle();

      // Tap Sync Now again -> mismatch dialog -> Overwrite Cloud (error)
      await tester.ensureVisible(find.text('Sync Now'));
      await tester.tap(find.text('Sync Now'));
      await tester.pumpAndSettle();
      expect(find.text('Passphrase Mismatch'), findsOneWidget);
      await tester.tap(find.text('Overwrite Cloud'));
      await tester.pumpAndSettle();

      verify(() => mockSync.forceBackup()).called(2);
    });
  });
}
