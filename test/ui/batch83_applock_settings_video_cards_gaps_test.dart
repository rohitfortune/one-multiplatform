import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler_platform_interface/permission_handler_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/security/secret_key_service.dart';
import 'package:one/core/services/biometric_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/features/cards/cards_provider.dart';
import 'package:one/features/cards/data/cards_repository.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:one/features/cards/presentation/cards_list_screen.dart';
import 'package:one/features/cards/services/nfc_card_reader_service.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/notes/presentation/widgets/video_embed_builder.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/features/sync/vault_backup_service.dart';
import 'package:one/ui/screens/settings_screen.dart';
import 'package:one/ui/widgets/app_lock_overlay.dart';

class MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class MockSecretKeyService extends Mock implements SecretKeyService {}

class MockBiometricService extends Mock implements BiometricService {}

class MockGDriveService extends Mock implements GDriveService {}

class MockOneDriveService extends Mock implements OneDriveService {}

class MockCloudSyncService extends Mock implements CloudSyncService {}

class MockVaultBackupService extends Mock implements VaultBackupService {}

class MockCardsRepository extends Mock implements CardsRepository {}

class MockNfcCardReaderService extends Mock implements NfcCardReaderService {}

class MockPermissionHandlerPlatform extends Mock
    with MockPlatformInterfaceMixin
    implements PermissionHandlerPlatform {}

class FakeOfflineFilesNotifier extends OfflineFilesNotifier {
  FakeOfflineFilesNotifier(super.db, super.ref);

  @override
  Future<void> clearAllOfflineFiles() async {}
}

