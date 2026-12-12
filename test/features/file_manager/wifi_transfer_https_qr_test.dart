import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:one/features/file_manager/services/tls_certificate_helper.dart';
import 'package:one/features/file_manager/services/wifi_transfer_service.dart';
import 'package:path/path.dart' as p;

Future<({String cookie, String csrfToken})> _pairAndAuthenticate(
  HttpClient client,
  WifiTransferService service,
) async {
  final port = service.serverPort;

  // 1. Unauthenticated GET / -> QR pairing page
  final pairPageReq = await client.getUrl(Uri.parse('https://127.0.0.1:$port/'));
  final pairPageRes = await pairPageReq.close();
  expect(pairPageRes.statusCode, 200);
  final pairHtml = await utf8.decodeStream(pairPageRes);
  final match = RegExp(r"const pairingId = '([^']+)';").firstMatch(pairHtml);
  expect(match, isNotNull);
  final pairingId = match!.group(1)!;
  expect(pairHtml, contains('<svg'));

  // 2. Approve pairing in-app
  final pending = service.getPendingPairing('one-pair:$pairingId');
  expect(pending, isNotNull);
  expect(pending!.clientIp, '127.0.0.1');
  expect(service.approvePairing('one-pair:$pairingId'), isTrue);

  // 3. Poll /api/pair/status -> receives HttpOnly; Secure; SameSite=Strict cookie
  final statusReq = await client.getUrl(
    Uri.parse('https://127.0.0.1:$port/api/pair/status?id=$pairingId'),
  );
  final statusRes = await statusReq.close();
  expect(statusRes.statusCode, 200);
  final setCookie = statusRes.headers.value('set-cookie');
  expect(setCookie, isNotNull);
  expect(setCookie, contains('HttpOnly'));
  expect(setCookie, contains('Secure'));
  expect(setCookie, contains('SameSite=Strict'));
  await statusRes.drain();

  final cookiePair = setCookie!.split(';').first;

  // 4. Fetch authenticated / to extract CSRF token
  final homeReq = await client.getUrl(Uri.parse('https://127.0.0.1:$port/'));
  homeReq.headers.set('cookie', cookiePair);
  final homeRes = await homeReq.close();
  expect(homeRes.statusCode, 200);
  final homeHtml = await utf8.decodeStream(homeRes);
  final csrfMatch = RegExp(r"const csrfToken = '([^']+)';").firstMatch(homeHtml);
  expect(csrfMatch, isNotNull);

  return (cookie: cookiePair, csrfToken: csrfMatch!.group(1)!);
}

