import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:qr/qr.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_multipart/shelf_multipart.dart';

/// Represents a pending browser pairing request awaiting in-app approval.
class PairingRequest {
  final String pairingId;
  final String clientIp;
  final DateTime createdAt;
  final DateTime expiresAt;
  bool approved;
  bool denied;
  String? issuedSessionToken;

  PairingRequest({
    required this.pairingId,
    required this.clientIp,
    required this.createdAt,
    required this.expiresAt,
    this.approved = false,
    this.denied = false,
    this.issuedSessionToken,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// Represents an active authenticated browser session.
class WifiSessionInfo {
  final String sessionId;
  final String clientIp;
  final String csrfToken;
  final DateTime createdAt;
  DateTime lastActivity;

  WifiSessionInfo({
    required this.sessionId,
    required this.clientIp,
    required this.csrfToken,
    required this.createdAt,
    required this.lastActivity,
  });
}

class WifiTransferService {
  static const MethodChannel _foregroundChannel = MethodChannel(
    'com.rohitfortune.one/wifi_foreground',
  );
  static const String pairingPrefix = 'one-pair:';
  static const String sessionCookieName = 'one_wifi_session';
  static const Duration pairingTtl = Duration(minutes: 2);
  static const Duration sessionIdleTimeout = Duration(minutes: 15);
  static const int maxInvalidPairingAttempts = 10;
  static const Duration rateLimitCooldown = Duration(seconds: 30);

  HttpServer? _server;
  String _rootPath = '';
  String _certFingerprint = '';
  final Map<String, PairingRequest> _pendingPairings = {};
  final Map<String, WifiSessionInfo> _activeSessions = {};
  final Map<String, List<DateTime>> _invalidPairingAttempts = {};
  final Map<String, DateTime> _rateLimitedUntil = {};

  /// Notifies listeners when pairing or active sessions change.
  final ValueNotifier<int> sessionVersion = ValueNotifier<int>(0);

  bool get isRunning => _server != null;
  int get serverPort => _server?.port ?? 8443;
  String get rootPath => _rootPath;
  String get certFingerprint => _certFingerprint;

  List<WifiSessionInfo> get activeSessions {
    _purgeExpiredSessions();
    return List.unmodifiable(_activeSessions.values);
  }

  Future<List<String>> getLocalIpAddresses() async {
    final ips = <String>[];
    try {
      final info = NetworkInfo();
      final wifiIp = await info.getWifiIP();
      if (wifiIp != null && wifiIp.isNotEmpty) {
        ips.add(wifiIp);
      }

      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
      );
      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          if (!addr.isLoopback && !ips.contains(addr.address)) {
            ips.add(addr.address);
          }
        }
      }
    } catch (e) {
      debugPrint('Error getting IPs: $e');
    }
    return ips;
  }

  /// Verifies that [targetPath] is strictly inside [_rootPath], is not a symlink
  /// escaping the root, and does not match blacklisted database/key extensions.
  bool _isSafePath(String targetPath) {
    if (_rootPath.isEmpty) return false;
    final canonicalRoot = p.canonicalize(_rootPath);
    final canonicalTarget = p.canonicalize(targetPath);

    if (canonicalTarget != canonicalRoot &&
        !p.isWithin(canonicalRoot, canonicalTarget)) {
      return false;
    }

    // Reject symlinks explicitly and verify resolved real paths when present.
    try {
      final type = FileSystemEntity.typeSync(targetPath, followLinks: false);
      if (type == FileSystemEntityType.link) {
        return false;
      }
      if (type != FileSystemEntityType.notFound) {
        final resolvedRoot = Directory(_rootPath).existsSync()
            ? Directory(_rootPath).resolveSymbolicLinksSync()
            : canonicalRoot;
        final resolvedTarget = type == FileSystemEntityType.directory
            ? Directory(targetPath).resolveSymbolicLinksSync()
            : File(targetPath).resolveSymbolicLinksSync();
        if (resolvedTarget != resolvedRoot &&
            !p.isWithin(resolvedRoot, resolvedTarget)) {
          return false;
        }
      }
    } catch (_) {
      return false;
    }

    final filename = p.basename(canonicalTarget).toLowerCase();
    const blacklistedExtensions = [
      '.sqlite',
      '.sqlite-wal',
      '.sqlite-shm',
      '.db',
      '.enc',
      '.key',
    ];

    for (final ext in blacklistedExtensions) {
      if (filename.endsWith(ext)) {
        return false;
      }
    }

    return true;
  }

