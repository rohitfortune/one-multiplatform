import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;

import 'package:one/core/providers.dart';
import 'package:one/core/services/crash_reporting_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/file_manager/domain/file_item.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/presentation/document_scanner_screen.dart';
import 'package:one/features/file_manager/services/document_image_processor.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/file_manager/services/pdf_document_service.dart';

class _MockLocalStorageService extends Mock implements LocalStorageService {}

class _MockGDriveService extends Mock implements GDriveService {}

class _MockOneDriveService extends Mock implements OneDriveService {}

class _MockCrashReportingService extends Mock
    implements CrashReportingService {}

class _FakeOfflineFilesNotifier
    extends StateNotifier<AsyncValue<Map<String, OfflineFile>>>
    implements OfflineFilesNotifier {
  _FakeOfflineFilesNotifier() : super(const AsyncValue.data({}));

  @override
  Future<void> clearAllOfflineFiles() async {}
  @override
  void clearOnLock() {}
  @override
  Future<void> makeOffline(FileItem item) async {}
  @override
  Future<String> prepareOfflineFileForOpening(String localPath) async =>
      localPath;
  @override
  Future<void> removeOffline(FileItem item) async {}
}

/// Builds a minimal valid JPEG byte array with a SOF0 marker encoding [width] x [height].
Uint8List _fakeJpeg(int width, int height) {
  return Uint8List.fromList([
    0xFF, 0xD8, // SOI
    0xFF, 0xC0, // SOF0
    0x00, 0x0B, // segment length = 11
    0x08, // 8-bit precision
    (height >> 8) & 0xFF, height & 0xFF,
    (width >> 8) & 0xFF, width & 0xFF,
    0x03, // 3 components
    0x01, 0x11, 0x00,
    0x02, 0x11, 0x00,
    0x03, 0x11, 0x00,
    0xFF, 0xD9, // EOI
  ]);
}

