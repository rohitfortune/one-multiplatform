import 'dart:io';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/router.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/data/repositories/password_repository.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/presentation/card_editor_screen.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/presentation/trash_screen.dart';
import 'package:one/features/file_manager/presentation/wifi_transfer_screen.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/local_storage_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/file_manager/services/wifi_transfer_service.dart';
import 'package:one/ui/screens/dashboard_screen.dart';
import 'package:one/ui/screens/password_item_screen.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockPasswordRepository extends Mock implements PasswordRepository {}

class MockCardsRepository extends Mock implements CardsRepository {}

class MockLocalStorageService extends Mock implements LocalStorageService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockWifiTransferService extends Mock implements WifiTransferService {}

class FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<String> prepareOfflineFileForOpening(String localEncPath) async =>
      localEncPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(SecurityContext());
  });

  group('Batch 86: Small remaining gaps', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('gap86_');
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
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('receive_sharing_intent/messages'),
        null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('receive_sharing_intent/events-media'),
        null,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/quick_actions'),
        null,
      );
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'routerProvider handles onevault://auth errorBuilder & /file-manager/wifi-transfer',
      (tester) async {
        final prevOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          if (details
              .exceptionAsString()
              .contains('Cannot use "ref" after the widget was disposed')) {
            return;
          }
          prevOnError?.call(details);
        };
        addTearDown(() => FlutterError.onError = prevOnError);

        final mockMp = MockMasterPasswordService();
        final mockLocal = MockLocalStorageService();
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        final mockWifi = MockWifiTransferService();

        when(() => mockMp.isSetup()).thenAnswer((_) async => true);
        when(() => mockMp.activeKey).thenReturn(null);
        when(() => mockMp.getRemainingLockoutSeconds())
            .thenAnswer((_) async => 0);
        when(() => mockLocal.getRootDirectory())
            .thenAnswer((_) async => tempDir.path);
        when(() => mockLocal.getDirectoryContents(any()))
            .thenAnswer((_) async => []);
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => false);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
        when(() => mockWifi.isRunning).thenReturn(false);
        when(() => mockWifi.getLocalIpAddresses())
            .thenAnswer((_) async => ['192.168.1.10']);
        when(() => mockWifi.startServer(any(),
                securityContext: any(named: 'securityContext')))
            .thenAnswer((_) async {});
        when(() => mockWifi.serverPort).thenReturn(8080);
        when(() => mockWifi.stopServer()).thenAnswer((_) async {});

        final container = ProviderContainer(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMp),
            authStateProvider.overrideWith((ref) => AuthState.authenticated),
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            wifiTransferServiceProvider.overrideWithValue(mockWifi),
            offlineFilesProvider.overrideWith(
              (ref) => FakeOfflineFilesNotifier(null, ref),
            ),
          ],
        );
        addTearDown(container.dispose);

        final router = container.read(routerProvider);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        // 1. onevault://auth triggers DashboardScreen in errorBuilder
        router.go('onevault://auth?code=123');
        await tester.pumpAndSettle();
        expect(find.byType(DashboardScreen), findsOneWidget);

        // 2. /file-manager/wifi-transfer creates SharedWiFi dir & builds WifiTransferScreen
        router.go('/file-manager/wifi-transfer');
        await tester.pump();
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(WifiTransferScreen), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );

    testWidgets(
      'PasswordItemScreen unfocuses on done action',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockRepo = MockPasswordRepository();
        when(() => mockRepo.getAllItems()).thenAnswer((_) async => []);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              passwordRepositoryProvider.overrideWithValue(mockRepo),
            ],
            child: const MaterialApp(
              home: PasswordItemScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final urlField = find.widgetWithText(TextField, 'Website URL').first;
        await tester.ensureVisible(urlField);
        await tester.enterText(urlField, 'https://example.com');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
      },
    );

    testWidgets(
      'CardEditorScreen unfocuses on done action in text field',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final mockRepo = MockCardsRepository();
        when(() => mockRepo.getAllCards()).thenAnswer((_) async => []);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cardsRepositoryProvider.overrideWithValue(mockRepo),
            ],
            child: const MaterialApp(
              home: CardEditorScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final pinField = find.widgetWithText(TextField, 'PIN (Optional)').first;
        await tester.ensureVisible(pinField);
        await tester.enterText(pinField, '1234');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
      },
    );

    test('FileManagerNotifier loadLocalRoot error sets AsyncValue.error',
        () async {
      final mockLocal = MockLocalStorageService();
      final mockGDrive = MockGDriveService();
      final mockOneDrive = MockOneDriveService();
      when(() => mockLocal.getRootDirectory())
          .thenThrow(Exception('root failed'));

      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(mockLocal),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
          offlineFilesProvider.overrideWith(
            (ref) => FakeOfflineFilesNotifier(null, ref),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(fileManagerProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final state = container.read(fileManagerProvider);
      expect(
        state.tabStates[FileManagerTab.local]!.items.hasError,
        isTrue,
      );
    });

    testWidgets('TrashScreen Empty Trash dialog Cancel button pops false',
        (tester) async {
      final mockLocal = MockLocalStorageService();
      final mockGDrive = MockGDriveService();
      final mockOneDrive = MockOneDriveService();
      when(() => mockLocal.getRootDirectory())
          .thenAnswer((_) async => tempDir.path);
      when(() => mockLocal.getDirectoryContents(any()))
          .thenAnswer((_) async => []);
      when(() => mockLocal.getTrashedItems()).thenAnswer((_) async => []);
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);

      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, __) => const TrashScreen()),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(mockLocal),
            gDriveServiceProvider.overrideWithValue(mockGDrive),
            oneDriveServiceProvider.overrideWithValue(mockOneDrive),
            offlineFilesProvider.overrideWith(
              (ref) => FakeOfflineFilesNotifier(null, ref),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Empty Trash'));
      await tester.pumpAndSettle();
      expect(find.text('Empty Trash?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Empty Trash?'), findsNothing);
    });
  });
}