  /// Constant-time string comparison to prevent timing side channels.
  static bool constantTimeEquals(String a, String b) {
    final aBytes = utf8.encode(a);
    final bBytes = utf8.encode(b);
    if (aBytes.length != bBytes.length) return false;
    var result = 0;
    for (var i = 0; i < aBytes.length; i++) {
      result |= aBytes[i] ^ bBytes[i];
    }
    return result == 0;
  }

  /// Generates an RFC 6266 / RFC 5987 compliant Content-Disposition header value
  /// guaranteed to contain only ISO-8859-1 characters for dart:io HttpHeaders.
  static String formatContentDisposition(String filename) {
    final sanitized = filename.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
    final asciiFallback = sanitized
        .replaceAll(RegExp(r'[^\x20-\x7E]'), '_')
        .replaceAll('"', '\\"');
    final rfc5987 = Uri.encodeComponent(sanitized);
    return 'attachment; filename="$asciiFallback"; filename*=UTF-8\'\'$rfc5987';
  }

  static String _generateRandomToken([int byteLength = 32]) {
    final rng = Random.secure();
    final bytes = List<int>.generate(byteLength, (_) => rng.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  /// Starts the HTTPS-only Wi-Fi transfer server jailed to [rootPath].
  Future<void> startServer(
    String rootPath, {
    required SecurityContext securityContext,
    String certFingerprint = '',
    String? displayHost,
  }) async {
    if (_server != null) {
      await stopServer();
    }
    _rootPath = p.canonicalize(rootPath);
    _certFingerprint = certFingerprint;

    final dir = Directory(_rootPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final router = Router();

    router.get('/', _serveRoot);
    router.get('/api/pair/status', _pairStatus);
    router.get('/api/files', _requireAuth(_listFiles));
    router.get('/download', _requireAuth(_downloadFile));
    router.post('/upload', _requireAuth(_uploadFile, requireCsrf: true));

    final handler = Pipeline().addMiddleware(logRequests()).addHandler(router.call);

    _server = await shelf_io.serve(
      handler,
      InternetAddress.anyIPv4,
      0,
      shared: true,
      securityContext: securityContext,
    );
    await _startAndroidForegroundService(
      displayHost != null ? 'https://$displayHost:${_server!.port}' : null,
    );
    _notifySessionChange();
    debugPrint('Serving HTTPS at https://${_server!.address.host}:${_server!.port}');
  }

  Future<void> _startAndroidForegroundService(String? url) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      _foregroundChannel.setMethodCallHandler((call) async {
        if (call.method == 'stopFromNotification') {
          await stopServer();
        }
      });
      await _foregroundChannel.invokeMethod<void>('startForeground', {
        'url': url ?? 'https://localhost:$serverPort',
      });
    } catch (_) {
      // Ignore in unit tests or if platform channel is unavailable.
    }
  }

  Future<void> _stopAndroidForegroundService() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _foregroundChannel.invokeMethod<void>('stopForeground');
    } catch (_) {
      // Ignore in unit tests or if platform channel is unavailable.
    }
  }

  Future<void> stopServer() async {
    await _stopAndroidForegroundService();
    await _server?.close(force: true);
    _server = null;
    _rootPath = '';
    _certFingerprint = '';
    _pendingPairings.clear();
    _activeSessions.clear();
    _invalidPairingAttempts.clear();
    _rateLimitedUntil.clear();
    _notifySessionChange();
  }

  /// Looks up a pending pairing request from a scanned QR payload (`one-pair:<id>`
  /// or raw `<id>`). Returns null if unknown, expired, or already denied.
  PairingRequest? getPendingPairing(String scannedPayload) {
    _purgeExpiredPairings();
    final id = scannedPayload.startsWith(pairingPrefix)
        ? scannedPayload.substring(pairingPrefix.length)
        : scannedPayload;
    final req = _pendingPairings[id];
    if (req == null || req.isExpired || req.denied) return null;
    return req;
  }

  /// Approves a pending pairing request, creating an active browser session.
  bool approvePairing(String scannedPayload) {
    final req = getPendingPairing(scannedPayload);
    if (req == null) return false;
    if (req.approved && req.issuedSessionToken != null) return true;

    final sessionToken = _generateRandomToken(32);
    final csrfToken = _generateRandomToken(24);
    final now = DateTime.now();

    _activeSessions[sessionToken] = WifiSessionInfo(
      sessionId: sessionToken,
      clientIp: req.clientIp,
      csrfToken: csrfToken,
      createdAt: now,
      lastActivity: now,
    );

    req.approved = true;
    req.issuedSessionToken = sessionToken;
    _notifySessionChange();
    return true;
  }

  /// Denies a pending pairing request.
  void denyPairing(String scannedPayload) {
    final id = scannedPayload.startsWith(pairingPrefix)
        ? scannedPayload.substring(pairingPrefix.length)
        : scannedPayload;
    final req = _pendingPairings[id];
    if (req != null) {
      req.denied = true;
      _pendingPairings.remove(id);
    }
  }

  /// Revokes an active browser session immediately.
  void revokeSession(String sessionId) {
    if (_activeSessions.remove(sessionId) != null) {
      _notifySessionChange();
    }
  }

  void _notifySessionChange() {
    sessionVersion.value++;
  }

  void _purgeExpiredPairings() {
    _pendingPairings.removeWhere((_, req) => req.isExpired);
  }

  void _purgeExpiredSessions() {
    final now = DateTime.now();
    final before = _activeSessions.length;
    _activeSessions.removeWhere(
      (_, s) => now.difference(s.lastActivity) > sessionIdleTimeout,
    );
    if (_activeSessions.length != before) {
      _notifySessionChange();
    }
  }

  String _clientIp(Request request) {
    final connInfo =
        request.context['shelf.io.connection_info'] as HttpConnectionInfo?;
    return connInfo?.remoteAddress.address ?? 'unknown';
  }

  String? _extractCookie(Request request, String name) {
    final cookieHeader = request.headers['cookie'];
    if (cookieHeader == null || cookieHeader.isEmpty) return null;
    for (final part in cookieHeader.split(';')) {
      final idx = part.indexOf('=');
      if (idx == -1) continue;
      final k = part.substring(0, idx).trim();
      final v = part.substring(idx + 1).trim();
      if (k == name) return v;
    }
    return null;
  }

  WifiSessionInfo? _authenticateSession(Request request) {
    _purgeExpiredSessions();
    final token = _extractCookie(request, sessionCookieName);
    if (token == null || token.isEmpty) return null;

    WifiSessionInfo? matched;
    for (final entry in _activeSessions.entries) {
      if (constantTimeEquals(entry.key, token)) {
        matched = entry.value;
        break;
      }
    }
    if (matched == null) return null;

    final ip = _clientIp(request);
    if (matched.clientIp != ip) return null;

    matched.lastActivity = DateTime.now();
    return matched;
  }

  Handler _requireAuth(
    Future<Response> Function(Request request) inner, {
    bool requireCsrf = false,
  }) {
    return (Request request) async {
      final session = _authenticateSession(request);
      if (session == null) {
        return Response(401, body: 'Unauthorized: QR approval required');
      }
      if (requireCsrf) {
        final csrf = request.headers['x-csrf-token'];
        if (csrf == null || !constantTimeEquals(csrf, session.csrfToken)) {
          return Response.forbidden('Invalid or missing CSRF token');
        }
      }
      return inner(request);
    };
  }

  bool _isRateLimited(String ip) {
    final until = _rateLimitedUntil[ip];
    if (until == null) return false;
    if (DateTime.now().isAfter(until)) {
      _rateLimitedUntil.remove(ip);
      _invalidPairingAttempts.remove(ip);
      return false;
    }
    return true;
  }

  void _recordInvalidPairingAttempt(String ip) {
    final now = DateTime.now();
    final attempts = _invalidPairingAttempts.putIfAbsent(ip, () => []);
    attempts.removeWhere((t) => now.difference(t) > rateLimitCooldown);
    attempts.add(now);
    if (attempts.length >= maxInvalidPairingAttempts) {
      _rateLimitedUntil[ip] = now.add(rateLimitCooldown);
    }
  }

  Response _serveRoot(Request request) {
    final session = _authenticateSession(request);
    if (session != null) {
      return _serveFileBrowserHtml(session.csrfToken);
    }

    _purgeExpiredPairings();
    final ip = _clientIp(request);
    if (_isRateLimited(ip)) {
      return Response(
        429,
        headers: {'retry-after': '30'},
        body: 'Too many requests. Please wait 30 seconds.',
      );
    }

    final pairingId = _generateRandomToken(32);
    final now = DateTime.now();
    _pendingPairings[pairingId] = PairingRequest(
      pairingId: pairingId,
      clientIp: ip,
      createdAt: now,
      expiresAt: now.add(pairingTtl),
    );

    final qrPayload = '$pairingPrefix$pairingId';
    final qrSvg = _renderQrSvg(qrPayload);

    final html = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>One File Transfer — Pair Device</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; background: #f5f5f5; color: #222; display: flex; justify-content: center; align-items: center; min-height: 100vh; margin: 0; padding: 16px; }
    .card { background: #fff; padding: 28px; border-radius: 16px; box-shadow: 0 6px 20px rgba(0,0,0,0.08); max-width: 420px; width: 100%; text-align: center; }
    h1 { margin-top: 0; font-size: 1.4rem; color: #1e293b; }
    p { color: #555; font-size: 0.95rem; line-height: 1.5; }
    .qr-box { display: inline-block; padding: 16px; background: #fff; border: 1px solid #e2e8f0; border-radius: 12px; margin: 16px 0; }
    .status { font-weight: 600; color: #0284c7; margin-top: 8px; }
    .expired { color: #dc2626; }
  </style>
</head>
<body>
  <div class="card">
    <h1>Scan QR from One App</h1>
    <p>Open <strong>WiFi File Transfer</strong> on your phone and tap <strong>Scan Browser QR to Approve</strong>.</p>
    <div class="qr-box">$qrSvg</div>
    <p id="status" class="status">Waiting for approval on your phone...</p>
  </div>
  <script>
    const pairingId = '$pairingId';
    async function poll() {
      try {
        const res = await fetch('/api/pair/status?id=' + encodeURIComponent(pairingId));
        if (!res.ok) {
          document.getElementById('status').textContent = 'Pairing expired. Reload page.';
          document.getElementById('status').classList.add('expired');
          return;
        }
        const data = await res.json();
        if (data.status === 'approved') {
          window.location.reload();
          return;
        }
        if (data.status === 'denied' || data.status === 'expired') {
          document.getElementById('status').textContent = 'Request ' + data.status + '. Reload page to retry.';
          document.getElementById('status').classList.add('expired');
          return;
        }
      } catch (_) {}
      setTimeout(poll, 1500);
    }
    setTimeout(poll, 1500);
  </script>
</body>
</html>
''';
    return Response.ok(
      html,
      headers: {
        'content-type': 'text/html; charset=utf-8',
        'cache-control': 'no-store',
      },
    );
  }

  Response _pairStatus(Request request) {
    _purgeExpiredPairings();
    final ip = _clientIp(request);
    if (_isRateLimited(ip)) {
      return Response(
        429,
        headers: {'retry-after': '30'},
        body: 'Too many requests',
      );
    }

    final id = request.url.queryParameters['id'];
    if (id == null || id.isEmpty) {
      _recordInvalidPairingAttempt(ip);
      return Response.badRequest(body: 'Missing pairing id');
    }

    final req = _pendingPairings[id];
    if (req == null) {
      _recordInvalidPairingAttempt(ip);
      return Response.ok(
        jsonEncode({'status': 'expired'}),
        headers: {'content-type': 'application/json'},
      );
    }

    if (req.clientIp != ip) {
      _recordInvalidPairingAttempt(ip);
      return Response.forbidden('Client IP mismatch');
    }

    if (req.denied) {
      return Response.ok(
        jsonEncode({'status': 'denied'}),
        headers: {'content-type': 'application/json'},
      );
    }

    if (req.isExpired) {
      _pendingPairings.remove(id);
      return Response.ok(
        jsonEncode({'status': 'expired'}),
        headers: {'content-type': 'application/json'},
      );
    }

    if (req.approved && req.issuedSessionToken != null) {
      final token = req.issuedSessionToken!;
      _pendingPairings.remove(id);
      return Response.ok(
        jsonEncode({'status': 'approved'}),
        headers: {
          'content-type': 'application/json',
          'set-cookie':
              '$sessionCookieName=$token; HttpOnly; Secure; SameSite=Strict; Path=/',
          'cache-control': 'no-store',
        },
      );
    }

    return Response.ok(
      jsonEncode({'status': 'pending'}),
      headers: {
        'content-type': 'application/json',
        'cache-control': 'no-store',
      },
    );
  }

  String _renderQrSvg(String data) {
    final qrCode = QrCode(
      payload: QrPayload.fromString(data),
      errorCorrectLevel: QrErrorCorrectLevel.medium,
    );
    final qrImage = QrImage(qrCode);
    final count = qrImage.moduleCount;
    const quietZone = 2;
    final total = count + quietZone * 2;
    final rects = StringBuffer();

    for (var row = 0; row < count; row++) {
      for (var col = 0; col < count; col++) {
        if (qrImage.isDark(row, col)) {
          rects.write(
            '<rect x="${col + quietZone}" y="${row + quietZone}" width="1" height="1" fill="#000"/>',
          );
        }
      }
    }

    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $total $total" width="220" height="220" shape-rendering="crispEdges"><rect width="100%" height="100%" fill="#fff"/>$rects</svg>';
  }

  Response _serveFileBrowserHtml(String csrfToken) {
    final html = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>One File Transfer</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; background-color: #f5f5f5; color: #333; max-width: 800px; margin: 0 auto; padding: 20px; }
    .card { background: white; padding: 20px; border-radius: 12px; box-shadow: 0 4px 6px rgba(0,0,0,0.1); }
    h1 { margin-top: 0; color: #2c3e50; }
    .breadcrumb { margin-bottom: 20px; font-weight: bold; cursor: pointer; color: #3498db; }
    ul { list-style: none; padding: 0; margin: 0; }
    li { display: flex; align-items: center; padding: 12px; border-bottom: 1px solid #eee; }
    li:last-child { border-bottom: none; }
    li:hover { background-color: #f9f9f9; cursor: pointer; }
    .icon { font-size: 24px; margin-right: 15px; }
    .name { flex: 1; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .size { color: #888; font-size: 0.9em; margin-right: 15px; }
    .download-btn { background: #3498db; color: white; border: none; padding: 6px 12px; border-radius: 6px; cursor: pointer; text-decoration: none; font-size: 0.9em; }
    .download-btn:hover { background: #2980b9; }
    .upload-zone { margin-top: 30px; padding: 20px; border: 2px dashed #ccc; border-radius: 12px; text-align: center; }
    .upload-zone.dragover { border-color: #3498db; background-color: #ebf5fb; }
    #fileInput { display: none; }
    .upload-btn { background: #2ecc71; color: white; border: none; padding: 10px 20px; border-radius: 8px; cursor: pointer; font-size: 1em; margin-top: 10px; }
  </style>
</head>
<body>
  <div class="card">
    <h1>One File Transfer (OneShared)</h1>
    <div id="breadcrumb" class="breadcrumb">/</div>
    <ul id="fileList">Loading...</ul>
    
    <div class="upload-zone" id="uploadZone">
      <p>Drag and drop files here to upload to the current folder</p>
      <p>or</p>
      <input type="file" id="fileInput" multiple>
      <button class="upload-btn" onclick="document.getElementById('fileInput').click()">Select Files</button>
    </div>
  </div>

  <script>
    const csrfToken = '$csrfToken';
    let currentRelativePath = '';

    async function loadPath(relPath) {
      currentRelativePath = relPath;
      document.getElementById('breadcrumb').textContent = relPath || '/';
      const fileList = document.getElementById('fileList');
      fileList.innerHTML = 'Loading...';
      
      try {
        const response = await fetch('/api/files?path=' + encodeURIComponent(relPath));
        if (response.status === 401) {
          window.location.reload();
          return;
        }
        if (!response.ok) {
          fileList.innerHTML = '<li style="color:red">Access denied</li>';
          return;
        }
        const items = await response.json();
        
        fileList.innerHTML = '';
        
        if (relPath !== '') {
          const upLi = document.createElement('li');
          upLi.innerHTML = '<span class="icon">📁</span><span class="name">..</span>';
          upLi.onclick = () => {
            const parts = relPath.split('/').filter(p => p.length > 0);
            parts.pop();
            loadPath(parts.join('/'));
          };
          fileList.appendChild(upLi);
        }

        items.forEach(item => {
          const li = document.createElement('li');
          const isDir = item.isDirectory;
          const icon = isDir ? '📁' : '📄';

          const iconSpan = document.createElement('span');
          iconSpan.className = 'icon';
          iconSpan.textContent = icon;
          li.appendChild(iconSpan);

          const nameSpan = document.createElement('span');
          nameSpan.className = 'name';
          nameSpan.textContent = item.name;
          li.appendChild(nameSpan);

          if (!isDir) {
            const sizeSpan = document.createElement('span');
            sizeSpan.className = 'size';
            sizeSpan.textContent = formatBytes(item.size);
            li.appendChild(sizeSpan);

            const dlLink = document.createElement('a');
            dlLink.href = '/download?path=' + encodeURIComponent(item.relPath);
            dlLink.className = 'download-btn';
            dlLink.setAttribute('download', '');
            dlLink.textContent = 'Download';
            li.appendChild(dlLink);
          }

          if (isDir) {
            li.onclick = () => loadPath(item.relPath);
          }
          fileList.appendChild(li);
        });
      } catch (e) {
        fileList.innerHTML = '<li style="color:red">Error loading files</li>';
      }
    }

    function formatBytes(bytes, decimals = 2) {
      if (!+bytes) return '0 Bytes';
      const k = 1024;
      const dm = decimals < 0 ? 0 : decimals;
      const sizes = ['Bytes', 'KB', 'MB', 'GB', 'TB'];
      const i = Math.floor(Math.log(bytes) / Math.log(k));
      return `\${parseFloat((bytes / Math.pow(k, i)).toFixed(dm))} \${sizes[i]}`;
    }

    async function uploadFiles(files) {
      for (const file of files) {
        const formData = new FormData();
        formData.append('path', currentRelativePath);
        formData.append('file', file);
        
        try {
          const uploadUrl = '/upload?path=' + encodeURIComponent(currentRelativePath);
          const res = await fetch(uploadUrl, {
            method: 'POST',
            headers: { 'X-CSRF-Token': csrfToken },
            body: formData
          });
          if (res.status === 401) {
            window.location.reload();
            return;
          }
          if (!res.ok) alert('Upload rejected');
        } catch (e) {
          alert('Failed to upload ' + file.name);
        }
      }
      loadPath(currentRelativePath);
    }

    const uploadZone = document.getElementById('uploadZone');
    const fileInput = document.getElementById('fileInput');

    uploadZone.addEventListener('dragover', (e) => { e.preventDefault(); uploadZone.classList.add('dragover'); });
    uploadZone.addEventListener('dragleave', () => uploadZone.classList.remove('dragover'));
    uploadZone.addEventListener('drop', (e) => {
      e.preventDefault();
      uploadZone.classList.remove('dragover');
      if (e.dataTransfer.files.length > 0) uploadFiles(e.dataTransfer.files);
    });
    
    fileInput.addEventListener('change', (e) => {
      if (e.target.files.length > 0) uploadFiles(e.target.files);
    });

    loadPath('');
  </script>
</body>
</html>
''';
    return Response.ok(
      html,
      headers: {
        'content-type': 'text/html; charset=utf-8',
        'cache-control': 'no-store',
      },
    );
  }

  Future<Response> _listFiles(Request request) async {
    final relPath = request.url.queryParameters['path'] ?? '';
    final targetPath = relPath.isEmpty ? _rootPath : p.join(_rootPath, relPath);

    if (!_isSafePath(targetPath)) {
      return Response.forbidden('Access denied');
    }

    try {
      final dir = Directory(targetPath);
      if (!await dir.exists()) {
        return Response.notFound('Directory not found');
      }

      final entities = await dir.list(followLinks: false).toList();
      final items = <Map<String, dynamic>>[];

      for (final entity in entities) {
        if (!_isSafePath(entity.path)) continue;

        final stat = await entity.stat();
        final name = p.basename(entity.path);
        final itemRelPath =
            p.relative(entity.path, from: _rootPath).replaceAll('\\', '/');

        items.add({
          'name': name,
          'relPath': itemRelPath,
          'isDirectory': entity is Directory,
          'size': stat.size,
        });
      }

      items.sort((a, b) {
        final aDir = a['isDirectory'] as bool;
        final bDir = b['isDirectory'] as bool;
        if (aDir && !bDir) return -1;
        if (!aDir && bDir) return 1;
        return (a['name'] as String).toLowerCase().compareTo(
          (b['name'] as String).toLowerCase(),
        );
      });

      return Response.ok(
        jsonEncode(items),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(body: e.toString());
    }
  }

  Future<Response> _downloadFile(Request request) async {
    final relPath = request.url.queryParameters['path'];
    if (relPath == null) return Response.badRequest(body: 'Path is required');

    final targetPath = p.isAbsolute(relPath) ? relPath : p.join(_rootPath, relPath);
    if (!_isSafePath(targetPath)) {
      return Response.forbidden('Access denied');
    }

    final file = File(targetPath);
    if (!await file.exists()) {
      return Response.notFound('File not found');
    }
    if (await FileSystemEntity.isDirectory(targetPath)) {
      return Response.badRequest(body: 'Cannot download a directory');
    }

    final stat = await file.stat();
    final filename = p.basename(targetPath);
    final contentDisposition = formatContentDisposition(filename);

    return Response.ok(
      file.openRead(),
      headers: {
        'content-type': 'application/octet-stream',
        'content-length': stat.size.toString(),
        'content-disposition': contentDisposition,
      },
    );
  }

  String _resolveUniqueFilePath(String targetDir, String cleanFilename) {
    var candidate = p.join(targetDir, cleanFilename);
    if (!File(candidate).existsSync() && !Directory(candidate).existsSync()) {
      return candidate;
    }

    final ext = p.extension(cleanFilename);
    final stem = ext.isEmpty
        ? cleanFilename
        : cleanFilename.substring(0, cleanFilename.length - ext.length);

    var counter = 1;
    while (true) {
      final renamed = '$stem ($counter)$ext';
      candidate = p.join(targetDir, renamed);
      if (!File(candidate).existsSync() && !Directory(candidate).existsSync()) {
        return candidate;
      }
      counter++;
    }
  }

  Future<Response> _uploadFile(Request request) async {
    String? relPath = request.url.queryParameters['path'];
    if (relPath != null && relPath.isNotEmpty) {
      final earlyDir = p.join(_rootPath, relPath);
      if (!_isSafePath(earlyDir)) {
        await request.read().drain<void>().catchError((_) {});
        return Response.forbidden('Access denied');
      }
    }

    final form = request.formData();
    if (form == null) {
      return Response.badRequest(body: 'Not a multipart request');
    }

    try {

      await for (final data in form.formData) {
        final filename = data.filename;
        if (data.name == 'path') {
          final formPath = await data.part.readString();
          if (relPath == null || relPath.isEmpty) {
            relPath = formPath;
          }
        } else if (data.name == 'file' && filename != null) {
          final targetDir = (relPath == null || relPath.isEmpty)
              ? _rootPath
              : p.join(_rootPath, relPath);

          if (!_isSafePath(targetDir)) {
            return Response.forbidden(
              'Access denied',
              headers: {'connection': 'close'},
            );
          }

          final targetDirectory = Directory(targetDir);
          if (!await targetDirectory.exists()) {
            await targetDirectory.create(recursive: true);
          }

          final cleanFilename = p.basename(filename.replaceAll('\\', '/'));
          if (cleanFilename.isEmpty ||
              cleanFilename == '.' ||
              cleanFilename == '..') {
            continue;
          }

          final initialDest = p.join(targetDir, cleanFilename);
          if (!_isSafePath(initialDest)) {
            return Response.forbidden('Access denied');
          }

          final destPath = _resolveUniqueFilePath(targetDir, cleanFilename);
          if (!_isSafePath(destPath)) {
            return Response.forbidden('Access denied');
          }

          final destFile = File(destPath);
          final sink = destFile.openWrite();
          try {
            await data.part.cast<List<int>>().pipe(sink);
          } catch (_) {
            try {
              await sink.close();
            } catch (_) {}
            if (await destFile.exists()) {
              try {
                await destFile.delete();
              } catch (_) {}
            }
            rethrow;
          } finally {
            try {
              await sink.close();
            } catch (_) {}
          }
        }
      }

      return Response.ok('Uploaded');
    } catch (e) {
      return Response.internalServerError(body: e.toString());
    }
  }
}
