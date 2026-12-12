import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:one/core/haptic_splash_factory.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/crypto_service.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/ui/screens/splash_screen.dart';
import 'package:one/ui/screens/user_manual_screen.dart';
import 'package:one/ui/widgets/cloud_icons.dart';
import 'package:one/ui/widgets/google_sign_in_button_stub.dart';

class _FakeSecureStorage extends FlutterSecureStorage {
  final Map<String, String> _storage = {};
  _FakeSecureStorage() : super();

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _storage.remove(key);
    } else {
      _storage[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    return _storage[key];
  }

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    _storage.remove(key);
  }
}

class _MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class _FailingCryptoService extends CryptoService {
  @override
  Future<void> encryptFileStream(
    File source,
    File target,
    SecretKey key, {
    void Function(int bytesProcessed, int totalBytes)? onProgress,
  }) async {
    await target.writeAsBytes([1, 2, 3]);
    throw StateError('encrypt failed');
  }

  @override
  Future<void> decryptFileStream(
    File source,
    File target,
    SecretKey key, {
    void Function(int bytesProcessed, int totalBytes)? onProgress,
  }) async {
    await target.writeAsBytes([1, 2, 3]);
    throw StateError('decrypt failed');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('HapticSplashFactory', () {
    testWidgets('triggers haptics for light, heavy, and off', (tester) async {
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          calls.add(call.arguments.toString());
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      for (final level in ['light', 'heavy', 'off']) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(level),
            theme: ThemeData(
              splashFactory: HapticSplashFactory(InkSplash.splashFactory, level),
            ),
            home: Scaffold(
              body: Center(
                child: InkWell(
                  onTap: () {},
                  child: const SizedBox(width: 100, height: 50, child: Text('Tap')),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Tap'));
        await tester.pumpAndSettle();
      }

      expect(calls, contains('HapticFeedbackType.selectionClick'));
      expect(calls, contains('HapticFeedbackType.heavyImpact'));
    });
  });

  group('Non-const widget & stub coverage', () {
    testWidgets('UserManualScreen, GDriveIcon, OneDriveIcon, and web button stub', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                GDriveIcon(size: 20),
                OneDriveIcon(size: 20),
                buildWebGoogleSignInButton(onPressed: () {}),
              ],
            ),
          ),
        ),
      );
      expect(find.byType(GDriveIcon), findsOneWidget);
      expect(find.byType(OneDriveIcon), findsOneWidget);

      await tester.pumpWidget(MaterialApp(home: UserManualScreen()));
      expect(find.text('User Manual'), findsOneWidget);
    });
  });

  group('SplashScreen', () {
    testWidgets('updates authStateProvider when setup is true and false', (tester) async {
      for (final isSetup in [true, false]) {
        final mockMp = _MockMasterPasswordService();
        when(() => mockMp.isSetup()).thenAnswer((_) async => isSetup);

        final container = ProviderContainer(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMp),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            key: ValueKey(isSetup),
            container: container,
            child: const MaterialApp(home: SplashScreen()),
          ),
        );
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
        expect(container.read(authStateProvider), AuthState.unauthenticated);
      }
    });
  });

  group('CryptoService & SecretKeyService edge cases', () {
    test('deriveHexKey returns 64-char hex string', () async {
      final crypto = CryptoService();
      final hex = await crypto.deriveHexKey('passphrase', List.filled(32, 7));
      expect(hex.length, 64);
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(hex), isTrue);
    });

    test('SecretKeyService throws on invalid length, invalid char, and clears key', () async {
      final storage = _FakeSecureStorage();
      final service = SecretKeyService(storage: storage);

      expect(
        () => service.encodeToCrockford(Uint8List(15)),
        throwsArgumentError,
      );
      expect(
        () => service.decodeFromCrockford('A' * 25 + '!'),
        throwsFormatException,
      );

      await service.generateAndSaveSecretKey();
      expect(await service.getSecretKey(), isNotNull);
      await service.clearSecretKey();
      expect(await service.getSecretKey(), isNull);
    });
  });

  group('MediaStorageService', () {
    late Directory tempRoot;
    late Directory docsDir;
    late Directory tmpDir;
    late MediaStorageService service;
    late CryptoService crypto;
    late SecretKey key;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('media_storage_test_');
      docsDir = Directory(p.join(tempRoot.path, 'docs'))..createSync();
      tmpDir = Directory(p.join(tempRoot.path, 'tmp'))..createSync();
      crypto = CryptoService();
      service = MediaStorageService(crypto);
      key = SecretKey(List.generate(32, (i) => i));

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async {
          if (call.method == 'getApplicationDocumentsDirectory') {
            return docsDir.path;
          }
          if (call.method == 'getTemporaryDirectory') {
            return tmpDir.path;
          }
          return null;
        },
      );
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('saveMediaFile encrypts file, reports progress, and cleans up on error', () async {
      final src = File(p.join(tempRoot.path, 'photo.png'));
      await src.writeAsBytes([10, 20, 30, 40]);

      int lastProcessed = 0;
      final savedPath = await service.saveMediaFile(
        src,
        key: key,
        onProgress: (done, total) => lastProcessed = done,
      );
      expect(await File(savedPath).exists(), isTrue);
      expect(savedPath.endsWith('.png.enc'), isTrue);
      expect(lastProcessed, greaterThan(0));

      final failingService = MediaStorageService(_FailingCryptoService());
      await expectLater(
        () => failingService.saveMediaFile(src, key: key),
        throwsStateError,
      );
      // Only the first saved file should exist; failed target was cleaned up
      final mediaFiles = (await service.getMediaDirectory()).listSync();
      expect(mediaFiles.length, 1);
    });

    test('resolveMediaFile handles file://, media://, existing and fallback paths', () async {
      final direct = File(p.join(tempRoot.path, 'direct.txt'));
      await direct.writeAsString('hi');

      expect((await service.resolveMediaFile('file://${direct.path}')).path, direct.path);
      expect((await service.resolveMediaFile('media://${direct.path}')).path, direct.path);

      final fallback = await service.resolveMediaFile('media://missing.png.enc');
      expect(fallback.path, p.join(docsDir.path, 'Media', 'missing.png.enc'));
    });

    test('getDecryptedFile decrypts, caches, handles missing & error cleanup, and clears', () async {
      final src = File(p.join(tempRoot.path, 'note.txt'));
      await src.writeAsString('secret media');
      final savedPath = await service.saveMediaFile(src, key: key);
      final savedFile = File(savedPath);

      final dec1 = await service.getDecryptedFile(savedFile, key: key);
      expect(await dec1.readAsString(), 'secret media');

      // Second call hits cache
      final dec2 = await service.getDecryptedFile(savedFile, key: key);
      expect(dec2.path, dec1.path);

      // Missing encrypted file throws FileSystemException
      final missing = File(p.join(docsDir.path, 'Media', 'nonexistent.txt.enc'));
      await expectLater(
        () => service.getDecryptedFile(missing, key: key),
        throwsA(isA<FileSystemException>()),
      );

      // Failing decrypt cleans up partial decrypted file
      await dec1.delete();
      final failingService = MediaStorageService(_FailingCryptoService());
      await expectLater(
        () => failingService.getDecryptedFile(savedFile, key: key),
        throwsStateError,
      );
      expect(await dec1.exists(), isFalse);

      // clearDecryptedTempMedia & clearAllMedia
      await service.getDecryptedFile(savedFile, key: key);
      await service.clearDecryptedTempMedia();
      expect(Directory(p.join(tmpDir.path, 'OneDecryptedMedia')).existsSync(), isFalse);

      await service.clearAllMedia();
      expect(Directory(p.join(docsDir.path, 'Media')).existsSync(), isFalse);
    });
  });
}