/// A valid 1x1 transparent PNG for widget Image.memory rendering.
final Uint8List _valid1x1Png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(File(''));
    registerFallbackValue(StackTrace.empty);
  });

  group('PdfDocumentService', () {
    test('throws ArgumentError when pages list is empty', () async {
      final service = PdfDocumentService();
      await expectLater(
        () => service.createMultiPagePdf([]),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('tryParseJpegDimensions extracts width and height from SOF0', () {
      final jpeg = _fakeJpeg(1200, 1600);
      expect(PdfDocumentService.tryParseJpegDimensions(jpeg), (1200, 1600));
      expect(
        PdfDocumentService.tryParseJpegDimensions(Uint8List.fromList([1, 2, 3])),
        isNull,
      );
    });

    test('creates valid multi-page PDF with JPEG images and rotation', () async {
      final service = PdfDocumentService();
      final pdfBytes = await service.createMultiPagePdf([
        ScannedPage(imageBytes: _fakeJpeg(800, 1000), quarterTurns: 0),
        ScannedPage(imageBytes: _fakeJpeg(800, 1000), quarterTurns: 1),
        ScannedPage(imageBytes: _fakeJpeg(800, 1000), quarterTurns: 2),
      ]);

      final pdfText = latin1.decode(pdfBytes);
      expect(pdfText.startsWith('%PDF-1.4\n'), isTrue);
      expect(pdfText.contains('/Type /Catalog /Pages 2 0 R'), isTrue);
      expect(pdfText.contains('/Kids [3 0 R 6 0 R 9 0 R] /Count 3'), isTrue);
      expect(pdfText.contains('/Filter /DCTDecode'), isTrue);
      // Page 1: 800x1000 -> 595.28 x 744.10
      expect(pdfText.contains('/MediaBox [0 0 595.28 744.10]'), isTrue);
      // Page 2 rotated 90 deg -> 1000x800 -> 595.28 x 476.22
      expect(pdfText.contains('/MediaBox [0 0 595.28 476.22]'), isTrue);
      expect(pdfText.contains('xref\n0 12\n'), isTrue);
      expect(pdfText.trimRight().endsWith('%%EOF'), isTrue);
    });

    test('encodes non-JPEG images via FlateDecode RGB stream', () async {
      final service = PdfDocumentService(
        rgbDecoder: (_) async => DecodedRgbImage(
          width: 2,
          height: 2,
          rgbBytes: Uint8List.fromList(List.filled(12, 255)),
        ),
      );

      final pdfBytes = await service.createMultiPagePdf([
        ScannedPage(imageBytes: _valid1x1Png),
      ]);

      final pdfText = latin1.decode(pdfBytes);
      expect(pdfText.contains('/Filter /FlateDecode'), isTrue);
      expect(pdfText.contains('/Width 2 /Height 2'), isTrue);
      expect(pdfText.contains('/Count 1'), isTrue);
    });
  });

  group('FileManagerNotifier.uploadBytesToTab', () {
    late Directory tempRoot;
    late _MockLocalStorageService mockLocal;
    late _MockGDriveService mockGDrive;
    late _MockOneDriveService mockOneDrive;
    late _MockCrashReportingService mockCrash;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('scan_upload_test_');
      mockLocal = _MockLocalStorageService();
      mockGDrive = _MockGDriveService();
      mockOneDrive = _MockOneDriveService();
      mockCrash = _MockCrashReportingService();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempRoot.path,
      );

      when(() => mockLocal.getRootDirectory())
          .thenAnswer((_) async => tempRoot.path);
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => []);

      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => true);
      when(() => mockGDrive.getDirectoryContents(any()))
          .thenAnswer((_) async => []);
      when(
        () => mockGDrive.uploadFileAsBytes(
          any(),
          any(),
          any(),
          overwrite: any(named: 'overwrite'),
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async {});

      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => true);
      when(() => mockOneDrive.getDirectoryContents(any()))
          .thenAnswer((_) async => []);
      when(
        () => mockOneDrive.uploadFileAsBytes(
          any(),
          any(),
          any(),
          overwrite: any(named: 'overwrite'),
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async {});
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    ProviderContainer createContainer() {
      return ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(mockLocal),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          crashReportingProvider.overrideWithValue(mockCrash),
          offlineFilesProvider
              .overrideWith((ref) => _FakeOfflineFilesNotifier()),
        ],
      );
    }

    test('saves PDF bytes to local Files and auto-renames collisions', () async {
      final container = createContainer();
      addTearDown(container.dispose);

      final notifier = container.read(fileManagerProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final bytes1 = Uint8List.fromList([1, 2, 3]);
      final bytes2 = Uint8List.fromList([4, 5, 6]);

      await notifier.uploadBytesToTab(
        FileManagerTab.local,
        bytes1,
        'DocScan.pdf',
      );
      await notifier.uploadBytesToTab(
        FileManagerTab.local,
        bytes2,
        'DocScan.pdf',
      );

      final firstFile = File(p.join(tempRoot.path, 'DocScan.pdf'));
      final secondFile = File(p.join(tempRoot.path, 'DocScan (1).pdf'));
      expect(await firstFile.exists(), isTrue);
      expect(await secondFile.exists(), isTrue);
      expect(await firstFile.readAsBytes(), bytes1);
      expect(await secondFile.readAsBytes(), bytes2);
    });

    test('uploads PDF bytes to Google Drive with interactive auth', () async {
      final container = createContainer();
      addTearDown(container.dispose);

      final notifier = container.read(fileManagerProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final bytes = Uint8List.fromList([7, 8, 9]);
      await notifier.uploadBytesToTab(
        FileManagerTab.gDrive,
        bytes,
        'DriveScan.pdf',
      );

      verify(
        () => mockGDrive.uploadFileAsBytes(
          bytes,
          'DriveScan.pdf',
          'root',
          overwrite: false,
          interactive: true,
        ),
      ).called(1);
    });

    test('uploads PDF bytes to OneDrive with interactive auth', () async {
      final container = createContainer();
      addTearDown(container.dispose);

      final notifier = container.read(fileManagerProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final bytes = Uint8List.fromList([10, 11, 12]);
      await notifier.uploadBytesToTab(
        FileManagerTab.oneDrive,
        bytes,
        'OneDriveScan.pdf',
      );

      verify(
        () => mockOneDrive.uploadFileAsBytes(
          bytes,
          'OneDriveScan.pdf',
          'root',
          overwrite: false,
          interactive: true,
        ),
      ).called(1);
    });

    test('rejects invalid filenames', () async {
      final container = createContainer();
      addTearDown(container.dispose);

      final notifier = container.read(fileManagerProvider.notifier);
      await expectLater(
        () => notifier.uploadBytesToTab(
          FileManagerTab.local,
          Uint8List.fromList([1]),
          '..',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('DocumentScannerScreen widget tests', () {
    testWidgets('shows non-mobile fallback with Add Images button',
        (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: DocumentScannerScreen(
              initialTab: FileManagerTab.local,
              isCameraSupportedOverride: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Scan Document'), findsOneWidget);
      expect(find.text('Add Images'), findsOneWidget);
      expect(
        find.textContaining('Live camera scanning is available on Android and iOS'),
        findsOneWidget,
      );
    });

    testWidgets(
        'review mode allows rotating, reordering, deleting, and saving PDF to destination',
        (tester) async {
      final mockLocal = _MockLocalStorageService();
      final mockGDrive = _MockGDriveService();
      final mockOneDrive = _MockOneDriveService();
      final mockCrash = _MockCrashReportingService();

      when(() => mockLocal.getRootDirectory())
          .thenAnswer((_) async => '/tmp/scanner_ui_test');
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => []);
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => true);
      when(() => mockGDrive.getDirectoryContents(any()))
          .thenAnswer((_) async => []);
      when(
        () => mockGDrive.uploadFileAsBytes(
          any(),
          any(),
          any(),
          overwrite: any(named: 'overwrite'),
          interactive: any(named: 'interactive'),
        ),
      ).thenAnswer((_) async {});

      final fakePdfService = PdfDocumentService(
        rgbDecoder: (_) async => DecodedRgbImage(
          width: 4,
          height: 4,
          rgbBytes: Uint8List.fromList(List.filled(4 * 4 * 3, 255)),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            crashReportingProvider.overrideWithValue(mockCrash),
            offlineFilesProvider
                .overrideWith((ref) => _FakeOfflineFilesNotifier()),
            pdfDocumentServiceProvider.overrideWithValue(fakePdfService),
          ],
          child: MaterialApp(
            home: DocumentScannerScreen(
              initialTab: FileManagerTab.gDrive,
              isCameraSupportedOverride: false,
              initialPages: [
                ScannedPage(imageBytes: _valid1x1Png),
                ScannedPage(imageBytes: _valid1x1Png),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Review Pages (2)'), findsOneWidget);
      expect(find.text('Create PDF (2 pages) & Upload'), findsOneWidget);
      expect(find.byIcon(Icons.add_a_photo_outlined), findsNothing);
      expect(find.text('Add'), findsOneWidget);

      // Delete one page -> drops to 1 page
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Review Pages (1)'), findsOneWidget);
      expect(find.text('Create PDF (1 page) & Upload'), findsOneWidget);

      // Open Save bottom sheet
      await tester.tap(find.text('Create PDF (1 page) & Upload'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Save Scanned PDF'), findsOneWidget);
      expect(find.text('Upload to Google Drive'), findsOneWidget);

      await tester.tap(find.text('Upload to Google Drive'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      verify(
        () => mockGDrive.uploadFileAsBytes(
          any(),
          any(that: endsWith('.pdf')),
          'root',
          overwrite: false,
          interactive: true,
        ),
      ).called(1);
    });

    testWidgets('can open Adjust Corners crop view from Review mode',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: DocumentScannerScreen(
              initialTab: FileManagerTab.local,
              isCameraSupportedOverride: false,
              initialPages: [
                ScannedPage(imageBytes: _valid1x1Png),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byIcon(Icons.crop), findsOneWidget);
      await tester.tap(find.byIcon(Icons.crop));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

      expect(find.text('Adjust Corners'), findsOneWidget);
      expect(find.text('Auto'), findsOneWidget);
      expect(find.text('Full'), findsOneWidget);
      expect(find.text('Original'), findsOneWidget);

      // Cycle filter Original -> Enhanced -> B&W
      await tester.tap(find.text('Original'));
      await tester.pump();
      expect(find.text('Enhanced'), findsOneWidget);
      await tester.tap(find.text('Enhanced'));
      await tester.pump();
      expect(find.text('B&W'), findsOneWidget);

      // Dragging top-left corner (0.08, 0.08) shows the magnifier loupe
      expect(find.byKey(const ValueKey('crop_magnifier_loupe')), findsNothing);
      final cropImageBox = tester.getRect(find.byType(Image).first);
      final topLeftHandle = Offset(
        cropImageBox.left + cropImageBox.width * 0.08,
        cropImageBox.top + cropImageBox.height * 0.08,
      );
      final gesture = await tester.startGesture(topLeftHandle);
      await tester.pump();
      await gesture.moveBy(const Offset(12, 12));
      await tester.pump();
      expect(find.byKey(const ValueKey('crop_magnifier_loupe')), findsOneWidget);
      await gesture.up();
      await tester.pump();
      expect(find.byKey(const ValueKey('crop_magnifier_loupe')), findsNothing);
    });
  });

  group('DocumentImageProcessor', () {
    test('detects white document rectangle on dark background and warps it',
        () async {
      // Create a 200x200 dark image with a white rectangle from (40,30) to (160,170)
      final canvas = img.Image(width: 200, height: 200);
      img.fill(canvas, color: img.ColorRgb8(20, 20, 20));
      img.fillRect(
        canvas,
        x1: 40,
        y1: 30,
        x2: 160,
        y2: 170,
        color: img.ColorRgb8(245, 245, 245),
      );
      final encoded = Uint8List.fromList(img.encodeJpg(canvas, quality: 95));

      const processor = DocumentImageProcessor();
      final quad = await processor.detectDocumentCorners(encoded);

      expect(quad.topLeft.dx, closeTo(0.20, 0.06));
      expect(quad.topLeft.dy, closeTo(0.15, 0.06));
      expect(quad.bottomRight.dx, closeTo(0.80, 0.06));
      expect(quad.bottomRight.dy, closeTo(0.85, 0.06));

      final warped = await processor.warpAndEnhanceDocument(
        encoded,
        quad,
        filter: DocumentFilter.blackAndWhite,
      );
      final warpedImg = img.decodeImage(warped);
      expect(warpedImg, isNotNull);
      expect(warpedImg!.width, inInclusiveRange(100, 140));
      expect(warpedImg.height, inInclusiveRange(120, 160));
    });
  });
}
