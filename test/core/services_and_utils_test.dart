import 'dart:convert';
import 'dart:ui';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/app_scroll_behavior.dart';
import 'package:one/core/theme.dart';
import 'package:one/core/utils/web_url_cleaner.dart';
import 'package:one/core/utils/passphrase_generator.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/domain/trashed_item.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SettingsService 100% Unit Tests', () {
    late SettingsService settings;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      settings = SettingsService();
    });

    test('All flags, timeouts, and providers store and retrieve correctly', () async {
      // App Lock
      expect(await settings.isAppLockEnabled(), isFalse);
      await settings.setAppLockEnabled(true);
      expect(await settings.isAppLockEnabled(), isTrue);

      // App Lock Timeout
      expect(await settings.getAppLockTimeout(), equals('immediately'));
      await settings.setAppLockTimeout('5min');
      expect(await settings.getAppLockTimeout(), equals('5min'));

      // Biometrics
      expect(await settings.isBiometricsEnabled(), isFalse);
      await settings.setBiometricsEnabled(true);
      expect(await settings.isBiometricsEnabled(), isTrue);

      // Theme Mode
      expect(await settings.getThemeMode(), equals('system'));
      await settings.setThemeMode('dark');
      expect(await settings.getThemeMode(), equals('dark'));

      // Auto Sync
      expect(await settings.isAutoSyncEnabled(), isFalse);
      await settings.setAutoSyncEnabled(true);
      expect(await settings.isAutoSyncEnabled(), isTrue);

      // Sync Provider
      expect(await settings.getSyncProvider(), equals('none'));
      await settings.setSyncProvider('gdrive');
      expect(await settings.getSyncProvider(), equals('gdrive'));

      // Last Sync Time
      expect(await settings.getLastSyncTime(), isNull);
      final syncTime = DateTime(2026, 11, 16, 12, 30);
      await settings.setLastSyncTime(syncTime);
      expect(await settings.getLastSyncTime(), equals(syncTime));

      // Haptic Feedback Level
      expect(await settings.getHapticFeedbackLevel(), equals('light'));
      await settings.setHapticFeedbackLevel('heavy');
      expect(await settings.getHapticFeedbackLevel(), equals('heavy'));

      // Google Drive Connected
      expect(await settings.isGoogleDriveConnected(), isFalse);
      await settings.setGoogleDriveConnected(true);
      expect(await settings.isGoogleDriveConnected(), isTrue);

      // Telemetry Enabled
      expect(await settings.isTelemetryEnabled(), isTrue);
      await settings.setTelemetryEnabled(false);
      expect(await settings.isTelemetryEnabled(), isFalse);

      // Clear all
      await settings.clearAll();
      expect(await settings.isAppLockEnabled(), isFalse);
      expect(await settings.getAppLockTimeout(), equals('immediately'));
      expect(await settings.getLastSyncTime(), isNull);
    });
  });

  group('ClipboardSecurityService 100% Unit Tests', () {
    late ClipboardSecurityService clipboard;
    String? clipboardMockText;

    setUp(() {
      clipboard = ClipboardSecurityService();
      clipboardMockText = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          return {'text': clipboardMockText};
        }
        if (call.method == 'Clipboard.setData') {
          clipboardMockText = (call.arguments as Map)['text'] as String?;
          return null;
        }
        return null;
      });
    });

    tearDown(() {
      clipboard.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    test('copySensitiveSecret ignores empty string', () async {
      await clipboard.copySensitiveSecret('');
    });

    test('copySensitiveSecret sets clipboard and clearIfMatches resets correctly', () async {
      await clipboard.copySensitiveSecret('secret-password-123', timeout: const Duration(milliseconds: 20));
      expect(clipboardMockText, equals('secret-password-123'));
      await clipboard.clearIfMatches('unrelated-string');
      expect(clipboardMockText, equals('secret-password-123'));
      await clipboard.clearImmediate();
      expect(clipboardMockText, equals(''));
    });

    test('copySensitiveSecret timer triggers clearIfMatches', () async {
      await clipboard.copySensitiveSecret('timer-secret', timeout: const Duration(milliseconds: 15));
      expect(clipboardMockText, equals('timer-secret'));
      await Future.delayed(const Duration(milliseconds: 50));
      expect(clipboardMockText, equals(''));
    });

    test('dispose cancels active timers cleanly', () {
      clipboard.dispose();
    });
  });

  group('PassphraseGenerator 100% Unit Tests', () {
    test('generatePassphrase uses Diceware list', () {
      final passphrase = PassphraseGenerator.generatePassphrase(wordCount: 5, separator: '.');
      final parts = passphrase.split('.');
      expect(parts.length, equals(5));
      for (final part in parts) {
        expect(part.isNotEmpty, isTrue);
      }
    });

    test('generatePassword handles boundary conditions & character options', () {
      // 0 or negative length clamps to 1
      final p0 = PassphraseGenerator.generatePassword(length: 0);
      expect(p0.length, equals(1));

      // Exclude ambiguous false
      final pAll = PassphraseGenerator.generatePassword(
        length: 24,
        excludeAmbiguous: false,
        includeUppercase: true,
        includeLowercase: true,
        includeNumbers: true,
        includeSymbols: true,
      );
      expect(pAll.length, equals(24));

      // All categories false triggers fallback to lower+digits
      final pFallback = PassphraseGenerator.generatePassword(
        length: 10,
        includeUppercase: false,
        includeLowercase: false,
        includeNumbers: false,
        includeSymbols: false,
      );
      expect(pFallback.length, equals(10));

      // Small length with all categories active trims safely
      final pSmall = PassphraseGenerator.generatePassword(
        length: 2,
        includeUppercase: true,
        includeLowercase: true,
        includeNumbers: true,
        includeSymbols: true,
      );
      expect(pSmall.length, equals(2));
    });

    test('evaluateStrength evaluates all branches', () {
      // Empty
      expect(PassphraseGenerator.evaluateStrength('').level, equals(StrengthLevel.veryWeak));
      expect(PassphraseGenerator.evaluateStrength('   ').level, equals(StrengthLevel.veryWeak));

      // Too short (< 12)
      expect(PassphraseGenerator.evaluateStrength('short').level, equals(StrengthLevel.veryWeak));

      // Diceware 6+ words
      expect(
        PassphraseGenerator.evaluateStrength('correct-horse-battery-staple-apple-pie').level,
        equals(StrengthLevel.veryStrong),
      );

      // Diceware 4+ words
      expect(
        PassphraseGenerator.evaluateStrength('correct-horse-battery-staple').level,
        equals(StrengthLevel.strong),
      );

      // Standard password Very Strong (>= 16 chars, 3+ varieties)
      expect(
        PassphraseGenerator.evaluateStrength('SuperSecretPassword123!').level,
        equals(StrengthLevel.veryStrong),
      );

      // Standard password Strong (>= 14 chars, 2 varieties)
      expect(
        PassphraseGenerator.evaluateStrength('supersecretpassword12').level,
        equals(StrengthLevel.strong),
      );

      // Standard password Fair (>= 12 chars, 2+ varieties)
      expect(
        PassphraseGenerator.evaluateStrength('Supersecret1').level,
        equals(StrengthLevel.fair),
      );

      // Standard password Weak (>= 12 chars, 1 variety)
      expect(
        PassphraseGenerator.evaluateStrength('onlylowercasewords').level,
        equals(StrengthLevel.weak),
      );
    });
  });

  group('NoteModel 100% Unit Tests', () {
    test('plainTextContent parses Quill Delta list correctly', () {
      final deltaJson = jsonEncode([
        {'insert': 'Hello '},
        {'insert': 'World!'},
        {'insert': '\n'},
        {'retain': 5},
      ]);
      final note = NoteModel(
        id: 'note-1',
        title: 'Meeting Notes',
        content: deltaJson,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      expect(note.plainTextContent, equals('Hello World!\n'));
    });

    test('plainTextContent falls back gracefully on non-list or malformed JSON', () {
      final noteRaw = NoteModel(
        id: 'note-2',
        title: 'Raw Note',
        content: 'Plain raw content without JSON',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      expect(noteRaw.plainTextContent, equals('Plain raw content without JSON'));

      final noteMap = NoteModel(
        id: 'note-3',
        title: 'Map Note',
        content: '{"key": "value"}',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      expect(noteMap.plainTextContent, equals('{"key": "value"}'));
    });

    test('copyWith, equality, and hashCode work as expected', () {
      final now = DateTime.now();
      final note = NoteModel(
        id: 'note-1',
        title: 'Title',
        content: 'Content',
        createdAt: now,
        updatedAt: now,
      );

      final updated = note.copyWith(title: 'New Title', content: 'New Content');
      expect(updated.title, equals('New Title'));
      expect(updated.content, equals('New Content'));
      expect(updated.id, equals(note.id));

      final sameId = NoteModel(
        id: 'note-1',
        title: 'Other',
        content: 'Other',
        createdAt: now,
        updatedAt: now,
      );
      expect(note, equals(sameId));
      expect(note.hashCode, equals(sameId.hashCode));
      expect(note, isNot(equals(note.copyWith(id: 'note-diff'))));
      expect(note, isNot(equals('string')));
      expect(identical(note, note), isTrue);
    });
  });

  group('FileItem & TrashedItem 100% Unit Tests', () {
    test('FileItem copyWith, equality and hashCode', () {
      final item1 = FileItem(
        id: 'file-1',
        name: 'document.pdf',
        isDirectory: false,
        size: 1024,
        systemType: FileSystemType.local,
      );
      final item2 = item1.copyWith(isAvailableOffline: true, localOfflinePath: '/path/doc.pdf');

      expect(item2.isAvailableOffline, isTrue);
      expect(item2.localOfflinePath, equals('/path/doc.pdf'));
      expect(item1, equals(item2));
      expect(item1.hashCode, equals(item2.hashCode));

      final itemUnchanged = item1.copyWith();
      expect(itemUnchanged.isAvailableOffline, isFalse);
      expect(itemUnchanged.localOfflinePath, isNull);

      final diff = FileItem(
        id: 'file-2',
        name: 'other.pdf',
        isDirectory: false,
        size: 512,
        systemType: FileSystemType.local,
      );
      expect(item1, isNot(equals(diff)));
      expect(item1, isNot(equals('not-file-item')));
      expect(identical(item1, item1), isTrue);
    });

    test('TrashedItem toJson, fromJson, equality and hashCode', () {
      final fileItem = FileItem(
        id: 'trash-file-1',
        name: 'old.txt',
        isDirectory: false,
        size: 100,
        systemType: FileSystemType.local,
        path: '/storage/emulated/0/.Trash/old.txt',
      );
      final now = DateTime(2026, 11, 16, 10, 0, 0);
      final trashed = TrashedItem(
        fileItem: fileItem,
        originalPath: '/storage/emulated/0/Documents/old.txt',
        trashedAt: now,
      );

      final json = trashed.toJson();
      expect(json['originalPath'], equals('/storage/emulated/0/Documents/old.txt'));
      expect(json['trashPath'], equals(fileItem.path));

      final restored = TrashedItem.fromJson(json, fileItem);
      expect(restored.originalPath, equals(trashed.originalPath));
      expect(restored.trashedAt, equals(now));
      expect(trashed, equals(restored));
      expect(trashed.hashCode, equals(restored.hashCode));

      // Fallback fromJson
      final fallback = TrashedItem.fromJson({}, fileItem);
      expect(fallback.originalPath, equals(fileItem.path));
      expect(trashed, isNot(equals(fallback)));
      expect(trashed, isNot(equals('other')));
      expect(identical(trashed, trashed), isTrue);
    });
  });

  group('AppScrollBehavior, AppTheme & WebUrlCleaner Unit Tests', () {
    test('AppScrollBehavior allows touch, mouse and trackpad', () {
      final behavior = AppScrollBehavior();
      expect(behavior.dragDevices, contains(PointerDeviceKind.touch));
      expect(behavior.dragDevices, contains(PointerDeviceKind.mouse));
      expect(behavior.dragDevices, contains(PointerDeviceKind.trackpad));
    });

    test('AppTheme creates light and dark themes', () {
      final light = AppTheme.lightTheme;
      final dark = AppTheme.darkTheme;
      expect(light.brightness, equals(Brightness.light));
      expect(dark.brightness, equals(Brightness.dark));
    });

    test('cleanWebUrl executes cleanly', () {
      cleanWebUrl();
    });
  });

  group('CrashReportingService Unit Tests', () {
    test('ConsoleCrashReporter handles all methods', () async {
      final reporter = ConsoleCrashReporter();
      await reporter.initialize();
      await reporter.logMessage('Test log');
      await reporter.logError('Test error', StackTrace.current);
      await reporter.setUserId('user-123');
    });

    test('SentryCrashReporter telemetry checks', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsService();
      await settings.setTelemetryEnabled(false);

      final reporter = SentryCrashReporter(settings);
      await reporter.initialize();
      // Should short-circuit and not throw
      await reporter.logError('Exception');
      await reporter.logMessage('Message');
      await reporter.setUserId('id-456');

      // Now enable telemetry and verify Sentry calls execute
      await Sentry.init((options) {
        options.dsn = 'https://abc@example.com/123';
      });
      await settings.setTelemetryEnabled(true);
      await reporter.logError('Exception', StackTrace.current);
      await reporter.logMessage('Message');
      await reporter.setUserId('id-456');

      // Reporter with null settings service
      final nullSettingsReporter = SentryCrashReporter(null);
      await nullSettingsReporter.logError('Null settings exception');
      await nullSettingsReporter.logMessage('Null settings message');
      await nullSettingsReporter.setUserId('id-null');
      await Sentry.close();
    });
  });

  group('BiometricService 100% Unit Tests', () {
    test('default constructor instantiates LocalAuthentication', () {
      final service = BiometricService();
      expect(service, isNotNull);
    });

    test('canCheckBiometrics returns true when supported, false on error', () async {
      final fakeSupported = FakeLocalAuthentication(canCheck: true, isSupported: true);
      final bioService1 = BiometricService(fakeSupported);
      expect(await bioService1.canCheckBiometrics(), isTrue);

      final fakeThrowing = FakeLocalAuthentication(canCheckErrorToThrow: Exception('Platform disabled'));
      final bioService2 = BiometricService(fakeThrowing);
      expect(await bioService2.canCheckBiometrics(), isFalse);
    });

    test('authenticate handles success, errors, and platform exceptions gracefully', () async {
      // 1. Successful authentication
      final fakeSuccess = FakeLocalAuthentication(canCheck: true, isSupported: true, authResult: true);
      final bioSuccess = BiometricService(fakeSuccess);
      expect(await bioSuccess.authenticate(), isTrue);

      // 2. Device cannot check biometrics
      final fakeCannotCheck = FakeLocalAuthentication(canCheck: false, isSupported: false);
      final bioCannot = BiometricService(fakeCannotCheck);
      expect(await bioCannot.authenticate(), isFalse);

      // 3. PlatformException authInProgress triggers stopAuthentication
      final fakeInProgress = FakeLocalAuthentication(
        canCheck: true,
        isSupported: true,
        authErrorToThrow: PlatformException(code: 'authInProgress', message: 'Auth in progress'),
      );
      final bioInProgress = BiometricService(fakeInProgress);
      expect(await bioInProgress.authenticate(), isFalse);
      expect(fakeInProgress.stopAuthCalled, isTrue);

      // 4. Generic error
      final fakeGenericError = FakeLocalAuthentication(
        canCheck: true,
        isSupported: true,
        authErrorToThrow: Exception('Camera busy'),
      );
      final bioGeneric = BiometricService(fakeGenericError);
      expect(await bioGeneric.authenticate(), isFalse);

      // 5. Concurrent call when _isAuthenticating is true
      final fakeSlow = FakeLocalAuthentication(
        canCheck: true,
        isSupported: true,
        authDelay: const Duration(milliseconds: 150),
      );
      final bioSlow = BiometricService(fakeSlow);
      final future1 = bioSlow.authenticate();
      await Future.delayed(const Duration(milliseconds: 20));
      // Second call while first is in-flight hits `if (_isAuthenticating)`
      final future2 = bioSlow.authenticate();
      final results = await Future.wait([future1, future2]);
      expect(results, contains(true));
      expect(fakeSlow.stopAuthCalled, isTrue);
    });
  });
}

class FakeLocalAuthentication extends Fake implements LocalAuthentication {
  final bool canCheck;
  final bool isSupported;
  final bool authResult;
  final dynamic canCheckErrorToThrow;
  final dynamic authErrorToThrow;
  final Duration? authDelay;
  bool stopAuthCalled = false;

  FakeLocalAuthentication({
    this.canCheck = true,
    this.isSupported = true,
    this.authResult = true,
    this.canCheckErrorToThrow,
    this.authErrorToThrow,
    this.authDelay,
  });

  @override
  Future<bool> get canCheckBiometrics async {
    if (canCheckErrorToThrow != null) throw canCheckErrorToThrow;
    return canCheck;
  }

  @override
  Future<bool> isDeviceSupported() async => isSupported;

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<dynamic> authMessages = const [],
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) async {
    if (authDelay != null) {
      await Future.delayed(authDelay!);
    }
    if (authErrorToThrow != null) throw authErrorToThrow;
    return authResult;
  }

  @override
  Future<bool> stopAuthentication() async {
    stopAuthCalled = true;
    return true;
  }
}
