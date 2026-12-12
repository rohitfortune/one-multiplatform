import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/notes/presentation/widgets/video_embed_builder.dart';

class FakeVideoPlayerPlatform extends Fake
    with MockPlatformInterfaceMixin
    implements VideoPlayerPlatform {
  final StreamController<VideoEvent> _events =
      StreamController<VideoEvent>.broadcast();
  bool playing = false;
  int createCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> init() async {}

  @override
  Future<int?> create(DataSource dataSource) async {
    createCalls++;
    return createCalls;
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    createCalls++;
    return createCalls;
  }

  @override
  Future<void> dispose(int textureId) async {
    disposeCalls++;
  }

  @override
  Future<void> setLooping(int textureId, bool looping) async {}

  @override
  Future<void> setVolume(int textureId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int textureId, double speed) async {}

  @override
  Future<void> setPreventsDisplaySleepDuringVideoPlayback(
    int textureId,
    bool preventsDisplaySleep,
  ) async {}

  @override
  Future<void> play(int textureId) async {
    playing = true;
    _events.add(
      VideoEvent(
        eventType: VideoEventType.isPlayingStateUpdate,
        isPlaying: true,
      ),
    );
  }

  @override
  Future<void> pause(int textureId) async {
    playing = false;
    _events.add(
      VideoEvent(
        eventType: VideoEventType.isPlayingStateUpdate,
        isPlaying: false,
      ),
    );
  }

  @override
  Future<Duration> getPosition(int textureId) async =>
      const Duration(seconds: 2);

  @override
  Future<void> seekTo(int textureId, Duration position) async {}

  @override
  Stream<VideoEvent> videoEventsFor(int textureId) {
    Future.microtask(() {
      _events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 10),
          size: const Size(320, 240),
        ),
      );
    });
    return _events.stream;
  }

  @override
  Widget buildView(int textureId) => const SizedBox(width: 320, height: 240);

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox(width: 320, height: 240);
}

class MockCrashReportingService extends Mock implements CrashReportingService {}

class FakeGoogleSignInPlatform extends GoogleSignInPlatform
    with MockPlatformInterfaceMixin {
  final StreamController<AuthenticationEvent> eventsController =
      StreamController<AuthenticationEvent>.broadcast();
  Object? errorOnAuth;
  bool signedOut = false;

  @override
  Stream<AuthenticationEvent> get authenticationEvents =>
      eventsController.stream;

  @override
  Future<void> init(InitParameters params) async {}

  @override
  Future<AuthenticationResults?> attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) async {
    if (errorOnAuth != null) throw errorOnAuth!;
    return null;
  }

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async {
    if (errorOnAuth != null) throw errorOnAuth!;
    throw UnimplementedError();
  }

  @override
  Future<void> signOut(SignOutParams params) async {
    signedOut = true;
  }

  @override
  Future<void> disconnect(DisconnectParams params) async {}

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async =>
      null;

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async =>
      null;

  @override
  bool supportsAuthenticate() => true;

  @override
  bool authorizationRequiresUserInteraction() => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VideoPlayerWidget initialized, controls, didUpdateWidget & share', () {
    late Directory tempDir;
    late VideoPlayerPlatform originalPlatform;
    late FakeVideoPlayerPlatform fakePlatform;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('vid_player_b50_');
      originalPlatform = VideoPlayerPlatform.instance;
      fakePlatform = FakeVideoPlayerPlatform();
      VideoPlayerPlatform.instance = fakePlatform;
    });

    tearDown(() {
      VideoPlayerPlatform.instance = originalPlatform;
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('initializes, toggles play/pause, updates file, and shares',
        (tester) async {
      const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(shareChannel, (_) async => 'success');
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(shareChannel, null);
      });

      final file1 = File(p.join(tempDir.path, 'clip1.mp4'))
        ..writeAsBytesSync([1, 2, 3]);
      final file2 = File(p.join(tempDir.path, 'clip2.mp4'))
        ..writeAsBytesSync([4, 5, 6]);
      final missing = File(p.join(tempDir.path, 'missing.mp4'));

      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: VideoPlayerWidget(file: file1))),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Play & Pause
      expect(find.byIcon(Icons.play_circle_filled), findsOneWidget);
      await tester.tap(find.byIcon(Icons.play_circle_filled));
      await tester.pump(const Duration(milliseconds: 100));
      expect(fakePlatform.playing, isTrue);

      await tester.tap(find.byIcon(Icons.pause_circle_filled));
      await tester.pump(const Duration(milliseconds: 100));
      expect(fakePlatform.playing, isFalse);

      // Share existing video
      await tester.tap(find.byIcon(Icons.share));
      await tester.pump(const Duration(milliseconds: 100));

      // didUpdateWidget with different file path
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: VideoPlayerWidget(file: file2))),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(fakePlatform.createCalls, 2);

      // Share missing video
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: VideoPlayerWidget(file: missing))),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byIcon(Icons.share));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text('Video file is not available. Please re-open the note.'),
        findsOneWidget,
      );
    });
  });

  group('GDriveService auth error branches', () {
    late FakeGoogleSignInPlatform fakeSignIn;
    late GoogleSignInPlatform origSignIn;
    late GDriveService gdrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      origSignIn = GoogleSignInPlatform.instance;
      fakeSignIn = FakeGoogleSignInPlatform();
      GoogleSignInPlatform.instance = fakeSignIn;
      final mockCrash = MockCrashReportingService();
      when(() => mockCrash.logMessage(any())).thenAnswer((_) async {});
      gdrive = GDriveService(
        SettingsService(),
        mockCrash,
      );
    });

    tearDown(() {
      GoogleSignInPlatform.instance = origSignIn;
    });

    test('authenticate handles insufficient_scopes, 401, and user cancel', () async {
      fakeSignIn.errorOnAuth = Exception('insufficient_scopes');
      await expectLater(
        gdrive.authenticate(interactive: true),
        throwsException,
      );
      expect(fakeSignIn.signedOut, isTrue);

      fakeSignIn.errorOnAuth = Exception('invalid_grant 401');
      await expectLater(
        gdrive.authenticate(interactive: true, isRetry: true),
        throwsException,
      );

      fakeSignIn.errorOnAuth = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
      );
      expect(await gdrive.authenticate(interactive: true), isFalse);
    });
  });
}
