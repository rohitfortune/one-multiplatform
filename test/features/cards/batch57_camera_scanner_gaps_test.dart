import 'dart:async';
import 'dart:io';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler_platform_interface/permission_handler_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:one/features/cards/domain/scanned_card_data.dart';
import 'package:one/features/cards/presentation/scanner/camera_card_scanner_sheet.dart';
import 'package:one/features/cards/services/card_scanner_service.dart';
import 'package:one/features/cards/services/nfc_card_reader_service.dart';

class MockCardScannerService extends Mock implements CardScannerService {}

class MockNfcCardReaderService extends Mock implements NfcCardReaderService {}

class MockCameraPlatform extends Mock
    with MockPlatformInterfaceMixin
    implements CameraPlatform {}

class MockPermissionHandlerPlatform extends Mock
    with MockPlatformInterfaceMixin
    implements PermissionHandlerPlatform {}

class FakeCameraDescription extends Fake implements CameraDescription {}

class FakeMediaSettings extends Fake implements MediaSettings {}

class FakeXFile extends Fake implements XFile {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(FakeCameraDescription());
    registerFallbackValue(FakeMediaSettings());
    registerFallbackValue(ResolutionPreset.high);
    registerFallbackValue(FlashMode.off);
    registerFallbackValue(FakeXFile());
    registerFallbackValue(Permission.camera);
    registerFallbackValue(ImageFormatGroup.yuv420);
  });

  group('CameraCardScannerSheet full camera & permission coverage', () {
    late Directory tempDir;
    late MockCardScannerService mockScanner;
    late MockNfcCardReaderService mockNfc;
    late MockCameraPlatform mockCamera;
    late MockPermissionHandlerPlatform mockPerm;
    late CameraPlatform originalCamera;
    late PermissionHandlerPlatform originalPerm;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('cam_full57_');
      mockScanner = MockCardScannerService();
      mockNfc = MockNfcCardReaderService();
      mockCamera = MockCameraPlatform();
      mockPerm = MockPermissionHandlerPlatform();

      originalCamera = CameraPlatform.instance;
      originalPerm = PermissionHandlerPlatform.instance;
      CameraPlatform.instance = mockCamera;
      PermissionHandlerPlatform.instance = mockPerm;

      when(() => mockScanner.isPlatformSupported).thenReturn(true);
      when(() => mockNfc.isPlatformSupported).thenReturn(true);
      when(() => mockNfc.stopReading()).thenAnswer((_) async {});
      when(() => mockNfc.readCard()).thenAnswer(
        (_) async => const ScannedCardData(cardNumber: '4111222233334444'),
      );
    });

    tearDown(() {
      CameraPlatform.instance = originalCamera;
      PermissionHandlerPlatform.instance = originalPerm;
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('shows permission denied state when camera permission denied',
        (tester) async {
      when(() => mockPerm.checkPermissionStatus(Permission.camera))
          .thenAnswer((_) async => PermissionStatus.denied);
      when(() => mockPerm.requestPermissions([Permission.camera]))
          .thenAnswer((_) async => {Permission.camera: PermissionStatus.denied});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardScannerServiceProvider.overrideWithValue(mockScanner),
          ],
          child: const MaterialApp(home: CameraCardScannerSheet()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.no_photography_rounded), findsOneWidget);
    });

    testWidgets(
        'initializes camera, toggles flash, switches camera, captures, and handles NFC',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final imgFile = File(p.join(tempDir.path, 'cap.jpg'))
        ..writeAsBytesSync([1, 2, 3]);

      when(() => mockPerm.checkPermissionStatus(Permission.camera))
          .thenAnswer((_) async => PermissionStatus.granted);
      when(() => mockCamera.availableCameras()).thenAnswer(
        (_) async => [
          const CameraDescription(
            name: 'front',
            lensDirection: CameraLensDirection.front,
            sensorOrientation: 0,
          ),
          const CameraDescription(
            name: 'back',
            lensDirection: CameraLensDirection.back,
            sensorOrientation: 90,
          ),
        ],
      );
      when(() => mockCamera.createCameraWithSettings(any(), any()))
          .thenAnswer((_) async => 1);
      when(() => mockCamera.initializeCamera(1, imageFormatGroup: any(named: 'imageFormatGroup')))
          .thenAnswer((_) async {});
      when(() => mockCamera.onCameraInitialized(1)).thenAnswer(
        (_) => Stream.value(
          const CameraInitializedEvent(
            1,
            640,
            480,
            ExposureMode.auto,
            true,
            FocusMode.auto,
            true,
          ),
        ),
      );
      final closingCtrl = StreamController<CameraClosingEvent>.broadcast();
      final errorCtrl = StreamController<CameraErrorEvent>.broadcast();
      when(() => mockCamera.onCameraClosing(1))
          .thenAnswer((_) => closingCtrl.stream);
      when(() => mockCamera.onCameraError(1))
          .thenAnswer((_) => errorCtrl.stream);
      when(() => mockCamera.onDeviceOrientationChanged()).thenAnswer(
        (_) => Stream.value(
          const DeviceOrientationChangedEvent(DeviceOrientation.portraitUp),
        ),
      );
      when(() => mockCamera.buildPreview(1))
          .thenReturn(const ColoredBox(color: Colors.black));
      when(() => mockCamera.setFlashMode(1, any())).thenAnswer((_) async {});
      when(() => mockCamera.dispose(1)).thenAnswer((_) async {});
      when(() => mockCamera.takePicture(1))
          .thenAnswer((_) async => XFile(imgFile.path));
      when(() => mockScanner.scanImage(any()))
          .thenAnswer((_) async => const ScannedCardData());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardScannerServiceProvider.overrideWithValue(mockScanner),
            nfcCardReaderServiceProvider.overrideWithValue(mockNfc),
          ],
          child: const MaterialApp(home: CameraCardScannerSheet()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Toggle flash ON and OFF
      await tester.tap(find.byIcon(Icons.flash_off_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.flash_on_rounded));
      await tester.pumpAndSettle();

      // 2. Switch camera
      await tester.tap(find.byTooltip('Switch Camera'));
      await tester.pumpAndSettle();

      // 3. Tap shutter button -> takePicture -> scanImage (no card found -> status msg)
      await tester.tap(find.byIcon(Icons.document_scanner_rounded));
      await tester.pumpAndSettle();

      // 4. Lifecycle inactive / resumed
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      // 5. Tap NFC button -> pops with NFC scanned data
      await tester.tap(find.byTooltip('Tap Card via NFC'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
    });
  });
}
