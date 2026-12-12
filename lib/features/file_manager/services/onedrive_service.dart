import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:io' as io;
import 'package:http/http.dart' as http;
import 'package:oauth2/oauth2.dart' as oauth2;
import 'package:url_launcher/url_launcher.dart';
import 'package:app_links/app_links.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/file_item.dart';
import 'gdrive_service.dart' show NotConnectedException;
import '../../../core/utils/web_url_cleaner.dart' if (dart.library.js_interop) '../../../core/utils/web_url_cleaner_web.dart';

class OneDriveService {
  static const String _clientId = String.fromEnvironment('ONEDRIVE_CLIENT_ID');

  // Microsoft Graph OAuth Endpoints
  final Uri _authorizationEndpoint = Uri.parse(
    'https://login.microsoftonline.com/common/oauth2/v2.0/authorize',
  );
  final Uri _tokenEndpoint = Uri.parse(
    'https://login.microsoftonline.com/common/oauth2/v2.0/token',
  );
  Uri get _redirectUri {
    if (kIsWeb) {
      // Remove any query or fragment from the current URL to use as the base redirect
      final baseStr = Uri.base.toString();
      final cleanUrl = baseStr.split('?')[0].split('#')[0];
      return Uri.parse(cleanUrl);
    }
    return Uri.parse('onevault://auth');
  }

  final AppLinks _appLinks;
  final String _effectiveClientId;
  oauth2.Client? _client;

  OneDriveService({
    @visibleForTesting oauth2.Client? client,
    @visibleForTesting String? clientIdOverride,
    @visibleForTesting AppLinks? appLinks,
  })  : _client = client,
        _effectiveClientId = clientIdOverride ?? _clientId,
        _appLinks = appLinks ?? AppLinks();

  String _generateCodeVerifier() {
    final random = Random.secure();
    final values = List<int>.generate(32, (i) => random.nextInt(256));
    return base64UrlEncode(values).replaceAll('=', '');
  }

  String _generateCodeChallenge(String verifier) {
    final bytes = utf8.encode(verifier);
    final digest = sha256.convert(bytes);
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }

  final _storage = const FlutterSecureStorage(
    mOptions: MacOsOptions(
      usesDataProtectionKeychain: false,
    ),
  );

  /// Encodes a filename or path segment for safe Microsoft Graph URL path addressing
  static String encodePathSegment(String segment) {
    return Uri.encodeComponent(segment);
  }

  Future<bool> authenticate({bool interactive = true}) async {
    if (_effectiveClientId.isEmpty) {
      throw Exception(
        "ONEDRIVE_CLIENT_ID not found in environment. Build with --dart-define=ONEDRIVE_CLIENT_ID=<id>",
      );
    }

    if (_client != null && _client!.credentials.isExpired == false) {
      return true; // Already authenticated
    }

    // Attempt to load from secure storage
    try {
      final savedCredsStr = await _storage.read(key: 'onedrive_credentials');
      if (savedCredsStr != null) {
        final credentials = oauth2.Credentials.fromJson(savedCredsStr);
        _client = oauth2.Client(
          credentials,
          identifier: _effectiveClientId,
          onCredentialsRefreshed: (newCreds) async {
            await _storage.write(
              key: 'onedrive_credentials',
              value: newCreds.toJson(),
            );
          },
        );

        if (!_client!.credentials.isExpired) {
          return true;
        } else if (_client!.credentials.canRefresh) {
          // Trigger a refresh by making a lightweight API call
          final resp =
              await _client!.get(Uri.parse('https://graph.microsoft.com/v1.0/me'));
          if (resp.statusCode >= 200 && resp.statusCode < 300) {
            return true;
          } else {
            _client = null;
          }
        }
      }
    } catch (e) {
      _client = null;
      debugPrint("Failed to load or refresh cached OneDrive credentials: $e");
    }

    // If we're not interactive, stop here and fail silently.
    if (!interactive) {
      return false;
    }

    // 1. Generate PKCE
    final codeVerifier = _generateCodeVerifier();
    final codeChallenge = _generateCodeChallenge(codeVerifier);

    // 2. Build the authorization URL manually to support PKCE
    final authorizationUrl = _authorizationEndpoint.replace(
      queryParameters: {
        'client_id': _effectiveClientId,
        'response_type': 'code',
        'redirect_uri': _redirectUri.toString(),
        'scope': 'Files.ReadWrite.All offline_access',
        'code_challenge': codeChallenge,
        'code_challenge_method': 'S256',
      },
    );

    // 3. Save PKCE verifier for web reloads and Launch the browser
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('onedrive_pkce_verifier', codeVerifier);
    }
    
