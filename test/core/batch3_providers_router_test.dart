import 'dart:async';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:one/core/providers.dart';
import 'package:one/core/router.dart';
import 'package:one/core/security/master_password_service.dart';
import 'package:one/core/services/clipboard_security_service.dart';
import 'package:one/core/services/media_storage_service.dart';
import 'package:one/core/services/settings_service.dart';
import 'package:one/data/database/database.dart';
import 'package:one/data/repositories/password_repository.dart';
import 'package:one/features/cards/domain/card_model.dart';
import 'package:one/features/cards/domain/scanned_card_data.dart';
import 'package:one/features/file_manager/file_manager_provider.dart';
import 'package:one/features/file_manager/offline_files_provider.dart';
import 'package:one/features/file_manager/services/gdrive_service.dart';
import 'package:one/features/file_manager/services/onedrive_service.dart';
import 'package:one/features/notes/domain/note_model.dart';
import 'package:one/features/sync/cloud_sync_service.dart';
import 'package:one/features/sync/vault_backup_service.dart';
import 'package:one/main.dart';

class _MockCloudSyncService extends Mock implements CloudSyncService {}

class _MockSettingsService extends Mock implements SettingsService {}

class _MockGDriveService extends Mock implements GDriveService {}

class _MockOneDriveService extends Mock implements OneDriveService {}

class _MockMasterPasswordService extends Mock
    implements MasterPasswordService {}

class _MockMediaStorageService extends Mock implements MediaStorageService {}

class _MockClipboardSecurityService extends Mock
    implements ClipboardSecurityService {}

