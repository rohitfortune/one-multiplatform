import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/features/notes/presentation/widgets/pdf_embed_builder.dart';
import 'package:one/features/notes/presentation/widgets/video_embed_builder.dart';

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class _FakeVideoPlatform104 extends VideoPlayerPlatform {
  @override
  Future<void> init() async {}

  @override
  Future<int?> create(DataSource dataSource) async => 1;

  @override
  Future<void> dispose(int textureId) async {}

  @override
  Future<void> setLooping(int textureId, bool looping) async {}

  @override
  Future<void> play(int textureId) async {}

  @override
  Future<void> pause(int textureId) async {}

  @override
  Future<void> setVolume(int textureId, double volume) async {}

  @override
  Future<void> seekTo(int textureId, Duration position) async {}

  @override
  Future<Duration> getPosition(int textureId) async => Duration.zero;

  @override
  Stream<VideoEvent> videoEventsFor(int textureId) => Stream.value(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 5),
          size: Size.zero, // aspectRatio == 0 -> triggers line 231 fallback (16/9)
        ),
      );

  @override
  Widget buildView(int textureId) => const SizedBox.shrink();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 104: PdfEmbed & VideoEmbed direct gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap104_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => 'success',
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        null,
      );
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'PdfAttachmentWidget direct Share PDF inside SizedBox.shrink hits MediaQuery origin (120-123)',
      (tester) async {
        final pdfFile = File(p.join(tempDir.path, 's.pdf'))
          ..writeAsBytesSync([1, 2, 3]);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox.shrink(
                child: PdfAttachmentWidget(file: pdfFile),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final shareBtn = find.ancestor(
          of: find.byTooltip('Share PDF'),
          matching: find.byType(IconButton),
        );
        tester.widget<IconButton>(shareBtn).onPressed!();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'VideoEmbedBuilder zero aspectRatio (line 231) & direct Share Video inside SizedBox.shrink (172-175)',
      (tester) async {
        VideoPlayerPlatform.instance = _FakeVideoPlatform104();

        final vidFile = File(p.join(tempDir.path, 'v.mp4'))
          ..writeAsBytesSync([1, 2, 3]);
        final mockMedia = MockMediaStorageService();
        final mockMaster = MockMasterPasswordService();
        when(() => mockMaster.activeKey).thenReturn(null);
        when(() => mockMedia.resolveMediaFile('v.mp4'))
            .thenAnswer((_) async => vidFile);
        when(() => mockMedia.getDecryptedFile(vidFile, key: null))
            .thenAnswer((_) async => vidFile);

        final builder = VideoEmbedBuilder();
        final controller = QuillController.basic();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              mediaStorageServiceProvider.overrideWithValue(mockMedia),
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => SizedBox.shrink(
                    child: builder.build(
                      ctx,
                      EmbedContext(
                        controller: controller,
                        node: Embed(Embeddable('video', 'v.mp4')),
                        readOnly: true,
                        inline: false,
                        textStyle: const TextStyle(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final shareBtn = find.ancestor(
          of: find.byTooltip('Share Video'),
          matching: find.byType(IconButton),
        );
        expect(shareBtn, findsOneWidget);
        tester.widget<IconButton>(shareBtn).onPressed!();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        controller.dispose();
      },
    );
  });
}