    if (!await launchUrl(
      authorizationUrl,
      mode: LaunchMode.externalApplication,
      webOnlyWindowName: '_self',
    )) {
      throw Exception("Could not launch browser for authentication.");
    }
    
    if (kIsWeb) {
      // On web, the app will navigate away and reload upon return.
      // We don't want to wait on the completer here because the state will be lost.
      // Instead, handleWebRedirect will pick it up on the next startup.
      return false;
    }

    // 4. Listen for the redirect using app_links
    final completer = Completer<bool>();
    late StreamSubscription<Uri> subscription;

    subscription = _appLinks.uriLinkStream.listen(
      (Uri uri) async {
        if (uri.scheme == _redirectUri.scheme &&
            uri.host == _redirectUri.host) {
          subscription.cancel(); // Stop listening

          if (uri.queryParameters.containsKey('error')) {
            final error = uri.queryParameters['error'];
            final desc = uri.queryParameters['error_description'] ?? '';
            completer.completeError(Exception("Auth error: $error - $desc"));
            return;
          }

          final code = uri.queryParameters['code'];
          if (code == null) {
            completer.completeError(
              Exception("No authorization code found in redirect URI."),
            );
            return;
          }

          try {
            // Exchange the authorization code for a token manually
            final response = await http.post(
              _tokenEndpoint,
              headers: {'Content-Type': 'application/x-www-form-urlencoded'},
              body: {
                'client_id': _effectiveClientId,
                'grant_type': 'authorization_code',
                'code': code,
                'redirect_uri': _redirectUri.toString(),
                'code_verifier': codeVerifier,
              },
            );

            if (response.statusCode == 200) {
              final data = jsonDecode(response.body);
              final expiresIn = data['expires_in'];
              final expiration = expiresIn != null
                  ? DateTime.now().add(
                      Duration(
                        seconds: expiresIn is int
                            ? expiresIn
                            : int.parse(expiresIn.toString()),
                      ),
                    )
                  : null;

              final scopes = data['scope'] != null
                  ? (data['scope'] as String).split(' ')
                  : null;

              final credentials = oauth2.Credentials(
                data['access_token'],
                refreshToken: data['refresh_token'],
                tokenEndpoint: _tokenEndpoint,
                expiration: expiration,
                scopes: scopes,
                idToken: data['id_token'],
              );

              await _storage.write(
                key: 'onedrive_credentials',
                value: credentials.toJson(),
              );

              _client = oauth2.Client(
                credentials,
                identifier: _clientId,
                onCredentialsRefreshed: (newCreds) async {
                  await _storage.write(
                    key: 'onedrive_credentials',
                    value: newCreds.toJson(),
                  );
                },
              );
              completer.complete(true);
            } else {
              completer.completeError(
                Exception("Failed to get token: ${response.body}"),
              );
            }
          } catch (e) {
            completer.completeError(
              Exception("Failed to exchange authorization code: $e"),
            );
          }
        }
      },
      onError: (err) {
        subscription.cancel();
        completer.completeError(err);
      },
    );

