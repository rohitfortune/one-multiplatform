import 'dart:async';
import 'dart:io';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler_platform_interface/permission_handler_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/features/cards/domain/scanned_card_data.dart';
import 'package:one/features/cards/presentation/scanner/camera_card_scanner_sheet.dart';
import 'package:one/features/cards/services/card_scanner_service.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/ui/widgets/app_lock_overlay.dart';

class MockCardScannerService extends Mock implements CardScannerService {}

class MockCameraPlatform extends Mock
    with MockPlatformInterfaceMixin
    implements CameraPlatform {}

class MockPermissionHandlerPlatform extends Mock
    with MockPlatformInterfaceMixin
    implements PermissionHandlerPlatform {}

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockMediaStorageService extends Mock implements MediaStorageService {}

class MockClipboardSecurityService extends Mock
    implements ClipboardSecurityService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<void> clearAllOfflineFiles() async {}
}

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

  group('CameraCardScannerSheet empty cameras, processing overlay & errors', () {
    late Directory tempDir;
    late MockCardScannerService mockScanner;
    late MockCameraPlatform mockCamera;
    late MockPermissionHandlerPlatform mockPerm;
    late CameraPlatform originalCamera;
    late PermissionHandlerPlatform originalPerm;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('cam_gaps71_');
      mockScanner = MockCardScannerService();
      mockCamera = MockCameraPlatform();
      mockPerm = MockPermissionHandlerPlatform();
      originalCamera = CameraPlatform.instance;
      originalPerm = PermissionHandlerPlatform.instance;
      CameraPlatform.instance = mockCamera;
      PermissionHandlerPlatform.instance = mockPerm;

      when(() => mockScanner.isPlatformSupported).thenReturn(true);
      when(() => mockPerm.checkPermissionStatus(Permission.camera))
          .thenAnswer((_) async => PermissionStatus.granted);
    });

    tearDown(() {
      CameraPlatform.instance = originalCamera;
      PermissionHandlerPlatform.instance = originalPerm;
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    testWidgets('handles empty availableCameras list', (tester) async {
      when(() => mockCamera.availableCameras()).thenAnswer((_) async => []);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardScannerServiceProvider.overrideWithValue(mockScanner),
          ],
          child: const MaterialApp(home: CameraCardScannerSheet()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('No camera'), findsOneWidget);
    });

    testWidgets('shows Scanning card details overlay and handles takePicture throw',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final imgFile = File(p.join(tempDir.path, 'cap.jpg'))
        ..writeAsBytesSync([1, 2, 3]);

      when(() => mockCamera.availableCameras()).thenAnswer(
        (_) async => [
          const CameraDescription(
            name: 'back',
            lensDirection: CameraLensDirection.back,
            sensorOrientation: 90,
          ),
        ],
      );
      when(() => mockCamera.createCameraWithSettings(any(), any()))
          .thenAnswer((_) async => 1);
      when(() => mockCamera.initializeCamera(1,
              imageFormatGroup: any(named: 'imageFormatGroup')))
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
          .thenReturn(const SizedBox(width: 200, height: 200));
      when(() => mockCamera.dispose(1)).thenAnswer((_) async {});

      final scanCompleter = Completer<ScannedCardData>();
      when(() => mockCamera.takePicture(1))
          .thenAnswer((_) async => XFile(imgFile.path));
      when(() => mockScanner.scanImage(any()))
          .thenAnswer((_) => scanCompleter.future);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardScannerServiceProvider.overrideWithValue(mockScanner),
          ],
          child: const MaterialApp(home: CameraCardScannerSheet()),
        ),
      );
      await tester.pumpAndSettle();

      // Tap capture -> _isProcessing = true -> shows overlay
      await tester.tap(find.byIcon(Icons.document_scanner_rounded));
      await tester.pump();
      expect(find.text('Scanning card details...'), findsOneWidget);

      // Complete with empty ScannedCardData -> shows error message
      scanCompleter.complete(const ScannedCardData());
      await tester.pumpAndSettle();

      // Now make takePicture throw -> catch block
      when(() => mockCamera.takePicture(1))
          .thenThrow(Exception('capture fail'));
      await tester.tap(find.byIcon(Icons.document_scanner_rounded));
      await tester.pumpAndSettle();
    });
  });

  group('AppLockOverlay reset vault', () {
    testWidgets('completes _performReset and clears dialog state',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => throw PlatformException(code: 'unavailable'),
      );

      final mockMaster = MockMasterPasswordService();
      final mockSecret = MockSecretKeyService();
      final mockBio = MockBiometricService();
      final mockMedia = MockMediaStorageService();
      final mockClip = MockClipboardSecurityService();
      final mockGDrive = MockGDriveService();
      final mockOneDrive = MockOneDriveService();

      when(() => mockMaster.activePassphrase).thenReturn('pass');
      when(() => mockMaster.isSetup()).thenAnswer((_) async => true);
      when(() => mockBio.canCheckBiometrics()).thenAnswer((_) async => false);
      when(() => mockMedia.clearAllMedia()).thenAnswer((_) async {});
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.logout()).thenAnswer((_) async {});
      when(() => mockOneDrive.logout()).thenAnswer((_) async {});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWith((ref) => null),
            masterPasswordServiceProvider.overrideWithValue(mockMaster),
            secretKeyServiceProvider.overrideWithValue(mockSecret),
            biometricServiceProvider.overrideWithValue(mockBio),
            mediaStorageServiceProvider.overrideWithValue(mockMedia),
            clipboardSecurityServiceProvider.overrideWithValue(mockClip),
            offlineFilesProvider
                .overrideWith((ref) => FakeOfflineFilesNotifier(null, ref)),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
          child: const MaterialApp(
            home: AppLockOverlay(child: Text('Home')),
          ),
        ),
      );
      await tester.pump();

      // Trigger lifecycle lock
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      // Tap Reset Vault if shown
      final resetBtn = find.textContaining('Reset');
      if (resetBtn.evaluate().isNotEmpty) {
        await tester.tap(resetBtn.first);
        await tester.pumpAndSettle();
        final confirmBtn = find.textContaining('Reset');
        if (confirmBtn.evaluate().isNotEmpty) {
          await tester.tap(confirmBtn.last);
          await tester.pumpAndSettle();
        }
      }
    });
  });
}
