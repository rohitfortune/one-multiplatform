import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:image_picker/image_picker.dart';
import 'package:one/features/cards/domain/scanned_card_data.dart';
import 'package:one/features/cards/services/card_scanner_service.dart';
import 'package:one/features/cards/presentation/scanner/camera_card_scanner_sheet.dart';

class MockCardScannerService extends Mock implements CardScannerService {}

class FakeXFile extends Fake implements XFile {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(FakeXFile());
  });

  group('CameraCardScannerSheet coverage', () {
    late Directory tempDir;
    late MockCardScannerService mockScanner;
    const cameraChannel = MethodChannel('plugins.flutter.io/camera');
    const pickerChannel = MethodChannel('plugins.flutter.io/image_picker');

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('cam_scan_');
      mockScanner = MockCardScannerService();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(cameraChannel, (call) async {
        if (call.method == 'availableCameras') {
          return <dynamic>[];
        }
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(cameraChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pickerChannel, null);
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('handles empty camera list and gallery scan error & success',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final imgFile = File(p.join(tempDir.path, 'card.jpg'))
        ..writeAsBytesSync([1, 2, 3]);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pickerChannel, (call) async {
        if (call.method == 'pickImage') {
          return imgFile.path;
        }
        return null;
      });

      when(() => mockScanner.isPlatformSupported).thenReturn(true);
      when(() => mockScanner.scanImage(any()))
          .thenAnswer((_) async => const ScannedCardData());

      ScannedCardData? poppedResult;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardScannerServiceProvider.overrideWithValue(mockScanner),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    poppedResult = await CameraCardScannerSheet.show(ctx);
                  },
                  child: const Text('Open Scanner'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Scanner'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('camera', findRichText: true).evaluate().isNotEmpty ||
            find.textContaining('Camera', findRichText: true).evaluate().isNotEmpty,
        isTrue,
      );

      // Tap gallery button -> empty scan result -> status message
      await tester.tap(find.byIcon(Icons.photo_library_rounded).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.text(
          'Could not clearly read card. Hold steady and ensure good lighting.',
        ),
        findsOneWidget,
      );
      // Let status timer expire
      await tester.pump(const Duration(seconds: 4));

      // Now return a valid card -> pops sheet with result
      when(() => mockScanner.scanImage(any())).thenAnswer(
        (_) async => const ScannedCardData(
          cardNumber: '4111222233334444',
          expiryDate: '12/29',
        ),
      );
      await tester.tap(find.byIcon(Icons.photo_library_rounded).first);
      await tester.pumpAndSettle();

      expect(poppedResult?.cardNumber, '4111222233334444');
    });
  });
}