    try {
      return await completer.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () {
          subscription.cancel();
          throw TimeoutException("OneDrive authentication timed out.");
        },
      );
    } catch (e) {
      subscription.cancel();
      rethrow;
    }
  }

  Future<void> _handleWebRedirect() async {
    if (!kIsWeb) return;
    
    final uri = Uri.base;
    if (uri.queryParameters.containsKey('error')) {
      final error = uri.queryParameters['error'];
      final desc = uri.queryParameters['error_description'] ?? '';
      debugPrint("OneDrive Web Auth Error: $error - $desc");
      cleanWebUrl();
      return;
    }
    
    final code = uri.queryParameters['code'];
    if (code == null) return;
    cleanWebUrl();
    
    final prefs = await SharedPreferences.getInstance();
    final codeVerifier = prefs.getString('onedrive_pkce_verifier');
    if (codeVerifier == null) return;
    
    try {
      final response = await http.post(
        _tokenEndpoint,
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {
          'client_id': _effectiveClientId,
          'grant_type': 'authorization_code',
          'code': code,
          'redirect_uri': _redirectUri.toString(),
          'code_verifier': codeVerifier,
        },
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final expiresIn = data['expires_in'];
        final expiration = expiresIn != null
            ? DateTime.now().add(
                Duration(
                  seconds: expiresIn is int
                      ? expiresIn
                      : int.parse(expiresIn.toString()),
                ),
              )
            : null;
        final scopes = data['scope'] != null
            ? (data['scope'] as String).split(' ')
            : <String>[];

        final credentials = oauth2.Credentials(
          data['access_token'],
          refreshToken: data['refresh_token'],
          tokenEndpoint: _tokenEndpoint,
          expiration: expiration,
          scopes: scopes,
          idToken: data['id_token'],
        );

        await _storage.write(
          key: 'onedrive_credentials',
          value: credentials.toJson(),
        );
        
        await prefs.remove('onedrive_pkce_verifier');
      }
    } catch (e) {
      debugPrint("OneDrive Web Token Exchange Error: $e");
    }
  }

  Future<bool> isLoggedIn() async {
    await _handleWebRedirect();
    
    if (_client != null && !_client!.credentials.isExpired) {
      return true;
    }
    // Attempt to read from secure storage
    final savedCredsStr = await _storage.read(key: 'onedrive_credentials');
    if (savedCredsStr != null) {
      final credentials = oauth2.Credentials.fromJson(savedCredsStr);
      if (!credentials.isExpired || credentials.canRefresh) {
        return true;
      }
    }
    return false;
  }

  Future<void> logout() async {
    _client = null;
    await _storage.delete(key: 'onedrive_credentials');
  }

  Future<List<FileItem>> getDirectoryContents(
    String folderId, {
    bool interactive = false,
    bool isRetry = false,
  }) async {
    if (_client == null || _client!.credentials.isExpired) {
      final authSuccess = await authenticate(interactive: interactive);
      if (!authSuccess) {
        throw NotConnectedException("Not connected to OneDrive");
      }
    }

    try {
      final String url = folderId == 'root'
          ? 'https://graph.microsoft.com/v1.0/me/drive/root/children'
          : 'https://graph.microsoft.com/v1.0/me/drive/items/$folderId/children';

      final response = await _client!.get(Uri.parse(url));

      if (response.statusCode == 401) {
        throw Exception("Invalid token or credentials");
      }

      if (response.statusCode != 200) {
        throw Exception("Failed to load OneDrive directory: ${response.body}");
      }

      final data = jsonDecode(response.body);
      final List<dynamic> items = data['value'] ?? [];

      return items.map((f) {
        final isDir = f['folder'] != null;
        return FileItem(
          id: f['id'] ?? '',
          name: f['name'] ?? 'Unknown',
          isDirectory: isDir,
          size: f['size'] ?? 0,
          modifiedAt: f['lastModifiedDateTime'] != null
              ? DateTime.parse(f['lastModifiedDateTime'])
              : null,
          systemType: FileSystemType.onedrive,
        );
      }).toList();
    } catch (e) {
      final errorStr = e.toString().toLowerCase();
      if (!isRetry &&
          (errorStr.contains('401') ||
              errorStr.contains('invalid') ||
              errorStr.contains('credential') ||
              errorStr.contains('token'))) {
        await logout();
        return getDirectoryContents(folderId, interactive: true, isRetry: true);
      }
      rethrow;
    }
  }

  Future<Map<String, int>> getStorageSpace() async {
    if (_client == null || _client!.credentials.isExpired) {
      final success = await authenticate();
      if (!success) throw Exception("Authentication failed");
    }

    final response = await _client!.get(
      Uri.parse('https://graph.microsoft.com/v1.0/me/drive'),
    );
    if (response.statusCode != 200) {
      return {'total': 0, 'used': 0, 'available': 0};
    }

    final data = jsonDecode(response.body);
    final quota = data['quota'];
    if (quota != null) {
      final total = quota['total'] ?? 0;
      final used = quota['used'] ?? 0;
      final totalInt = total is int ? total : (int.tryParse(total.toString()) ?? 0);
      final usedInt = used is int ? used : (int.tryParse(used.toString()) ?? 0);
      final availableInt = totalInt > 0 ? max(0, totalInt - usedInt) : 0;
      return {
        'total': totalInt,
        'used': usedInt,
        'available': availableInt,
      };
    }

    return {'total': 0, 'used': 0, 'available': 0};
  }

  Future<Map<String, dynamic>?> getFileMetadata(
    String filename,
    String folderId, {
    bool interactive = true,
  }) async {
    if (_client == null || _client!.credentials.isExpired) {
      final success = await authenticate(interactive: interactive);
      if (!success) throw NotConnectedException("Not connected to OneDrive");
    }

    final encodedName = encodePathSegment(filename);
    final String url = folderId == 'root'
        ? 'https://graph.microsoft.com/v1.0/me/drive/root:/$encodedName'
        : 'https://graph.microsoft.com/v1.0/me/drive/items/$folderId:/$encodedName';

    final response = await _client!.get(Uri.parse(url));
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return {
        'id': data['id'],
        'modifiedTime': DateTime.parse(data['lastModifiedDateTime']),
      };
    }
    return null;
  }

  Future<void> uploadFileAsBytes(
    Uint8List bytes,
    String filename,
    String parentFolderId, {
    bool overwrite = false,
    bool interactive = true,
  }) async {
    if (_client == null || _client!.credentials.isExpired) {
      final success = await authenticate(interactive: interactive);
      if (!success) throw Exception("Authentication failed");
    }

    const simpleLimitBytes = 4 * 1024 * 1024; // 4 MB

    if (bytes.length <= simpleLimitBytes) {
      final encodedName = encodePathSegment(filename);
      final url = parentFolderId == 'root'
          ? 'https://graph.microsoft.com/v1.0/me/drive/root:/$encodedName:/content'
          : 'https://graph.microsoft.com/v1.0/me/drive/items/$parentFolderId:/$encodedName:/content';

      final response = await _client!.put(
        Uri.parse(url),
        headers: {'Content-Type': 'application/octet-stream'},
        body: bytes,
      );

      if (response.statusCode != 200 && response.statusCode != 201) {
        throw Exception(
          'Failed to upload file to OneDrive as bytes: ${response.body}',
        );
      }
    } else {
      await _uploadLargeFile(bytes, filename, parentFolderId);
    }
  }

  Future<void> _uploadLargeFile(
    Uint8List bytes,
    String filename,
    String parentFolderId,
  ) async {
    final encodedName = encodePathSegment(filename);
    final sessionUrl = parentFolderId == 'root'
        ? 'https://graph.microsoft.com/v1.0/me/drive/root:/$encodedName:/createUploadSession'
        : 'https://graph.microsoft.com/v1.0/me/drive/items/$parentFolderId:/$encodedName:/createUploadSession';

    final sessionResponse = await _client!.post(
      Uri.parse(sessionUrl),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'item': {'@microsoft.graph.conflictBehavior': 'replace'},
      }),
    );

    if (sessionResponse.statusCode != 200) {
      throw Exception('Failed to create OneDrive upload session: ${sessionResponse.body}');
    }

    final sessionData = jsonDecode(sessionResponse.body);
    final uploadUrl = sessionData['uploadUrl'] as String?;
    if (uploadUrl == null) {
      throw Exception('No uploadUrl returned from OneDrive session.');
    }

    const chunkSize = 32 * 320 * 1024; // 10,485,760 bytes (multiple of 320 KiB required by MS Graph)
    int offset = 0;
    final totalSize = bytes.length;

    while (offset < totalSize) {
      final end = (offset + chunkSize).clamp(0, totalSize);
      final chunk = bytes.sublist(offset, end);
      final contentRange = 'bytes $offset-${end - 1}/$totalSize';

      final chunkResponse = await http.put(
        Uri.parse(uploadUrl),
        headers: {
          'Content-Range': contentRange,
          'Content-Length': chunk.length.toString(),
          'Content-Type': 'application/octet-stream',
        },
        body: chunk,
      );

      if (chunkResponse.statusCode != 200 &&
          chunkResponse.statusCode != 201 &&
          chunkResponse.statusCode != 202) {
        throw Exception(
          'OneDrive chunk upload failed at offset $offset: ${chunkResponse.body}',
        );
      }
      offset = end;
    }
  }

  Future<void> uploadFile(
    String localPath,
    String parentFolderId, {
    bool overwrite = false,
  }) async {
    if (_client == null || _client!.credentials.isExpired) {
      final success = await authenticate();
      if (!success) throw Exception("Authentication failed");
    }

    final file = io.File(localPath);
    final filename = file.uri.pathSegments.last;
    final encodedName = encodePathSegment(filename);

    // Graph API endpoint: PUT /me/drive/items/{parent-id}:/{filename}:/content
    String url = parentFolderId == 'root'
        ? 'https://graph.microsoft.com/v1.0/me/drive/root:/$encodedName:/content'
        : 'https://graph.microsoft.com/v1.0/me/drive/items/$parentFolderId:/$encodedName:/content';

    String targetFilename = filename;
    if (!overwrite) {
      // If we shouldn't overwrite, check if it exists and append a counter if needed
      // For OneDrive, it's easier to just use the auto-rename behavior of conflict resolution.
      // But simple PUT doesn't support @microsoft.graph.conflictBehavior directly.
      // We will just do a check
      int counter = 1;
      while (true) {
        final encodedTarget = encodePathSegment(targetFilename);
        final checkUrl = parentFolderId == 'root'
            ? 'https://graph.microsoft.com/v1.0/me/drive/root:/$encodedTarget'
            : 'https://graph.microsoft.com/v1.0/me/drive/items/$parentFolderId:/$encodedTarget';
        final res = await _client!.get(Uri.parse(checkUrl));
        if (res.statusCode == 404) {
          url = parentFolderId == 'root'
              ? 'https://graph.microsoft.com/v1.0/me/drive/root:/$encodedTarget:/content'
              : 'https://graph.microsoft.com/v1.0/me/drive/items/$parentFolderId:/$encodedTarget:/content';
          break;
        }
        final extIndex = filename.lastIndexOf('.');
        if (extIndex != -1) {
          targetFilename =
              '${filename.substring(0, extIndex)} ($counter)${filename.substring(extIndex)}';
        } else {
          targetFilename = '$filename ($counter)';
        }
        counter++;
      }
    }

    final bytes = await file.readAsBytes();
    if (bytes.length <= 4 * 1024 * 1024) {
      final response = await _client!.put(
        Uri.parse(url),
        headers: {'Content-Type': 'application/octet-stream'},
        body: bytes,
      );

      if (response.statusCode != 201 && response.statusCode != 200) {
        throw Exception("OneDrive upload failed: ${response.body}");
      }
    } else {
      await _uploadLargeFile(bytes, targetFilename, parentFolderId);
    }
  }

  Future<Uint8List> downloadFileAsBytes(String fileId, {bool interactive = true}) async {
    if (_client == null || _client!.credentials.isExpired) {
      final success = await authenticate(interactive: interactive);
      if (!success) throw Exception("Authentication failed");
    }

    final String metadataUrl =
        'https://graph.microsoft.com/v1.0/me/drive/items/$fileId';
    final metadataResponse = await _client!.get(Uri.parse(metadataUrl));

    if (metadataResponse.statusCode != 200) {
      throw Exception(
        "OneDrive download failed (metadata): ${metadataResponse.body}",
      );
    }

    final data = jsonDecode(metadataResponse.body);
    final downloadUrl = data['@microsoft.graph.downloadUrl'];

    if (downloadUrl == null) {
      throw Exception("Could not find download URL for file");
    }

    // We do not use _client here because sending a Bearer token to Azure Storage causes a 400/401 error
    final fileResponse = await http.get(Uri.parse(downloadUrl));
    if (fileResponse.statusCode != 200) {
      throw Exception(
        "OneDrive download failed (file): ${fileResponse.statusCode}",
      );
    }

    return fileResponse.bodyBytes;
  }

  Future<void> downloadFile(String fileId, String savePath) async {
    if (_client == null || _client!.credentials.isExpired) {
      final success = await authenticate();
      if (!success) throw Exception("Authentication failed");
    }

    // 1. Get the download URL from the item's metadata
    final String metadataUrl =
        'https://graph.microsoft.com/v1.0/me/drive/items/$fileId';
    final metadataResponse = await _client!.get(Uri.parse(metadataUrl));

    if (metadataResponse.statusCode != 200) {
      throw Exception(
        "OneDrive download failed (metadata): ${metadataResponse.body}",
      );
    }

    final data = jsonDecode(metadataResponse.body);
    final downloadUrl = data['@microsoft.graph.downloadUrl'];

    if (downloadUrl == null) {
      throw Exception("No download URL found for item.");
    }

    // 2. Download from the unauthenticated, pre-signed URL using a standard HTTP client
    // (We do not use _client here because sending a Bearer token to Azure Storage causes a 400/401 error)
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(downloadUrl));
      final streamedResponse = await client.send(request);

      if (streamedResponse.statusCode != 200) {
        throw Exception(
          "OneDrive download failed: ${streamedResponse.statusCode}",
        );
      }

      final file = io.File(savePath);
      final sink = file.openWrite();
      try {
        await streamedResponse.stream.pipe(sink);
      } catch (_) {
        if (file.existsSync()) {
          try {
            file.deleteSync();
          } catch (_) {}
        }
        rethrow;
      }
    } finally {
      client.close();
    }
  }

  Future<String> createFolder(String parentId, String name) async {
    if (_client == null || _client!.credentials.isExpired) {
      final success = await authenticate();
      if (!success) throw Exception("Authentication failed");
    }

    final String url = parentId == 'root'
        ? 'https://graph.microsoft.com/v1.0/me/drive/root/children'
        : 'https://graph.microsoft.com/v1.0/me/drive/items/$parentId/children';

    final response = await _client!.post(
      Uri.parse(url),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'name': name,
        'folder': {},
        '@microsoft.graph.conflictBehavior': 'rename',
      }),
    );

    if (response.statusCode != 201) {
      throw Exception("OneDrive create folder failed: ${response.body}");
    }
    final data = jsonDecode(response.body);
    return data['id'];
  }

  Future<void> renameItem(String fileId, String newName) async {
    if (_client == null || _client!.credentials.isExpired) {
      final success = await authenticate();
      if (!success) throw Exception("Authentication failed");
    }

    final String url =
        'https://graph.microsoft.com/v1.0/me/drive/items/$fileId';
    final response = await _client!.patch(
      Uri.parse(url),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'name': newName}),
    );

    if (response.statusCode != 200) {
      throw Exception("OneDrive rename failed: ${response.body}");
    }
  }

  Future<void> moveItems(List<String> fileIds, String destFolderId) async {
    if (_client == null || _client!.credentials.isExpired) {
      final success = await authenticate();
      if (!success) throw Exception("Authentication failed");
    }

    for (final fileId in fileIds) {
      final String url =
          'https://graph.microsoft.com/v1.0/me/drive/items/$fileId';
      final response = await _client!.patch(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'parentReference': {'id': destFolderId},
        }),
      );

      if (response.statusCode != 200) {
        throw Exception("OneDrive move failed: ${response.body}");
      }
    }
  }

  Future<void> copyItems(List<String> fileIds, String destFolderId) async {
    if (_client == null || _client!.credentials.isExpired) {
      final success = await authenticate();
      if (!success) throw Exception("Authentication failed");
    }

    for (final fileId in fileIds) {
      final String url =
          'https://graph.microsoft.com/v1.0/me/drive/items/$fileId/copy';
      final response = await _client!.post(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'parentReference': {'id': destFolderId},
        }),
      );

      if (response.statusCode != 202 && response.statusCode != 200) {
        throw Exception("OneDrive copy failed: ${response.body}");
      }
    }
  }

  Future<void> trashItems(List<String> fileIds) async {
    if (_client == null || _client!.credentials.isExpired) {
      final success = await authenticate();
      if (!success) throw Exception("Authentication failed");
    }

    // Graph API DELETE on drive items moves them to the recycle bin
    for (final id in fileIds) {
      final String url = 'https://graph.microsoft.com/v1.0/me/drive/items/$id';
      final response = await _client!.delete(Uri.parse(url));
      if (response.statusCode != 204) {
        throw Exception("OneDrive delete failed for $id: ${response.body}");
      }
    }
  }

  Future<List<String>> shareItems(List<String> fileIds) async {
    if (_client == null || _client!.credentials.isExpired) {
      final success = await authenticate();
      if (!success) throw Exception("Authentication failed");
    }

    List<String> links = [];
    for (final id in fileIds) {
      final String url =
          'https://graph.microsoft.com/v1.0/me/drive/items/$id/createLink';
      final response = await _client!.post(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'type': 'view', 'scope': 'anonymous'}),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = jsonDecode(response.body);
        if (data['link'] != null && data['link']['webUrl'] != null) {
          links.add(data['link']['webUrl']);
        }
      } else {
        throw Exception("OneDrive share failed for $id: ${response.body}");
      }
    }
    return links;
  }
}