class _FakeGoogleSignInAccount extends Fake implements GoogleSignInAccount {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Core Providers instantiation & filteredPasswordsProvider', () {
    test('default providers instantiate cleanly', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(container.read(crashReportingProvider), isNotNull);
      expect(container.read(cloudSyncServiceProvider), isA<CloudSyncService>());
      expect(
        container.read(vaultBackupServiceProvider),
        isA<VaultBackupService>(),
      );
      expect(container.read(biometricServiceProvider), isNotNull);
      expect(container.read(mediaStorageServiceProvider), isNotNull);
      expect(container.read(clipboardSecurityServiceProvider), isNotNull);
      expect(container.read(passwordRepositoryProvider), isNotNull);
    });

    test('PasswordsNotifier clearOnLock and filteredPasswordsProvider', () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      addTearDown(db.close);
      final mockMp = _MockMasterPasswordService();
      final key = SecretKey(List.filled(32, 3));
      when(() => mockMp.activeKey).thenReturn(key);

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          masterPasswordServiceProvider.overrideWithValue(mockMp),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(passwordsProvider.notifier);
      await Future.delayed(Duration.zero);

      final item1 = PasswordModel(
        id: '1',
        type: 'login',
        title: 'GitHub',
        username: 'octocat',
        url: 'https://github.com',
        notes: 'work acct',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final item2 = PasswordModel(
        id: '2',
        type: 'login',
        title: 'Mail',
        username: 'bob',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

      final repo = container.read(passwordRepositoryProvider);
      await repo.saveItem(item1);
      await repo.saveItem(item2);
      await notifier.loadItems();

      expect(container.read(filteredPasswordsProvider).value?.length, 2);

      notifier.setSearchQuery('octocat');
      expect(container.read(filteredPasswordsProvider).value, [item1]);

      notifier.setSearchQuery('github.com');
      expect(container.read(filteredPasswordsProvider).value, [item1]);

      notifier.setSearchQuery('work acct');
      expect(container.read(filteredPasswordsProvider).value, [item1]);

      notifier.clearOnLock();
      expect(notifier.searchQuery, '');
      expect(container.read(passwordsProvider).value, isEmpty);
    });
  });

  group('CloudAuthNotifier, ThemeNotifier, HapticNotifier', () {
    test('CloudAuthNotifier handles checkStatus, login, logout and errors', () async {
      bool fail = false;
      final notifier = CloudAuthNotifier(
        checkAuth: () async {
          if (fail) throw Exception('check fail');
          return true;
        },
        loginAction: () async {
          if (fail) throw Exception('login fail');
          return true;
        },
        logoutAction: () async {
          if (fail) throw Exception('logout fail');
        },
      );

      await Future.delayed(Duration.zero);
      expect(notifier.state.value, isTrue);

      await notifier.login();
      expect(notifier.state.value, isTrue);

      await notifier.logout();
      expect(notifier.state.value, isFalse);

      fail = true;
      await notifier.checkStatus();
      expect(notifier.state, isA<AsyncError<bool>>());

      await notifier.login();
      expect(notifier.state, isA<AsyncError<bool>>());

      await notifier.logout();
      expect(notifier.state, isA<AsyncError<bool>>());
    });

    test('gDriveAuthStateProvider and oneDriveAuthStateProvider wire services', () async {
      final mockGDrive = _MockGDriveService();
      final mockOneDrive = _MockOneDriveService();
      final controller = StreamController<GoogleSignInAccount?>.broadcast();
      addTearDown(controller.close);

      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => controller.stream);
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(
        () => mockGDrive.authenticate(
          interactive: any(named: 'interactive'),
          screenName: any(named: 'screenName'),
        ),
      ).thenAnswer((_) async => true);
      when(() => mockGDrive.logout()).thenAnswer((_) async {});

      when(() => mockOneDrive.isLoggedIn()).thenAnswer((_) async => false);
      when(() => mockOneDrive.authenticate(interactive: any(named: 'interactive')))
          .thenAnswer((_) async => true);
      when(() => mockOneDrive.logout()).thenAnswer((_) async {});

      final container = ProviderContainer(
        overrides: [
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
        ],
      );
      addTearDown(container.dispose);

      container.read(gDriveAuthStateProvider);
      container.read(oneDriveAuthStateProvider);
      await Future.delayed(Duration.zero);

      controller.add(_FakeGoogleSignInAccount());
      await Future.delayed(Duration.zero);

      await container.read(gDriveAuthStateProvider.notifier).login();
      await container.read(oneDriveAuthStateProvider.notifier).login();
    });

    test('ThemeNotifier and HapticNotifier load and update values', () async {
      SharedPreferences.setMockInitialValues({
        'theme_mode': 'dark',
        'haptic_feedback_level': 'heavy',
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container.read(themeModeProvider);
      container.read(hapticFeedbackProvider);
      await Future.delayed(Duration.zero);

      await container.read(themeModeProvider.notifier).setThemeMode(ThemeMode.light);
      expect(container.read(themeModeProvider), ThemeMode.light);

      await container.read(hapticFeedbackProvider.notifier).setLevel('off');
      expect(container.read(hapticFeedbackProvider), 'off');

      final mockSettings2 = _MockSettingsService();
      when(() => mockSettings2.getThemeMode()).thenAnswer((_) async => 'light');
      final tn = ThemeNotifier(mockSettings2);
      await Future.delayed(const Duration(milliseconds: 20));
      expect(tn.state, ThemeMode.light);
      tn.dispose();
    });
  });

  group('SyncNotifier', () {
    test('syncNow, forceBackup, forceRestore, pending sync, and error handling', () async {
      final mockSync = _MockCloudSyncService();
      final mockSettings = _MockSettingsService();

      when(() => mockSettings.isAutoSyncEnabled()).thenAnswer((_) async => true);
      when(() => mockSettings.setAutoSyncEnabled(false)).thenAnswer((_) async {});

      when(
        () => mockSync.sync(
          interactive: any(named: 'interactive'),
          onBeforeRestore: any(named: 'onBeforeRestore'),
        ),
      ).thenAnswer((inv) async {
        final cb = inv.namedArguments[#onBeforeRestore] as Future<void> Function()?;
        await cb?.call();
      });

      final container = ProviderContainer(
        overrides: [
          cloudSyncServiceProvider.overrideWithValue(mockSync),
          settingsServiceProvider.overrideWithValue(mockSettings),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(syncNotifierProvider.notifier);

      // Test restore path + concurrent pending sync
      final f1 = notifier.syncNow(interactive: false);
      final f2 = notifier.syncNow(interactive: false);
      await Future.wait([f1, f2]);
      await Future.delayed(Duration.zero);

      // Test merge path (onBeforeRestore not called)
      when(
        () => mockSync.sync(
          interactive: any(named: 'interactive'),
          onBeforeRestore: any(named: 'onBeforeRestore'),
        ),
      ).thenAnswer((_) async {});
      await notifier.syncNow(interactive: true);
      expect(container.read(syncNotifierProvider), const AsyncData<void>(null));

      // Test forceBackup & forceRestore
      when(() => mockSync.forceBackup()).thenAnswer((_) async {});
      await notifier.forceBackup();
      expect(container.read(syncNotifierProvider), const AsyncData<void>(null));

      when(
        () => mockSync.forceRestore(
          onBeforeRestore: any(named: 'onBeforeRestore'),
        ),
      ).thenAnswer((inv) async {
        final cb = inv.namedArguments[#onBeforeRestore] as Future<void> Function()?;
        await cb?.call();
      });
      await notifier.forceRestore();
      expect(container.read(syncNotifierProvider), const AsyncData<void>(null));

      // Test non-interactive sync error disables autoSync and handles SecretBoxAuthenticationError
      when(
        () => mockSync.sync(
          interactive: any(named: 'interactive'),
          onBeforeRestore: any(named: 'onBeforeRestore'),
        ),
      ).thenThrow(Exception('SecretBoxAuthenticationError'));
      await notifier.syncNow(interactive: false);
      verify(() => mockSettings.setAutoSyncEnabled(false)).called(1);
      expect(
        container.read(syncNotifierProvider).error.toString(),
        contains('Master password does not match'),
      );

      // Test forceBackup & forceRestore errors
      when(() => mockSync.forceBackup()).thenThrow(Exception('backup err'));
      await notifier.forceBackup();
      expect(container.read(syncNotifierProvider), isA<AsyncError<void>>());

      when(
        () => mockSync.forceRestore(
          onBeforeRestore: any(named: 'onBeforeRestore'),
        ),
      ).thenThrow(Exception('restore err'));
      await notifier.forceRestore();
      expect(container.read(syncNotifierProvider), isA<AsyncError<void>>());
    });
  });

  group('performFullVaultWipe', () {
    test('executes full wipe sequence and resets state', () async {
      final db = AppDatabase(e: NativeDatabase.memory());
      final mockMedia = _MockMediaStorageService();
      final mockClip = _MockClipboardSecurityService();
      final mockMp = _MockMasterPasswordService();
      final mockSettings = _MockSettingsService();
      final mockGDrive = _MockGDriveService();
      final mockOneDrive = _MockOneDriveService();

      when(() => mockMedia.clearAllMedia()).thenAnswer((_) async {});
      when(() => mockMedia.clearDecryptedTempMedia()).thenAnswer((_) async {});
      when(() => mockClip.clearImmediate()).thenAnswer((_) async {});
      when(() => mockMp.factoryReset()).thenAnswer((_) async {});
      when(() => mockSettings.clearAll()).thenAnswer((_) async {});
      when(() => mockGDrive.onCurrentUserChanged)
          .thenAnswer((_) => const Stream.empty());
      when(() => mockGDrive.isLoggedIn(screenName: any(named: 'screenName')))
          .thenAnswer((_) async => false);
      when(() => mockGDrive.logout()).thenAnswer((_) async {});
      when(() => mockOneDrive.logout()).thenAnswer((_) async {});

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          mediaStorageServiceProvider.overrideWithValue(mockMedia),
          clipboardSecurityServiceProvider.overrideWithValue(mockClip),
          masterPasswordServiceProvider.overrideWithValue(mockMp),
          settingsServiceProvider.overrideWithValue(mockSettings),
          gDriveServiceProvider.overrideWithValue(mockGDrive),
          oneDriveServiceProvider.overrideWithValue(mockOneDrive),
        ],
      );
      addTearDown(container.dispose);

      container.read(appLockedProvider.notifier).state = true;
      container.read(authStateProvider.notifier).state = AuthState.authenticated;

      await performFullVaultWipe(container);

      expect(container.read(databaseProvider), isNull);
      expect(container.read(appLockedProvider), isFalse);
      expect(container.read(authStateProvider), AuthState.unauthenticated);
      verify(() => mockMp.factoryReset()).called(1);
      verify(() => mockSettings.clearAll()).called(1);
    });
  });

  group('routerProvider', () {
    testWidgets('redirects and builds routes cleanly', (tester) async {
      final mockMp = _MockMasterPasswordService();
      when(() => mockMp.isSetup()).thenAnswer((_) async => true);
      when(() => mockMp.activeKey).thenReturn(null);
      when(() => mockMp.getRemainingLockoutSeconds()).thenAnswer((_) async => 0);

      final container = ProviderContainer(
        overrides: [
          masterPasswordServiceProvider.overrideWithValue(mockMp),
        ],
      );
      addTearDown(container.dispose);

      final router = container.read(routerProvider);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              FlutterQuillLocalizations.delegate,
            ],
            supportedLocales: const [Locale('en', 'US')],
          ),
        ),
      );
      await tester.pump();

      // Transition authState -> unauthenticated -> authenticated
      container.read(authStateProvider.notifier).state = AuthState.unauthenticated;
      await tester.pump();
      expect(router.routerDelegate.currentConfiguration.uri.path, '/auth');

      container.read(authStateProvider.notifier).state = AuthState.authenticated;
      await tester.pump();
      expect(router.routerDelegate.currentConfiguration.uri.path, '/dashboard');

      // Deep link redirect
      router.go('onevault://auth?code=123');
      await tester.pump();
      expect(router.routerDelegate.currentConfiguration.uri.path, '/dashboard');

      // Error route builder
      router.go('/nonexistent-route-xyz');
      await tester.pump();
      await tester.pump();
      expect(find.text('Error'), findsOneWidget);
      expect(find.text('Return to Dashboard'), findsOneWidget);

      // Navigate through various routes
      router.go('/dashboard?tab=2');
      await tester.pump();
      router.go('/dashboard', extra: 1);
      await tester.pump();
      router.go('/password-list');
      await tester.pump();
      router.go('/password-item/new');
      await tester.pump();
      router.go('/notes-list');
      await tester.pump();
      router.go('/note-editor');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      router.go('/file-manager');
      await tester.pump();
      router.go('/file-manager/trash');
      await tester.pump();
      router.go('/cards-list');
      await tester.pump();
      router.go('/card-editor', extra: const ScannedCardData(cardNumber: '4111'));
      await tester.pump();
      router.go(
        '/card-editor',
        extra: PaymentCardModel(
          id: 'c1',
          title: 'Card',
          cardholderName: 'A',
          cardNumber: '4111',
          expiryDate: '12/30',
          cvv: '123',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      await tester.pump();
      router.go('/card-editor');
      await tester.pump();
      router.go('/settings');
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });

  group('VaultApp lifecycle & build', () {
    testWidgets('VaultApp builds MaterialApp.router cleanly', (tester) async {
      final mockMp = _MockMasterPasswordService();
      when(() => mockMp.isSetup()).thenAnswer((_) async => true);
      when(() => mockMp.activeKey).thenReturn(null);
      when(() => mockMp.getRemainingLockoutSeconds()).thenAnswer((_) async => 0);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            masterPasswordServiceProvider.overrideWithValue(mockMp),
            authStateProvider.overrideWith((ref) => AuthState.authenticated),
          ],
          child: const VaultApp(),
        ),
      );
      await tester.pump();
      expect(find.byType(MaterialApp), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