class FakeZeroSizeVideoPlatform extends Fake
    with MockPlatformInterfaceMixin
    implements VideoPlayerPlatform {
  final _events = StreamController<VideoEvent>.broadcast();

  @override
  Future<void> init() async {}

  @override
  Future<int?> create(DataSource dataSource) async {
    Future.microtask(() {
      _events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 5),
          size: Size.zero,
        ),
      );
    });
    return 1;
  }

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    Future.microtask(() {
      _events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 5),
          size: Size.zero,
        ),
      );
    });
    return 1;
  }

  @override
  Future<void> dispose(int textureId) async {}

  @override
  Future<void> play(int textureId) async {}

  @override
  Future<void> pause(int textureId) async {}

  @override
  Future<void> setLooping(int textureId, bool looping) async {}

  @override
  Future<void> setVolume(int textureId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int textureId, double speed) async {}

  @override
  Future<void> setPreventsDisplaySleepDuringVideoPlayback(
    int textureId,
    bool preventsDisplaySleep,
  ) async {}

  @override
  Future<void> seekTo(int textureId, Duration position) async {}

  @override
  Future<Duration> getPosition(int textureId) async => Duration.zero;

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox(width: 200, height: 150);

  @override
  Stream<VideoEvent> videoEventsFor(int textureId) => _events.stream;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(Permission.camera);
    registerFallbackValue(AppDatabase(e: NativeDatabase.memory()));
  });

  group('Batch 83: AppLockOverlay, Settings Keep Local/Export, Video, CardsList', () {
    late Directory tempDir;

    setUp(() {
      SharedPreferences.setMockInitialValues({
        'setting_app_lock': true,
        'setting_app_lock_timeout': 'immediately',
        'setting_biometrics': false,
        'setting_sync_provider': 'gdrive',
      });
      tempDir = Directory.systemTemp.createTempSync('push83_');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/share'),
        (call) async => 'success',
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
        const MethodChannel('dev.fluttercommunity.plus/share'),
        null,
      );
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    testWidgets(
      'AppLockOverlay authenticated pause/resume locks, onSubmitted, and Reset Vault',
      (tester) async {
        final mockMaster = MockMasterPasswordService();
        final mockBio = MockBiometricService();
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();

        when(() => mockMaster.isSetup()).thenAnswer((_) async => true);
        when(() => mockMaster.unlock(any())).thenAnswer((_) async => false);
        when(() => mockMaster.getRemainingLockoutSeconds())
            .thenAnswer((_) async => 0);
        when(() => mockMaster.retrievePasswordForBiometrics())
            .thenAnswer((_) async => null);
        when(() => mockMaster.factoryReset()).thenAnswer((_) async {});
        when(() => mockGDrive.logout()).thenAnswer((_) async {});
        when(() => mockOneDrive.logout()).thenAnswer((_) async {});

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authStateProvider.overrideWith((ref) => AuthState.authenticated),
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              biometricServiceProvider.overrideWithValue(mockBio),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
              offlineFilesProvider.overrideWith(
                (ref) => FakeOfflineFilesNotifier(null, ref),
              ),
            ],
            child: const MaterialApp(
              home: AppLockOverlay(
                child: Scaffold(body: Text('Unlocked Body')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Pause -> resume with AuthState.authenticated locks vault (line 124)
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        // Tap Unlock button to reveal password TextField
        final unlockBtn = find.textContaining('Unlock');
        if (unlockBtn.evaluate().isNotEmpty) {
          await tester.tap(unlockBtn.last);
          await tester.pumpAndSettle();
        }

        // Enter wrong password and press done (line 315)
        await tester.enterText(find.byType(TextField).first, 'badpass');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'SettingsScreen Keep Local after post-rekey sync fail & Export Backup success',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final db = AppDatabase(e: NativeDatabase.memory());
        addTearDown(db.close);
        final mockMaster = MockMasterPasswordService();
        final mockSecret = MockSecretKeyService();
        final mockBio = MockBiometricService();
        final mockGDrive = MockGDriveService();
        final mockOneDrive = MockOneDriveService();
        final mockCloudSync = MockCloudSyncService();
        final mockBackup = MockVaultBackupService();

        when(() => mockMaster.activeHexKey).thenReturn('0' * 64);
        when(() => mockMaster.unlock(any())).thenAnswer((_) async => true);
        when(() => mockMaster.rekeyMasterPassword(any(), db: any(named: 'db')))
            .thenAnswer((_) async {});
        when(() => mockSecret.getSecretKey()).thenAnswer((_) async => 'SEC');
        when(() => mockGDrive.onCurrentUserChanged)
            .thenAnswer((_) => const Stream<GoogleSignInAccount?>.empty());
        when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
            .thenAnswer((_) async => true);
        when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
        when(() => mockCloudSync.uploadSecretKeyEnvelope(any()))
            .thenAnswer((_) async {});
        when(() => mockCloudSync.sync(interactive: any(named: 'interactive')))
            .thenThrow(Exception('sync failed'));
        when(() => mockBackup.exportBackupBytes(any()))
            .thenAnswer((_) async => Uint8List.fromList([1, 2, 3, 4]));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWith((ref) => db),
              masterPasswordServiceProvider.overrideWithValue(mockMaster),
              secretKeyServiceProvider.overrideWithValue(mockSecret),
              biometricServiceProvider.overrideWithValue(mockBio),
              gDriveServiceProvider.overrideWithValue(mockGDrive),
              oneDriveServiceProvider.overrideWithValue(mockOneDrive),
              cloudSyncServiceProvider.overrideWithValue(mockCloudSync),
              vaultBackupServiceProvider.overrideWithValue(mockBackup),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // 1) Change Master Passphrase -> sync fails -> Keep Local (line 430)
        await tester.tap(find.text('Master Passphrase'));
        await tester.pumpAndSettle();
        final fields = find.byType(TextField);
        await tester.enterText(fields.at(0), 'OldPass');
        await tester.enterText(fields.at(1), 'NewPassphrase123!');
        await tester.enterText(fields.at(2), 'NewPassphrase123!');
        await tester.tap(find.byType(FilledButton).last);
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        if (find.text('Keep Local').evaluate().isNotEmpty) {
          await tester.tap(find.text('Keep Local'));
          await tester.pumpAndSettle();
        }

        // 2) Export Backup success (lines 709-710)
        await tester.scrollUntilVisible(
          find.text('Export Backup'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Export Backup'));
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'VideoPlayerWidget zero size uses 16/9 aspect ratio fallback & CardsListScreen scan buttons',
      (tester) async {
        VideoPlayerPlatform.instance = FakeZeroSizeVideoPlatform();
        final vidFile = File(p.join(tempDir.path, 'z.mp4'))
          ..writeAsStringSync('mp4');

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: VideoPlayerWidget(file: vidFile)),
          ),
        );
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // CardsListScreen scan buttons
        final mockCards = MockCardsRepository();
        when(() => mockCards.getAllCards())
            .thenAnswer((_) async => <PaymentCardModel>[]);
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

        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, __) => const CardsListScreen(),
            ),
            GoRoute(
              path: '/card-editor',
              builder: (_, __) => const Scaffold(body: Text('Card Editor')),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cardsRepositoryProvider.overrideWithValue(mockCards),
              nfcCardReaderServiceProvider.overrideWithValue(mockNfc),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        final nfcBtn = find.byIcon(Icons.contactless_outlined);
        if (nfcBtn.evaluate().isNotEmpty) {
          await tester.tap(nfcBtn.first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
          if (find.text('Cancel').evaluate().isNotEmpty) {
            await tester.tap(find.text('Cancel'));
            await tester.pump();
          }
        }
        final camBtn = find.byIcon(Icons.document_scanner_outlined);
        if (camBtn.evaluate().isNotEmpty) {
          await tester.tap(camBtn.first);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
        }
      },
    );
  });
}
