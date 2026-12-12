import 'dart:async';
import 'dart:math' as math;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../../core/io_compat.dart' as io;
import '../domain/file_item.dart';
import '../../../core/services/settings_service.dart';
import '../../../core/services/crash_reporting_service.dart';

class NotConnectedException implements Exception {
  final String message;
  NotConnectedException(this.message);
  @override
  String toString() => message;
}

class GDriveService {
  final SettingsService _settingsService;
  final CrashReportingService _crashReportingService;

  GDriveService(this._settingsService, this._crashReportingService);

  final GoogleSignIn _googleSignIn = GoogleSignIn.instance;

  drive.DriveApi? _driveApi;
  Future<void>? _initFuture;
  String? _currentAccessToken;
  DateTime? _tokenAcquiredAt;
  static const Duration _tokenRefreshThreshold = Duration(minutes: 50);
  static const List<String> _driveScopes = [
    drive.DriveApi.driveScope,
    drive.DriveApi.driveFileScope,
    drive.DriveApi.driveAppdataScope,
  ];

  bool get isReady => _driveApi != null;
  final StreamController<GoogleSignInAccount?> _onCurrentUserChanged = StreamController.broadcast();
  Stream<GoogleSignInAccount?> get onCurrentUserChanged => _onCurrentUserChanged.stream;

  GoogleSignInAccount? _currentUser;

  /// Returns true if an error represents an expired or invalid OAuth access token.
  static bool isTokenExpiredError(dynamic e) {
    final errorStr = e.toString().toLowerCase();
    if (errorStr.contains('insufficient authentication scopes') ||
        errorStr.contains('insufficient_scopes')) {
      return false;
    }
    return errorStr.contains('invalid_token') ||
        errorStr.contains('access was denied') ||
        errorStr.contains('invalid_grant') ||
        errorStr.contains('401');
  }

