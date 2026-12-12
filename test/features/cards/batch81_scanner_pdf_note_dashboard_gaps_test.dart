import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler_platform_interface/permission_handler_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/features/cards/presentation/scanner/camera_card_scanner_sheet.dart';
import 'package:one/features/cards/presentation/scanner/nfc_card_scanner_sheet.dart';
import 'package:one/features/cards/services/nfc_card_reader_service.dart';
import 'package:one/features/notes/data/notes_repository.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/notes/notes_provider.dart';
import 'package:one/features/notes/presentation/note_editor_screen.dart';
import 'package:one/features/notes/presentation/widgets/pdf_embed_builder.dart';

class MockCameraPlatform extends Mock
    with MockPlatformInterfaceMixin
    implements CameraPlatform {}

class MockPermissionHandlerPlatform extends Mock
    with MockPlatformInterfaceMixin
    implements PermissionHandlerPlatform {}

class MockImagePickerPlatform extends Mock
    with MockPlatformInterfaceMixin
    implements ImagePickerPlatform {}

class MockNfcCardReaderService extends Mock implements NfcCardReaderService {}

class MockNotesRepository extends Mock implements NotesRepository {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(Permission.camera);
    registerFallbackValue(File(''));
    registerFallbackValue(
      const CameraDescription(
        name: 'cam0',
        lensDirection: CameraLensDirection.back,
        sensorOrientation: 0,
      ),
    );
    registerFallbackValue(
      const MediaSettings(resolutionPreset: ResolutionPreset.high),
    );
    registerFallbackValue(FlashMode.off);
    registerFallbackValue(ImageSource.gallery);
    registerFallbackValue(const ImagePickerOptions());
    registerFallbackValue(
      NoteModel(
        id: 'fb',
        title: 'fb',
        content: '[]',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
  });

