import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:one/features/cards/presentation/cards_list_screen.dart';
import 'package:one/features/notes/presentation/widgets/pdf_embed_builder.dart';
import 'package:one/features/notes/presentation/widgets/video_embed_builder.dart';

class _MockMediaStorageService extends Mock implements MediaStorageService {}

class _MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class _MockCardsRepo extends Mock implements CardsRepository {}

class _MockClipboard extends Mock implements ClipboardSecurityService {}

class _MockSyncNotifier extends Mock implements SyncNotifier {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(File(''));
  });

  group('PdfEmbedBuilder & PdfAttachmentWidget', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('pdf_embed_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets('PdfEmbedBuilder renders PdfAttachmentWidget and error state', (tester) async {
      final pdfFile = File(p.join(tempDir.path, 'doc.pdf'))
        ..writeAsBytesSync([1, 2, 3]);

      final mockMedia = _MockMediaStorageService();
      final mockMp = _MockMasterPasswordService();
      when(() => mockMp.activeKey).thenReturn(null);
      when(() => mockMedia.resolveMediaFile('doc.pdf'))
          .thenAnswer((_) async => pdfFile);
      when(() => mockMedia.getDecryptedFile(pdfFile, key: null))
          .thenAnswer((_) async => pdfFile);

      final builder = PdfEmbedBuilder();
      expect(builder.key, 'pdf');

      final node = Embed(Embeddable('pdf', 'doc.pdf'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaStorageServiceProvider.overrideWithValue(mockMedia),
            masterPasswordServiceProvider.overrideWithValue(mockMp),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => builder.build(
                  ctx,
                  EmbedContext(
                    controller: QuillController.basic(),
                    node: node,
                    readOnly: true,
                    inline: false,
                    textStyle: const TextStyle(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(PdfAttachmentWidget), findsOneWidget);

      // Tap open & share buttons (mocking method channels so they don't hang)
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('open_filex'),
        (call) async => '{"type":0,"message":"done"}',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => null,
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(const MethodChannel('open_filex'), null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/share'),
          null,
        );
      });

      await tester.tap(find.byType(PdfAttachmentWidget));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.share));
      await tester.pump();

      // Error state
      when(() => mockMedia.resolveMediaFile('bad.pdf'))
          .thenThrow(Exception('missing'));
      final badNode = Embed(Embeddable('pdf', 'bad.pdf'));
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            mediaStorageServiceProvider.overrideWithValue(mockMedia),
            masterPasswordServiceProvider.overrideWithValue(mockMp),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => builder.build(
                  ctx,
                  EmbedContext(
                    controller: QuillController.basic(),
                    node: badNode,
                    readOnly: true,
                    inline: false,
                    textStyle: const TextStyle(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Failed to load PDF'), findsOneWidget);
    });
  });

  group('VideoEmbedBuilder & VideoPlayerWidget', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('vid_embed_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets('VideoEmbedBuilder renders VideoPlayerWidget and error state', (tester) async {
      final vidFile = File(p.join(tempDir.path, 'clip.mp4'))
        ..writeAsBytesSync([1, 2, 3]);

      final mockMedia = _MockMediaStorageService();
      final mockMp = _MockMasterPasswordService();
      when(() => mockMp.activeKey).thenReturn(null);
      when(() => mockMedia.resolveMediaFile('clip.mp4'))
          .thenAnswer((_) async => vidFile);
      when(() => mockMedia.getDecryptedFile(vidFile, key: null))
          .thenAnswer((_) async => vidFile);

      final builder = VideoEmbedBuilder();
      expect(builder.key, 'video');

      final node = Embed(Embeddable('video', 'clip.mp4'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaStorageServiceProvider.overrideWithValue(mockMedia),
            masterPasswordServiceProvider.overrideWithValue(mockMp),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => builder.build(
                  ctx,
                  EmbedContext(
                    controller: QuillController.basic(),
                    node: node,
                    readOnly: true,
                    inline: false,
                    textStyle: const TextStyle(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(VideoPlayerWidget), findsOneWidget);

      // Error state
      when(() => mockMedia.resolveMediaFile('bad.mp4'))
          .thenThrow(Exception('missing'));
      final badNode = Embed(Embeddable('video', 'bad.mp4'));
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            mediaStorageServiceProvider.overrideWithValue(mockMedia),
            masterPasswordServiceProvider.overrideWithValue(mockMp),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => builder.build(
                  ctx,
                  EmbedContext(
                    controller: QuillController.basic(),
                    node: badNode,
                    readOnly: true,
                    inline: false,
                    textStyle: const TextStyle(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Failed to load video'), findsOneWidget);
    });
  });

  group('CardsListScreen', () {
    testWidgets('renders empty, search, and populated card with actions', (tester) async {
      final mockRepo = _MockCardsRepo();
      final mockClip = _MockClipboard();
      final mockSync = _MockSyncNotifier();
      final card = PaymentCardModel(
        id: 'c1',
        title: 'Sapphire',
        cardholderName: 'ALICE',
        cardNumber: '4111111111111234',
        expiryDate: '12/30',
        cvv: '999',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      List<PaymentCardModel> currentCards = [];
      when(() => mockRepo.getAllCards()).thenAnswer((_) async => currentCards);
      when(() => mockRepo.deleteCard(any())).thenAnswer((_) async {});
      when(() => mockClip.copySensitiveSecret(any())).thenAnswer((_) async {});
      when(() => mockSync.syncNow()).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardsRepositoryProvider.overrideWithValue(mockRepo),
            clipboardSecurityServiceProvider.overrideWithValue(mockClip),
            syncNotifierProvider.overrideWith((ref) => mockSync),
          ],
          child: const MaterialApp(home: CardsListScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No payment cards'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'none');
      await tester.pumpAndSettle();
      expect(find.text('No results found'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      currentCards = [card];
      final container = ProviderScope.containerOf(
        tester.element(find.byType(CardsListScreen)),
      );
      await container.read(cardsProvider.notifier).loadCards();
      await tester.pumpAndSettle();

      expect(find.text('Sapphire'), findsOneWidget);

      // Long press -> Delete dialog
      await tester.longPress(find.text('Sapphire'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Card'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      verify(() => mockRepo.deleteCard('c1')).called(1);
    });
  });
}