  /// Safely escapes single quotes and backslashes for Google Drive API v3 queries
  static String escapeQueryTerm(String term) {
    return term.replaceAll(r'\', r'\\').replaceAll("'", r"\'");
  }
  
  Future<void> initialize() {
    if (_initFuture != null) return _initFuture!;
    
    _initFuture = () async {
      final webClientId = const String.fromEnvironment('GOOGLE_CLIENT_ID_WEB');
      final iosClientId = const String.fromEnvironment('GOOGLE_CLIENT_ID_IOS');

      String? clientIdToUse;
      String? serverClientIdToUse;

      if (kIsWeb) {
        clientIdToUse = webClientId.isEmpty ? null : webClientId;
      } else if (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS) {
        clientIdToUse = iosClientId.isEmpty ? null : iosClientId;
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        serverClientIdToUse = webClientId.isEmpty ? null : webClientId;
      }

      await _googleSignIn.initialize(
        clientId: clientIdToUse,
        serverClientId: serverClientIdToUse,
      );
      _googleSignIn.authenticationEvents.listen((event) {
        if (event is GoogleSignInAuthenticationEventSignIn) {
          _currentUser = event.user;
          _onCurrentUserChanged.add(event.user);
        } else if (event is GoogleSignInAuthenticationEventSignOut) {
          _currentUser = null;
          _driveApi = null;
          _currentAccessToken = null;
          _tokenAcquiredAt = null;
          _onCurrentUserChanged.add(null);
        }
      });
    }();
    return _initFuture!;
  }

  /// Returns true if an exception corresponds to user cancellation or back swipe during OAuth sign-in.
  static bool isUserCanceled(dynamic e) {
    if (e is GoogleSignInException &&
        e.code == GoogleSignInExceptionCode.canceled) {
      return true;
    }
    if (e is PlatformException) {
      final code = e.code.toLowerCase();
      if (code == 'sign_in_canceled' ||
          code == 'sign_in_cancelled' ||
          code == 'canceled' ||
          code == 'cancelled' ||
          code == '12501' ||
          code == '16') {
        return true;
      }
      final msg = e.message?.toLowerCase() ?? '';
      if (msg.contains('sign_in_canceled') ||
          msg.contains('12501') ||
          msg.contains('canceled by user') ||
          msg.contains('cancelled by user') ||
          msg.contains('user canceled') ||
          msg.contains('user cancelled')) {
        return true;
      }
    }
    final s = e.toString().toLowerCase();
    return s.contains('sign_in_canceled') ||
        s.contains('sign_in_cancelled') ||
        s.contains('12501') ||
        s.contains('canceled by user') ||
        s.contains('cancelled by user') ||
        s.contains('user canceled') ||
        s.contains('user cancelled') ||
        s.contains('sign_in_failed: 12501') ||
        s.contains('sign in canceled') ||
        s.contains('sign in cancelled');
  }

  void _setDriveClientFromAuthorization(
    GoogleSignInClientAuthorization authorization,
  ) {
    final httpClient = authorization.authClient(scopes: _driveScopes);
    _currentAccessToken = authorization.accessToken;
    _tokenAcquiredAt = DateTime.now().toUtc();
    _driveApi = drive.DriveApi(httpClient);
  }

  Future<void> _clearCachedToken() async {
    _driveApi = null;
    _tokenAcquiredAt = null;
    final token = _currentAccessToken;
    _currentAccessToken = null;
    if (token != null) {
      try {
        final authClient =
            _currentUser?.authorizationClient ?? _googleSignIn.authorizationClient;
        await authClient.clearAuthorizationToken(accessToken: token);
      } catch (e) {
        debugPrint("GDrive: clearAuthorizationToken error ignored: $e");
      }
    }
  }

  Future<bool> authenticate({
    bool interactive = false,
    bool isRetry = false,
    String? screenName,
  }) async {
    await initialize();

    try {
      if (_driveApi != null) {
        final isTokenFresh = _tokenAcquiredAt != null &&
            DateTime.now().toUtc().difference(_tokenAcquiredAt!) <
                _tokenRefreshThreshold;
        if (isTokenFresh) {
          return true;
        }
        await _clearCachedToken();
      }

      final isConnected = await _settingsService.isGoogleDriveConnected();
      if (!interactive && !isConnected) {
        return false;
      }

      GoogleSignInClientAuthorization? authorization;
      GoogleSignInAccount? account = _currentUser;

      if (account != null) {
        final authClient = account.authorizationClient;
        authorization = await authClient.authorizationForScopes(_driveScopes);
        if (authorization == null) {
          if (!interactive) {
            return false;
          }
          authorization = await authClient.authorizeScopes(_driveScopes);
        }
      } else {
        // Try silent authorization without invoking Credential Manager UI.
        if (isConnected) {
          authorization = await _googleSignIn.authorizationClient
              .authorizationForScopes(_driveScopes);
        }

        if (authorization == null) {
          if (!interactive) {
            return false;
          }
          if (kIsWeb) {
            throw Exception(
              "Please connect your Google Drive from the Settings screen first.",
            );
          }
          await _crashReportingService.logMessage(
            "GDrive: _googleSignIn.authenticate() called | flag: $isConnected | screen: ${screenName ?? 'Unknown'}",
          );
          account = await _googleSignIn.authenticate(scopeHint: _driveScopes);
          _currentUser = account;

          final authClient = account.authorizationClient;
          authorization =
              await authClient.authorizationForScopes(_driveScopes) ??
              await authClient.authorizeScopes(_driveScopes);
        }
      }

      _setDriveClientFromAuthorization(authorization);
      await _settingsService.setGoogleDriveConnected(true);
      return true;
    } catch (e) {
      if (isUserCanceled(e)) {
        debugPrint("GDrive: User canceled authentication flow.");
        return false;
      }
      final errorStr = e.toString().toLowerCase();
      if (errorStr.contains('insufficient authentication scopes') ||
          errorStr.contains('insufficient_scopes')) {
        await logout();
        throw Exception(
          "Access Denied: You must check ALL boxes to grant Google Drive permissions. Please try Syncing again.",
        );
      } else if (errorStr.contains('invalid_grant') || errorStr.contains('401')) {
        await logout();
        if (interactive && !isRetry) {
          // If interactive, try to authenticate again from scratch only once
          return await authenticate(interactive: true, isRetry: true);
        } else {
          throw Exception("Session expired. Please reconnect your Google Drive in Settings.");
        }
      }
      debugPrint("GDrive Auth Error: $e");
      if (!interactive) {
        return false;
      }
      throw Exception("Authentication failed: $e");
    }
  }

  Future<bool> isLoggedIn({String? screenName}) async {
    await initialize();
    try {
      if (_driveApi != null || _currentUser != null) return true;
      final isConnected = await _settingsService.isGoogleDriveConnected();
      if (!isConnected) return false;

      final authorization = await _googleSignIn.authorizationClient
          .authorizationForScopes(_driveScopes);
      if (authorization != null) {
        _setDriveClientFromAuthorization(authorization);
        return true;
      }
      return false;
    } catch (e) {
      debugPrint("GDrive isLoggedIn error: $e");
      return false;
    }
  }

  Future<void> logout() async {
    await _settingsService.setGoogleDriveConnected(false);
    _currentUser = null;
    _driveApi = null;
    _currentAccessToken = null;
    _tokenAcquiredAt = null;
    try {
      await _googleSignIn.signOut();
    } catch (e) {
      debugPrint("GDrive signOut error ignored: $e");
    }
    try {
      await _googleSignIn.disconnect();
    } catch (e) {
      debugPrint("GDrive disconnect error ignored: $e");
    }
  }

  Future<T> _executeWithAuthRetry<T>(
    Future<T> Function(drive.DriveApi api) operation, {
    bool interactive = false,
    String contextMessage = 'Google Drive Error',
  }) async {
    final authSuccess = await authenticate(interactive: interactive);
    if (!authSuccess || _driveApi == null) {
      throw NotConnectedException("Not connected to Google Drive");
    }

    try {
      return await operation(_driveApi!);
    } catch (e) {
      if (isTokenExpiredError(e)) {
        debugPrint(
          'GDrive: Access token expired/invalid ($contextMessage), refreshing token and retrying...',
        );
        await _clearCachedToken();
        final refreshed = await authenticate(
          interactive: interactive,
          isRetry: true,
        );
        if (refreshed && _driveApi != null) {
          try {
            return await operation(_driveApi!);
          } catch (retryErr) {
            await _handleDriveError(retryErr, contextMessage);
          }
        }
        if (!interactive) {
          throw NotConnectedException(
            "Google Drive session expired. Please tap Sync Now.",
          );
        }
        throw Exception(
          "Session expired. Please reconnect your Google Drive in Settings.",
        );
      }
      await _handleDriveError(e, contextMessage);
    }
  }

  Future<List<FileItem>> getDirectoryContents(
    String folderId, {
    bool interactive = false,
    bool isRetry = false,
    String? spaces,
  }) async {
    return _executeWithAuthRetry(
      (api) async {
        final fileList = await api.files.list(
          q: "'$folderId' in parents and trashed = false",
          $fields: "files(id, name, mimeType, size, modifiedTime)",
          orderBy: "folder, name",
          spaces:
              spaces ?? (folderId == 'appDataFolder' ? 'appDataFolder' : null),
        );

        final files = fileList.files ?? [];
        return files.map((f) {
          final isDir = f.mimeType == "application/vnd.google-apps.folder";
          return FileItem(
            id: f.id ?? '',
            name: f.name ?? 'Unknown',
            isDirectory: isDir,
            size: int.tryParse(f.size ?? '0') ?? 0,
            modifiedAt: f.modifiedTime,
            systemType: FileSystemType.gdrive,
          );
        }).toList();
      },
      interactive: interactive,
      contextMessage: 'Get Directory Contents Error',
    );
  }

  Future<Map<String, dynamic>?> getFileMetadata(
    String filename,
    String folderId, {
    bool interactive = false,
  }) async {
    return _executeWithAuthRetry(
      (api) async {
        final escapedFilename = escapeQueryTerm(filename);
        final query =
            "'$folderId' in parents and name = '$escapedFilename' and trashed = false";
        final fileList = await api.files.list(
          q: query,
          $fields: "files(id, modifiedTime)",
          orderBy: "modifiedTime desc",
          spaces: folderId == 'appDataFolder' ? 'appDataFolder' : null,
        );

        if (fileList.files != null && fileList.files!.isNotEmpty) {
          final file = fileList.files!.first;
          return {'id': file.id, 'modifiedTime': file.modifiedTime};
        }
        return null;
      },
      interactive: interactive,
      contextMessage: 'Get File Metadata Error',
    );
  }

  Future<void> uploadFileAsBytes(
    Uint8List bytes,
    String filename,
    String parentFolderId, {
    bool overwrite = false,
    bool interactive = false,
  }) async {
    return _executeWithAuthRetry(
      (api) async {
        if (overwrite) {
          final escapedFilename = escapeQueryTerm(filename);
          final query =
              "name = '$escapedFilename' and '$parentFolderId' in parents and trashed = false";
          final fileList = await api.files.list(
            q: query,
            $fields: "files(id)",
            spaces: parentFolderId == 'appDataFolder' ? 'appDataFolder' : null,
          );
          if (fileList.files != null && fileList.files!.isNotEmpty) {
            final fileId = fileList.files!.first.id!;
            final media =
                drive.Media(Stream.value(bytes.toList()), bytes.length);
            await api.files.update(drive.File(), fileId, uploadMedia: media);
            return;
          }
        }

        final file = drive.File()
          ..name = filename
          ..parents = [parentFolderId];

        final media = drive.Media(Stream.value(bytes.toList()), bytes.length);
        await api.files.create(file, uploadMedia: media);
      },
      interactive: interactive,
      contextMessage: 'Upload As Bytes Error',
    );
  }

  Future<void> uploadFile(
    io.File localFile,
    String parentFolderId, {
    bool overwrite = false,
    bool interactive = false,
  }) async {
    return _executeWithAuthRetry(
      (api) async {
        String baseName = localFile.uri.pathSegments
            .where((s) => s.isNotEmpty)
            .last;
        String name = baseName;
        String? existingFileId;

        // Check for existing files
        final escapedName = escapeQueryTerm(name);
        final query =
            "'$parentFolderId' in parents and name = '$escapedName' and trashed = false";
        final fileList = await api.files.list(
          q: query,
          $fields: "files(id)",
          spaces: parentFolderId == 'appDataFolder' ? 'appDataFolder' : null,
        );

        if (fileList.files != null && fileList.files!.isNotEmpty) {
          existingFileId = fileList.files!.first.id;
        }

        if (existingFileId != null && !overwrite) {
          int counter = 1;
          while (true) {
            final extIndex = baseName.lastIndexOf('.');
            if (extIndex != -1) {
              name =
                  '${baseName.substring(0, extIndex)} ($counter)${baseName.substring(extIndex)}';
            } else {
              name = '$baseName ($counter)';
            }

            final escapedDupName = escapeQueryTerm(name);
            final dupQuery =
                "'$parentFolderId' in parents and name = '$escapedDupName' and trashed = false";
            final dupList = await api.files.list(
              q: dupQuery,
              $fields: "files(id)",
              spaces:
                  parentFolderId == 'appDataFolder' ? 'appDataFolder' : null,
            );
            if (dupList.files == null || dupList.files!.isEmpty) {
              break; // Unique name found
            }
            counter++;
          }
        }

        final file = drive.File();
        file.name = name;

        final media = drive.Media(localFile.openRead(), localFile.lengthSync());

        if (existingFileId != null && overwrite) {
          await api.files.update(file, existingFileId, uploadMedia: media);
        } else {
          file.parents = [parentFolderId];
          await api.files.create(file, uploadMedia: media);
        }
      },
      interactive: interactive,
      contextMessage: 'Upload Error',
    );
  }

  Future<void> downloadFile(
    String fileId,
    String savePath, {
    bool interactive = false,
  }) async {
    return _executeWithAuthRetry(
      (api) async {
        final media =
            await api.files.get(
                  fileId,
                  downloadOptions: drive.DownloadOptions.fullMedia,
                )
                as drive.Media;

        final saveFile = io.File(savePath);
        final sink = saveFile.openWrite();
        try {
          await media.stream.pipe(sink);
        } catch (_) {
          try {
            await sink.close();
          } catch (_) {}
          if (saveFile.existsSync()) {
            try {
              saveFile.deleteSync();
            } catch (_) {}
          }
          rethrow;
        }
      },
      interactive: interactive,
      contextMessage: 'Download Error',
    );
  }

  Future<Uint8List> downloadFileAsBytes(
    String fileId, {
    bool interactive = false,
  }) async {
    return _executeWithAuthRetry(
      (api) async {
        final media =
            await api.files.get(
                  fileId,
                  downloadOptions: drive.DownloadOptions.fullMedia,
                )
                as drive.Media;

        final List<int> bytes = [];
        await for (final chunk in media.stream) {
          bytes.addAll(chunk);
        }
        return Uint8List.fromList(bytes);
      },
      interactive: interactive,
      contextMessage: 'Download As Bytes Error',
    );
  }

  Future<List<drive.Revision>> getFileRevisions(
    String fileId, {
    bool interactive = false,
  }) async {
    try {
      return await _executeWithAuthRetry(
        (api) async {
          final res = await api.revisions.list(fileId);
          return res.revisions ?? [];
        },
        interactive: interactive,
        contextMessage: 'List Revisions Error',
      );
    } catch (e) {
      debugPrint("List Revisions Error: $e");
      return [];
    }
  }

  Future<Uint8List> downloadRevisionAsBytes(
    String fileId,
    String revisionId, {
    bool interactive = false,
  }) async {
    return _executeWithAuthRetry(
      (api) async {
        final media = await api.revisions.get(
          fileId,
          revisionId,
          downloadOptions: drive.DownloadOptions.fullMedia,
        ) as drive.Media;

        final List<int> bytes = [];
        await for (final chunk in media.stream) {
          bytes.addAll(chunk);
        }
        return Uint8List.fromList(bytes);
      },
      interactive: interactive,
      contextMessage: 'Download Revision As Bytes Error',
    );
  }

  Future<String> createFolder(
    String parentId,
    String baseName, {
    bool interactive = false,
  }) async {
    return _executeWithAuthRetry(
      (api) async {
        String name = baseName;
        int counter = 1;
        while (true) {
          final escapedName = escapeQueryTerm(name);
          final query =
              "'$parentId' in parents and name = '$escapedName' and trashed = false and mimeType = 'application/vnd.google-apps.folder'";
          final fileList = await api.files.list(
            q: query,
            $fields: "files(id)",
            spaces: parentId == 'appDataFolder' ? 'appDataFolder' : null,
          );
          if (fileList.files == null || fileList.files!.isEmpty) {
            break;
          }
          name = '$baseName ($counter)';
          counter++;
        }

        final file = drive.File()
          ..name = name
          ..mimeType = 'application/vnd.google-apps.folder'
          ..parents = [parentId];

        final createdFile = await api.files.create(file);
        return createdFile.id!;
      },
      interactive: interactive,
      contextMessage: 'Create Folder Error',
    );
  }

  Future<void> trashFile(String fileId, {bool interactive = false}) async {
    return _executeWithAuthRetry(
      (api) async {
        final file = drive.File()..trashed = true;
        await api.files.update(file, fileId);
      },
      interactive: interactive,
      contextMessage: 'Trash File Error',
    );
  }

  Future<Map<String, int>> getStorageSpace({bool interactive = false}) async {
    return _executeWithAuthRetry(
      (api) async {
        final about = await api.about.get($fields: 'storageQuota');
        final quota = about.storageQuota;
        if (quota == null) return {'total': 0, 'used': 0, 'available': 0};

        final limit = int.tryParse(quota.limit ?? '0') ?? 0;
        final usage = int.tryParse(quota.usage ?? '0') ?? 0;
        final available = limit > 0 ? math.max(0, limit - usage) : 0;
        return {'total': limit, 'used': usage, 'available': available};
      },
      interactive: interactive,
      contextMessage: 'Get Storage Space Error',
    );
  }

  Future<void> renameItem(
    String fileId,
    String newName, {
    bool interactive = false,
  }) async {
    return _executeWithAuthRetry(
      (api) async {
        final file = drive.File()..name = newName;
        await api.files.update(file, fileId);
      },
      interactive: interactive,
      contextMessage: 'Rename Item Error',
    );
  }

  Future<void> moveItems(
    List<String> fileIds,
    String destFolderId, {
    bool interactive = false,
  }) async {
    return _executeWithAuthRetry(
      (api) async {
        for (final fileId in fileIds) {
          final currentFile =
              await api.files.get(fileId, $fields: 'parents') as drive.File;
          final currentParents = currentFile.parents?.join(',') ?? '';
          await api.files.update(
            drive.File(),
            fileId,
            addParents: destFolderId,
            removeParents: currentParents,
          );
        }
      },
      interactive: interactive,
      contextMessage: 'Move Items Error',
    );
  }

  Future<void> _copyFolder(
    drive.DriveApi api,
    String sourceFolderId,
    String destFolderId,
  ) async {
    final folder =
        await api.files.get(sourceFolderId, $fields: 'name') as drive.File;

    final newFolder = drive.File()
      ..name = folder.name
      ..mimeType = 'application/vnd.google-apps.folder'
      ..parents = [destFolderId];

    final createdFolder = await api.files.create(newFolder);
    final newFolderId = createdFolder.id!;

    String? pageToken;
    do {
      final fileList = await api.files.list(
        q: "'$sourceFolderId' in parents and trashed=false",
        spaces: 'drive',
        $fields: 'nextPageToken, files(id, name, mimeType)',
        pageToken: pageToken,
      );

      final children = fileList.files ?? [];
      for (final child in children) {
        if (child.mimeType == 'application/vnd.google-apps.folder') {
          await _copyFolder(api, child.id!, newFolderId);
        } else {
          final copyReq = drive.File()
            ..parents = [newFolderId]
            ..name = child.name;
          await api.files.copy(copyReq, child.id!);
        }
      }
      pageToken = fileList.nextPageToken;
    } while (pageToken != null);
  }

  Future<void> copyItems(
    List<String> fileIds,
    String destFolderId, {
    bool interactive = false,
  }) async {
    return _executeWithAuthRetry(
      (api) async {
        for (final fileId in fileIds) {
          final currentFile =
              await api.files.get(fileId, $fields: 'mimeType, name')
                  as drive.File;
          if (currentFile.mimeType == 'application/vnd.google-apps.folder') {
            await _copyFolder(api, fileId, destFolderId);
          } else {
            final copyReq = drive.File()
              ..parents = [destFolderId]
              ..name = currentFile.name;
            await api.files.copy(copyReq, fileId);
          }
        }
      },
      interactive: interactive,
      contextMessage: 'Copy Items Error',
    );
  }

  Future<void> trashItems(
    List<String> fileIds, {
    bool interactive = false,
  }) async {
    return _executeWithAuthRetry(
      (api) async {
        for (final id in fileIds) {
          final file = drive.File()..trashed = true;
          await api.files.update(file, id);
        }
      },
      interactive: interactive,
      contextMessage: 'Trash Items Error',
    );
  }

  Future<List<String>> shareItems(
    List<String> fileIds, {
    bool interactive = false,
  }) async {
    return _executeWithAuthRetry(
      (api) async {
        List<String> links = [];
        for (final fileId in fileIds) {
          final permission = drive.Permission()
            ..type = 'anyone'
            ..role = 'reader';

          await api.permissions.create(permission, fileId);

          final file = await api.files.get(fileId, $fields: 'webViewLink')
              as drive.File;
          if (file.webViewLink != null) {
            links.add(file.webViewLink!);
          }
        }
        return links;
      },
      interactive: interactive,
      contextMessage: 'Share Items Error',
    );
  }

  Future<Never> _handleDriveError(dynamic e, String contextMessage) async {
    final errorStr = e.toString().toLowerCase();

    if (errorStr.contains('insufficient authentication scopes') ||
        errorStr.contains('insufficient_scopes')) {
      await logout();
      throw Exception(
        "Access Denied: You must grant Google Drive permissions.",
      );
    }

    if (isTokenExpiredError(e)) {
      await logout();
      throw Exception("Session expired. Please reconnect your Google Drive in Settings.");
    }

    debugPrint('$contextMessage: $e');
    throw e;
  }
}
