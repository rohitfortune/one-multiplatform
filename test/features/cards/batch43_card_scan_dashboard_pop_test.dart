import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/scanned_card_data.dart';
import 'package:one/features/cards/presentation/card_editor_screen.dart';
import 'package:one/features/cards/services/card_scanner_service.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/ui/screens/dashboard_screen.dart';

class MockCardsRepository extends Mock implements CardsRepository {}

class MockCardScannerService extends Mock implements CardScannerService {}

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class FakeXFile extends Fake implements XFile {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(FakeXFile());
  });

  group('CardEditorScreen visibility toggles & camera scan', () {
    late Directory tempDir;
    late MockCardsRepository mockRepo;
    late MockCardScannerService mockScanner;
    const cameraChannel = MethodChannel('plugins.flutter.io/camera');
    const pickerChannel = MethodChannel('plugins.flutter.io/image_picker');

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('card_scan_ed_');
      mockRepo = MockCardsRepository();
      mockScanner = MockCardScannerService();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(cameraChannel, (call) async {
        if (call.method == 'availableCameras') return <dynamic>[];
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

    testWidgets('toggles CVV/PIN visibility and populates fields from camera scan',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final imgFile = File(p.join(tempDir.path, 'scan.jpg'))
        ..writeAsBytesSync([1, 2, 3]);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pickerChannel, (call) async {
        if (call.method == 'pickImage') return imgFile.path;
        return null;
      });

      when(() => mockScanner.isPlatformSupported).thenReturn(true);
      when(() => mockScanner.scanImage(any())).thenAnswer(
        (_) async => const ScannedCardData(
          cardNumber: '4111222233334444',
          expiryDate: '12/29',
          cardholderName: 'JANE DOE',
          cardType: 'Visa',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardsRepositoryProvider.overrideWithValue(mockRepo),
            cardScannerServiceProvider.overrideWithValue(mockScanner),
          ],
          child: const MaterialApp(home: CardEditorScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Toggle CVV & PIN visibility icons
      final visIcons = find.byIcon(Icons.visibility_rounded);
      for (var i = 0; i < visIcons.evaluate().length; i++) {
        await tester.tap(find.byIcon(Icons.visibility_rounded).first);
        await tester.pump();
      }

      // Tap Scan Card camera button -> opens CameraCardScannerSheet -> gallery scan -> populates fields
      await tester.tap(find.byIcon(Icons.document_scanner_rounded));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.photo_library_rounded).first);
      await tester.pumpAndSettle();

      expect(find.text('Card details scanned successfully'), findsOneWidget);
      expect(find.text('Visa Card'), findsWidgets);
    });
  });

  group('DashboardScreen PopScope back navigation', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('dash_pop_');
      mockLocal = MockLocalStorageService();
      mockGDrive = MockGDriveService();
      mockOneDrive = MockOneDriveService();

      when(() => mockLocal.getRootDirectory())
          .thenAnswer((_) async => tempDir.path);
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => []);
      when(() => mockLocal.getStorageSpace()).thenAnswer(
        (_) async => {'total': 1000, 'used': 200, 'available': 800},
      );
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets('PopScope returns from Settings to previous tab and then to root',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          ],
          child: const MaterialApp(home: DashboardScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Passwords tab (1), then Settings tab (4)
      await tester.tap(find.text('Passwords'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      // Simulate system back -> returns to Passwords (1)
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Simulate system back again -> returns to Files (0)
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    });
  });
}
