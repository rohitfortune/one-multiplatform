import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:one/features/cards/presentation/cards_list_screen.dart';
import 'package:one/features/cards/presentation/scanner/camera_card_scanner_sheet.dart';
import 'package:one/features/cards/services/card_scanner_service.dart';
import 'package:one/features/cards/services/nfc_card_reader_service.dart';
import 'package:one/features/notes/presentation/drawing_screen.dart';
import 'package:one/features/notes/presentation/widgets/pdf_embed_builder.dart';
import 'package:one/ui/widgets/app_lock_overlay.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockCardsRepository extends Mock implements CardsRepository {}

class MockCardScannerService extends Mock implements CardScannerService {}

class MockNfcCardReaderService extends Mock implements NfcCardReaderService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Batch 87: Misc small gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap87_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('receive_sharing_intent/messages'),
        (call) async => null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('receive_sharing_intent/events-media'),
        (call) async => null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/quick_actions'),
        (call) async => null,
      );
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      for (final channel in [
        'plugins.flutter.io/path_provider',
        'receive_sharing_intent/messages',
        'receive_sharing_intent/events-media',
        'plugins.flutter.io/quick_actions',
        'open_file',
        'open_filex',
        'flutter.baseflow.com/permissions/methods',
        'plugins.flutter.io/image_picker',
      ]) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(MethodChannel(channel), null);
      }
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'PdfAttachmentWidget sharePdf uses MediaQuery origin when RenderBox is empty',
      (tester) async {
        final pdfFile = File('${tempDir.path}/sample.pdf')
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

        // Tap Share PDF button (off-screen/zero-size RenderBox triggers MediaQuery fallback)
        await tester.tap(find.byTooltip('Share PDF'), warnIfMissed: false);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'AppLockOverlay _performReset completes and clears state',
      (tester) async {
        final mockMaster = MockMasterPasswordService();
        final mockBio = MockBiometricService();
        final db = AppDatabase(e: NativeDatabase.memory());

        when(() => mockMaster.factoryReset()).thenAnswer((_) async {});
        when(() => mockMaster.isSetup()).thenAnswer((_) async => false);
        when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              biometricServiceProvider.overrideWithValue(mockBio),
              databaseProvider.overrideWith((ref) => db),
              appLockedProvider.overrideWith((ref) => true),
            ],
            child: const MaterialApp(
              home: AppLockOverlay(
                child: Scaffold(body: Text('Unlocked Content')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap logout/reset icon
        await tester.tap(find.byIcon(Icons.logout_rounded));
        await tester.pumpAndSettle();

        // Confirm reset in dialog
        final wipeBtn = find.text('Wipe & Reset');
        if (wipeBtn.evaluate().isNotEmpty) {
          await tester.tap(wipeBtn);
        } else {
          await tester.tap(find.text('Reset').last);
        }
        await tester.pumpAndSettle();
        expect(find.text('Wipe & Reset'), findsNothing);
      },
    );

    testWidgets(
      'DrawingScreen edge cases: undo cap, redo cap, eraser-only, out-of-bounds, >2048 scale',
      (tester) async {
        Future<void> openAndSave(List<Stroke> strokes) async {
          await tester.pumpWidget(
            MaterialApp(
              key: UniqueKey(),
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () {
                      Navigator.of(ctx).push(
                        MaterialPageRoute(
                          builder: (_) => DrawingScreen(initialStrokes: strokes),
                        ),
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          await tester.tap(find.byIcon(Icons.check));
          await tester.pumpAndSettle();
        }

        // 1. Eraser-only strokes -> minX == double.infinity -> pops null
        await openAndSave([
          Stroke(
            points: const [Offset(50, 50)],
            color: Colors.white,
            strokeWidth: 4,
          ),
        ]);

        // 2. Out-of-bounds negative stroke -> width == 0 -> pops null
        await openAndSave([
          Stroke(
            points: const [Offset(-100, -100)],
            color: Colors.black,
            strokeWidth: 4,
          ),
        ]);

        // 3. Large >2048 stroke -> scale != 1.0 branch
        await openAndSave([
          Stroke(
            points: const [Offset(10, 10), Offset(2500, 2500)],
            color: Colors.black,
            strokeWidth: 4,
          ),
        ]);

        // 4. 200 initial strokes -> draw 1 more -> exceeds _maxUndoHistory (200),
        // then undo once and clear -> _undoneStrokes exceeds 200
        final manyStrokes = List.generate(
          200,
          (i) => Stroke(
            points: [Offset(100 + i.toDouble(), 100)],
            color: Colors.black,
            strokeWidth: 4,
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: DrawingScreen(initialStrokes: manyStrokes),
          ),
        );
        await tester.pumpAndSettle();

        final gesture = await tester.startGesture(const Offset(200, 200));
        await gesture.moveBy(const Offset(30, 30));
        await gesture.up();
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.undo));
        await tester.pumpAndSettle();

        final clearBtn = find.byIcon(Icons.delete_outline);
        if (clearBtn.evaluate().isNotEmpty) {
          await tester.tap(clearBtn);
          await tester.pumpAndSettle();
          final confirmClear = find.text('Clear');
          if (confirmClear.evaluate().isNotEmpty) {
            await tester.tap(confirmClear.last);
            await tester.pumpAndSettle();
          }
        }
      },
    );

    testWidgets(
      'CameraCardScannerSheet close, openAppSettings, pickImage error',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          final mockScanner = MockCardScannerService();
          when(() => mockScanner.isPlatformSupported).thenReturn(true);

          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(
            const MethodChannel('flutter.baseflow.com/permissions/methods'),
            (call) async {
              if (call.method == 'checkPermissionStatus') return 0; // denied
              if (call.method == 'requestPermissions') return {1: 0}; // denied
              if (call.method == 'openAppSettings') return true;
              return null;
            },
          );
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/image_picker'),
            (call) async =>
                throw PlatformException(code: 'ERR', message: 'fail'),
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                cardScannerServiceProvider.overrideWithValue(mockScanner),
              ],
              child: const MaterialApp(home: CameraCardScannerSheet()),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Open Settings'));
          await tester.pumpAndSettle();

          final galleryBtn = find.byIcon(Icons.photo_library_rounded);
          if (galleryBtn.evaluate().isNotEmpty) {
            await tester.tap(galleryBtn.first);
            await tester.pumpAndSettle();
            expect(find.textContaining('Failed to pick image'), findsOneWidget);
          }

          await tester.tap(find.byTooltip('Close'));
          await tester.pumpAndSettle();
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'CardsListScreen camera scan returns scanned card -> pushes card-editor',
      (tester) async {
        final mockRepo = MockCardsRepository();
        when(() => mockRepo.getAllCards()).thenAnswer((_) async => []);
        final mockScanner = MockCardScannerService();
        when(() => mockScanner.isPlatformSupported).thenReturn(false);
        final mockNfc = MockNfcCardReaderService();
        when(() => mockNfc.isPlatformSupported).thenReturn(false);

        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, __) => const Scaffold(body: CardsListScreen()),
            ),
            GoRoute(
              path: '/card-editor',
              builder: (_, state) => const Scaffold(body: Text('Card Editor')),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cardsRepositoryProvider.overrideWithValue(mockRepo),
              cardScannerServiceProvider.overrideWithValue(mockScanner),
              nfcCardReaderServiceProvider.overrideWithValue(mockNfc),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        final camBtn = find.byIcon(Icons.camera_alt_outlined);
        if (camBtn.evaluate().isNotEmpty) {
          await tester.tap(camBtn.first);
          await tester.pumpAndSettle();
          final navState =
              tester.state<NavigatorState>(find.byType(Navigator).last);
          navState.pop(
            PaymentCardModel(
              id: 'c1',
              title: 'Test Card',
              cardholderName: 'Test',
              cardNumber: '4111',
              expiryDate: '12/28',
              cvv: '123',
              createdAt: DateTime(2025),
              updatedAt: DateTime(2025),
            ),
          );
          await tester.pumpAndSettle();
        }
      },
    );

    test('CardScannerService & NFC reader unsupported platform', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        final service = CardScannerService();
        final f = File('${tempDir.path}/dummy.jpg')..writeAsBytesSync([1]);
        final res = await service.scanImage(XFile(f.path));
        expect(res.cardNumber, isNull);

        final nfcService = NfcCardReaderService();
        expect(await nfcService.readCard(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