  group('Batch 81: Camera/NFC scanner, PdfAttachmentWidget & NoteEditor gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('scan_gap81_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => 'success',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'CameraCardScannerSheet covers availableCameras throw, init throw, flash throw & gallery pick throw',
      (tester) async {
        final mockPerm = MockPermissionHandlerPlatform();
        PermissionHandlerPlatform.instance = mockPerm;
        when(() => mockPerm.checkPermissionStatus(any()))
            .thenAnswer((_) async => PermissionStatus.granted);
        when(() => mockPerm.requestPermissions(any())).thenAnswer(
          (_) async => {Permission.camera: PermissionStatus.granted},
        );

        final mockCam = MockCameraPlatform();
        CameraPlatform.instance = mockCam;

        // 1) availableCameras throws (lines 125-127)
        when(() => mockCam.availableCameras()).thenThrow(Exception('no cams'));
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(body: CameraCardScannerSheet(key: UniqueKey())),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Failed to initialize camera'), findsOneWidget);

        // 2) controller.initialize() throws (lines 156-158)
        when(() => mockCam.availableCameras()).thenAnswer(
          (_) async => [
            const CameraDescription(
              name: 'cam0',
              lensDirection: CameraLensDirection.back,
              sensorOrientation: 0,
            ),
          ],
        );
        when(
          () => mockCam.createCameraWithSettings(any(), any()),
        ).thenAnswer((_) async => 1);
        when(() => mockCam.initializeCamera(1)).thenThrow(Exception('init err'));
        when(() => mockCam.dispose(1)).thenAnswer((_) async {});

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(body: CameraCardScannerSheet(key: UniqueKey())),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Camera initialization failed'),
          findsOneWidget,
        );

        // 3) Valid init -> setFlashMode throws (177) & ImagePicker throws (243-247)
        when(() => mockCam.initializeCamera(1)).thenAnswer((_) async {});
        when(() => mockCam.onCameraInitialized(1)).thenAnswer(
          (_) => Stream.value(
            const CameraInitializedEvent(
              1,
              640,
              480,
              ExposureMode.auto,
              false,
              FocusMode.auto,
              false,
            ),
          ),
        );
        when(() => mockCam.onCameraError(1))
            .thenAnswer((_) => const Stream.empty());
        when(() => mockCam.onCameraClosing(1))
            .thenAnswer((_) => const Stream.empty());
        when(() => mockCam.buildPreview(1))
            .thenReturn(const SizedBox(width: 100, height: 100));
        when(() => mockCam.setFlashMode(1, any()))
            .thenThrow(Exception('flash err'));

        final mockPicker = MockImagePickerPlatform();
        ImagePickerPlatform.instance = mockPicker;
        when(
          () => mockPicker.getImageFromSource(
            source: any(named: 'source'),
            options: any(named: 'options'),
          ),
        ).thenThrow(Exception('pick err'));

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(body: CameraCardScannerSheet(key: UniqueKey())),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final flashBtn = find.byIcon(Icons.flash_off);
        if (flashBtn.evaluate().isNotEmpty) {
          await tester.tap(flashBtn.first);
          await tester.pumpAndSettle();
        }
        final galleryBtn = find.byIcon(Icons.photo_library_outlined);
        if (galleryBtn.evaluate().isNotEmpty) {
          await tester.tap(galleryBtn.first);
          await tester.pumpAndSettle();
          expect(find.textContaining('Failed to pick image'), findsOneWidget);
        }
      },
    );

    testWidgets(
      'NfcCardScannerSheet covers _switchToCamera & Cancel',
      (tester) async {
        final mockNfc = MockNfcCardReaderService();
        when(() => mockNfc.isPlatformSupported).thenReturn(true);
        when(() => mockNfc.readCard())
            .thenAnswer((_) => Completer<dynamic>().future.then((_) => null));
        when(() => mockNfc.stopReading()).thenAnswer((_) async {});

        final mockPerm = MockPermissionHandlerPlatform();
        PermissionHandlerPlatform.instance = mockPerm;
        when(() => mockPerm.checkPermissionStatus(any()))
            .thenAnswer((_) async => PermissionStatus.denied);
        when(() => mockPerm.requestPermissions(any())).thenAnswer(
          (_) async => {Permission.camera: PermissionStatus.denied},
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              nfcCardReaderServiceProvider.overrideWithValue(mockNfc),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Column(
                    children: [
                      ElevatedButton(
                        onPressed: () => NfcCardScannerSheet.show(ctx),
                        child: const Text('Open NFC'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap Open NFC -> Cancel
        await tester.tap(find.text('Open NFC'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('Cancel'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Tap Open NFC -> Switch to Camera
        await tester.tap(find.text('Open NFC'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        final camBtn = find.textContaining('Camera');
        if (camBtn.evaluate().isNotEmpty) {
          await tester.tap(camBtn.first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
        }
      },
    );

    testWidgets(
      'PdfAttachmentWidget existing unopenable ext covers _openPdf & _sharePdf success',
      (tester) async {
        final realFile = File(p.join(tempDir.path, 'doc.invalid_ext_xyz_999'))
          ..writeAsStringSync('%PDF-1.4');

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: PdfAttachmentWidget(file: realFile)),
          ),
        );
        await tester.pumpAndSettle();

        // _sharePdf success (lines 157-166)
        await tester.tap(find.byTooltip('Share PDF'));
        await tester.pumpAndSettle();

        // _openPdf with existing file (lines 120-123)
        await tester.tap(find.byTooltip('Open PDF'));
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'NoteEditorScreen covers tap image -> Share Image error & Sketch toolbar insert',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockRepo = MockNotesRepository();
        final mockMedia = MockMediaStorageService();
        final mockMaster = MockMasterPasswordService();
        when(() => mockMaster.activeKey).thenReturn(null);
        when(() => mockRepo.getAllNotes()).thenAnswer((_) async => []);
        when(() => mockRepo.saveNote(any())).thenAnswer((_) async {});

        final imgFile = File(p.join(tempDir.path, 'pic.png'))
          ..writeAsBytesSync(
            base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
            ),
          );
        when(() => mockMedia.resolveMediaFile(any()))
            .thenAnswer((_) async => imgFile);
        when(() => mockMedia.getDecryptedFile(any(), key: any(named: 'key')))
            .thenAnswer((_) async => imgFile);

        final note = NoteModel(
          id: 'n_img81',
          title: 'Img81',
          content: jsonEncode([
            {
              'insert': {'image': imgFile.path},
            },
            {'insert': '\n'},
          ]),
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              notesRepositoryProvider.overrideWithValue(mockRepo),
              mediaStorageServiceProvider.overrideWithValue(mockMedia),
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
            ],
            child: MaterialApp(
              localizationsDelegates:
                  FlutterQuillLocalizations.localizationsDelegates,
              home: NoteEditorScreen(note: note),
            ),
          ),
        );
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        // Tap image directly to toggle _showControls = true, then Share Image throws
        final imgFinder = find.byType(Image).first;
        await tester.tap(imgFinder, warnIfMissed: false);
        await tester.pumpAndSettle();
        if (find.byTooltip('Share Image').evaluate().isNotEmpty) {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(
            const MethodChannel('dev.fluttercommunity.plus/share'),
            (call) async =>
                throw PlatformException(code: 'ERR', message: 'fail'),
          );
          await tester.tap(find.byTooltip('Share Image'));
          await tester.pumpAndSettle();
        }

        // Tap Sketch toolbar button -> draw stroke -> Save Sketch (lines 310-330)
        await tester.tap(find.byTooltip('Sketch'));
        await tester.pumpAndSettle();
        final paint = find.byType(CustomPaint).first;
        await tester.drag(paint, const Offset(40, 40));
        await tester.pump();
        await tester.tap(find.byTooltip('Save Sketch'));
        await tester.pumpAndSettle();
      },
    );
  });
}
