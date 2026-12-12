import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:one/features/cards/presentation/card_editor_screen.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/ui/screens/dashboard_screen.dart';

class MockCardsRepository extends Mock implements CardsRepository {}

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CardEditorScreen delete cancel, copy number, and back preview', () {
    late MockCardsRepository mockRepo;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      mockRepo = MockCardsRepository();
      when(() => mockRepo.getAllCards()).thenAnswer((_) async => []);
    });

    testWidgets('cancels delete, copies card number, and flips preview with CVV & PIN',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final card = PaymentCardModel(
        id: 'c1',
        title: 'My Visa',
        cardholderName: 'Alice Smith',
        cardNumber: '4111111111111111',
        expiryDate: '12/30',
        cvv: '987',
        pin: '4321',
        notes: '',
        createdAt: DateTime.utc(2025, 1, 1),
        updatedAt: DateTime.utc(2025, 1, 1),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cardsRepositoryProvider.overrideWithValue(mockRepo),
          ],
          child: MaterialApp(home: CardEditorScreen(card: card)),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Delete -> Cancel
      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Delete Card'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      verifyNever(() => mockRepo.deleteCard(any()));

      // 2. Copy card number
      await tester.tap(find.byTooltip('Copy Number'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Card Number copied'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(CardEditorScreen)))
          .clearSnackBars();
      await tester.pump(const Duration(seconds: 46));
      await tester.pumpAndSettle();

      // 3. Flip card preview to back (shows CVV & PIN)
      await tester.tap(find.byIcon(Icons.flip_camera_android_rounded).first);
      await tester.pumpAndSettle();
      expect(find.textContaining('PIN:'), findsOneWidget);
    });
  });

  group('DashboardScreen dark mode & Android init', () {
    late Directory tempDir;
    late MockLocalStorageService mockLocal;
    late MockGDriveService mockGDrive;
    late MockOneDriveService mockOneDrive;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('dash_dark_');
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

    testWidgets('renders in dark theme on Android target platform',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        const quickActionsChannel =
            MethodChannel('plugins.flutter.io/quick_actions');
        const sharingChannel = MethodChannel('receive_sharing_intent/messages');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(quickActionsChannel, (_) async => null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(sharingChannel, (_) async => null);
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(quickActionsChannel, null);
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(sharingChannel, null);
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStorageServiceProvider.overrideWithValue(mockLocal),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            ],
            child: MaterialApp(
              theme: ThemeData.dark(),
              home: const DashboardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DashboardScreen), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