void main() {
  late Directory rootDir;
  late WifiTransferService service;
  late HttpClient client;
  HttpOverrides? prevOverrides;

  setUp(() async {
    prevOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    rootDir = await Directory.systemTemp.createTemp('wifi_https_qr_');
    await File(p.join(rootDir.path, 'hello.txt')).writeAsString('world');
    await File(p.join(rootDir.path, 'secret.sqlite')).writeAsString('blocked');
    service = WifiTransferService();
    final bundle = await TlsCertificateHelper.createSelfSignedContext(
      ipAddresses: ['127.0.0.1'],
    );
    expect(
      bundle.sha256Fingerprint,
      matches(RegExp(r'^([0-9A-F]{2}:){31}[0-9A-F]{2}$')),
    );
    await service.startServer(
      rootDir.path,
      securityContext: bundle.securityContext,
    );
    client = HttpClient()..badCertificateCallback = (_, _, _) => true;
  });

  tearDown(() async {
    client.close(force: true);
    await service.stopServer();
    HttpOverrides.global = prevOverrides;
    if (await rootDir.exists()) {
      await rootDir.delete(recursive: true);
    }
  });

  test('enforces HTTPS + QR pairing, CSRF on upload, auto-rename, symlink block, and session revoke', () async {
      final port = service.serverPort;

      // Unauthenticated API calls return 401
      final unauthReq = await client.getUrl(
        Uri.parse('https://127.0.0.1:$port/api/files'),
      );
      final unauthRes = await unauthReq.close();
      expect(unauthRes.statusCode, 401);
      await unauthRes.drain();

      // Pair and authenticate
      final auth = await _pairAndAuthenticate(client, service);
      expect(service.activeSessions.length, 1);

      // List files excludes .sqlite
      final listReq = await client.getUrl(
        Uri.parse('https://127.0.0.1:$port/api/files'),
      );
      listReq.headers.set('cookie', auth.cookie);
      final listRes = await listReq.close();
      expect(listRes.statusCode, 200);
      final listJson = jsonDecode(await utf8.decodeStream(listRes)) as List;
      expect(listJson.any((e) => e['name'] == 'hello.txt'), isTrue);
      expect(listJson.any((e) => e['name'] == 'secret.sqlite'), isFalse);

      // Upload without X-CSRF-Token is rejected with 403
      const boundary = '----TestBoundaryQr';
      final body = '--$boundary\r\n'
          'Content-Disposition: form-data; name="file"; filename="hello.txt"\r\n'
          'Content-Type: text/plain\r\n\r\n'
          'new content\r\n'
          '--$boundary--\r\n';
      final noCsrfReq = await client.postUrl(
        Uri.parse('https://127.0.0.1:$port/upload'),
      );
      noCsrfReq.headers.set('cookie', auth.cookie);
      noCsrfReq.headers.set(
        'content-type',
        'multipart/form-data; boundary=$boundary',
      );
      noCsrfReq.write(body);
      final noCsrfRes = await noCsrfReq.close();
      expect(noCsrfRes.statusCode, 403);
      await noCsrfRes.drain();

      // Upload with valid X-CSRF-Token auto-renames colliding filename
      final uploadReq = await client.postUrl(
        Uri.parse('https://127.0.0.1:$port/upload'),
      );
      uploadReq.headers.set('cookie', auth.cookie);
      uploadReq.headers.set('x-csrf-token', auth.csrfToken);
      uploadReq.headers.set(
        'content-type',
        'multipart/form-data; boundary=$boundary',
      );
      uploadReq.write(body);
      final uploadRes = await uploadReq.close();
      expect(uploadRes.statusCode, 200);
      await uploadRes.drain();

      // Original hello.txt preserved, renamed hello (1).txt created
      expect(
        await File(p.join(rootDir.path, 'hello.txt')).readAsString(),
        'world',
      );
      expect(
        await File(p.join(rootDir.path, 'hello (1).txt')).readAsString(),
        'new content',
      );

      // Symlink escaping root is blocked
      final outsideFile = File(p.join(rootDir.parent.path, 'outside_secret.txt'));
      await outsideFile.writeAsString('secret');
      addTearDown(() async {
        if (await outsideFile.exists()) await outsideFile.delete();
      });
      final link = Link(p.join(rootDir.path, 'escape_link.txt'));
      await link.create(outsideFile.path);

      final linkReq = await client.getUrl(
        Uri.parse('https://127.0.0.1:$port/download?path=escape_link.txt'),
      );
      linkReq.headers.set('cookie', auth.cookie);
      final linkRes = await linkReq.close();
      expect(linkRes.statusCode, 403);
      await linkRes.drain();

      // Revoking session immediately invalidates cookie
      final sessionId = service.activeSessions.first.sessionId;
      service.revokeSession(sessionId);
      expect(service.activeSessions, isEmpty);

      final afterRevokeReq = await client.getUrl(
        Uri.parse('https://127.0.0.1:$port/api/files'),
      );
      afterRevokeReq.headers.set('cookie', auth.cookie);
      final afterRevokeRes = await afterRevokeReq.close();
      expect(afterRevokeRes.statusCode, 401);
      await afterRevokeRes.drain();
  });
}
