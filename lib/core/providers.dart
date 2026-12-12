import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'security/crypto_service.dart';
import 'security/master_password_service.dart';
import 'security/secret_key_service.dart';
import '../features/file_manager/file_manager_provider.dart';
import '../features/sync/cloud_sync_service.dart';
import '../features/sync/vault_backup_service.dart';
import 'services/biometric_service.dart';
import 'services/settings_service.dart';
import '../../data/database/database.dart';
import '../../data/database/connection/connection.dart';
import '../data/repositories/password_repository.dart';
import '../features/notes/notes_provider.dart';
import '../features/notes/presentation/note_editor_screen.dart';
import '../features/file_manager/offline_files_provider.dart';
import '../features/cards/cards_provider.dart';
import 'services/crash_reporting_service.dart';
import 'services/media_storage_service.dart';
import 'services/clipboard_security_service.dart';
import 'services/tip_jar_service.dart';

// Crash Reporting
final crashReportingProvider = Provider<CrashReportingService>((ref) {
  final settings = ref.watch(settingsServiceProvider);
  return SentryCrashReporter(settings); 
});

// Database (Lifecycle-managed, null when locked)
final databaseProvider = StateProvider<AppDatabase?>((ref) => null);

// Services
final cryptoServiceProvider = Provider<CryptoService>((ref) {
  return CryptoService();
});

final secretKeyServiceProvider = Provider<SecretKeyService>((ref) {
  return SecretKeyService();
});

final masterPasswordServiceProvider = Provider<MasterPasswordService>((ref) {
  final crypto = ref.watch(cryptoServiceProvider);
  final secretKey = ref.watch(secretKeyServiceProvider);
  return MasterPasswordService(crypto, secretKey);
});

final cloudSyncServiceProvider = Provider<CloudSyncService>((ref) {
  final crypto = ref.watch(cryptoServiceProvider);
  final masterPassword = ref.watch(masterPasswordServiceProvider);
  final gDrive = ref.watch(gDriveServiceProvider);
  final settings = ref.watch(settingsServiceProvider);
  final db = ref.watch(databaseProvider);
  final media = ref.watch(mediaStorageServiceProvider);
  final secretKey = ref.watch(secretKeyServiceProvider);
  return CloudSyncService(
    crypto,
    masterPassword,
    gDrive,
    settings,
    db,
    media,
    secretKey,
  );
});

final vaultBackupServiceProvider = Provider<VaultBackupService>((ref) {
  final crypto = ref.watch(cryptoServiceProvider);
  final masterPassword = ref.watch(masterPasswordServiceProvider);
  final secretKey = ref.watch(secretKeyServiceProvider);
  return VaultBackupService(crypto, masterPassword, secretKey);
});

final biometricServiceProvider = Provider<BiometricService>((ref) {
  return BiometricService();
});

final settingsServiceProvider = Provider<SettingsService>((ref) {
  return SettingsService();
});

final mediaStorageServiceProvider = Provider<MediaStorageService>((ref) {
  final crypto = ref.watch(cryptoServiceProvider);
  return MediaStorageService(crypto);
});

final clipboardSecurityServiceProvider =
    Provider<ClipboardSecurityService>((ref) {
  final service = ClipboardSecurityService();
  ref.onDispose(() => service.dispose());
  return service;
});

final tipJarServiceProvider = Provider<TipJarService>((ref) {
  final service = TipJarService();
  ref.onDispose(() => service.dispose());
  return service;
});

final passwordRepositoryProvider = Provider<PasswordRepository>((ref) {
  final db = ref.watch(databaseProvider);
  final passwordService = ref.watch(masterPasswordServiceProvider);
  final cryptoService = ref.watch(cryptoServiceProvider);
  return PasswordRepository(db, passwordService, cryptoService);
});

// Vault Items (Passwords) State Notifier
class PasswordsNotifier extends StateNotifier<AsyncValue<List<PasswordModel>>> {
  final PasswordRepository _repository;
  final Ref _ref;
  String _searchQuery = '';

  PasswordsNotifier(this._repository, this._ref)
    : super(const AsyncValue.loading()) {
    loadItems();
  }

  Future<void> loadItems() async {
    try {
      state = const AsyncValue.loading();
      final items = await _repository.getAllItems();
      if (!mounted) return;
      state = AsyncValue.data(items);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  void setSearchQuery(String query) {
    _searchQuery = query.trim().toLowerCase();
    state = state.whenData((items) => List.of(items));
  }

  String get searchQuery => _searchQuery;

  void clearOnLock() {
    _searchQuery = '';
    state = const AsyncValue.data([]);
  }

  Future<void> saveItem(PasswordModel item) async {
    await _repository.saveItem(item);
    await loadItems();
    _ref.read(syncNotifierProvider.notifier).syncNow();
  }

  Future<void> deleteItem(String id) async {
    await _repository.deleteItem(id);
    await loadItems();
    _ref.read(syncNotifierProvider.notifier).syncNow();
  }
}

final passwordsProvider =
    StateNotifierProvider<PasswordsNotifier, AsyncValue<List<PasswordModel>>>((
      ref,
    ) {
      final repo = ref.watch(passwordRepositoryProvider);
      return PasswordsNotifier(repo, ref);
    });

final filteredPasswordsProvider = Provider<AsyncValue<List<PasswordModel>>>((
  ref,
) {
  final itemsState = ref.watch(passwordsProvider);
  final searchQuery = ref.watch(passwordsProvider.notifier).searchQuery;

  return itemsState.whenData((items) {
    final query = searchQuery.trim().toLowerCase();
    if (query.isEmpty) return items;
    return items.where((item) {
      return item.title.toLowerCase().contains(query) ||
          (item.username?.toLowerCase().contains(query) ?? false) ||
          (item.url?.toLowerCase().contains(query) ?? false) ||
          (item.notes?.toLowerCase().contains(query) ?? false);
    }).toList();
  });
});

// Auth State
enum AuthState { initializing, unauthenticated, authenticated }

final authStateProvider = StateProvider<AuthState>(
  (ref) => AuthState.initializing,
);

final appLockedProvider = StateProvider<bool>((ref) => false);

class CloudAuthNotifier extends StateNotifier<AsyncValue<bool>> {
  final Future<bool> Function() _checkAuth;
  final Future<void> Function() _logoutAction;
  final Future<bool> Function() _loginAction;

  CloudAuthNotifier({
    required this._checkAuth,
    required this._logoutAction,
    required this._loginAction,
  }) : super(const AsyncValue.loading()) {
    checkStatus();
  }

  Future<void> checkStatus() async {
    state = const AsyncValue.loading();
    try {
      final isLoggedIn = await _checkAuth();
      state = AsyncValue.data(isLoggedIn);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> login() async {
    state = const AsyncValue.loading();
    try {
      final success = await _loginAction();
      state = AsyncValue.data(success);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> logout() async {
    state = const AsyncValue.loading();
    try {
      await _logoutAction();
      state = const AsyncValue.data(false);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }
}

final gDriveAuthStateProvider =
    StateNotifierProvider<CloudAuthNotifier, AsyncValue<bool>>((ref) {
      final gDrive = ref.watch(gDriveServiceProvider);
      final notifier = CloudAuthNotifier(
        checkAuth: () => gDrive.isLoggedIn(screenName: 'GDriveAuthStateProvider'),
        loginAction: () => gDrive.authenticate(
          interactive: true,
          screenName: 'GDriveAuthStateProvider',
        ),
        logoutAction: gDrive.logout,
      );
      final sub = gDrive.onCurrentUserChanged.listen((account) {
        if (account != null) {
          notifier.checkStatus();
        }
      });
      ref.onDispose(() => sub.cancel());
      return notifier;
    });

final oneDriveAuthStateProvider =
    StateNotifierProvider<CloudAuthNotifier, AsyncValue<bool>>((ref) {
      final oneDrive = ref.watch(oneDriveServiceProvider);
      return CloudAuthNotifier(
        checkAuth: oneDrive.isLoggedIn,
        loginAction: () => oneDrive.authenticate(interactive: true),
        logoutAction: oneDrive.logout,
      );
    });

class ThemeNotifier extends StateNotifier<ThemeMode> {
  final SettingsService _settingsService;

  ThemeNotifier(this._settingsService) : super(ThemeMode.system) {
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final themeStr = await _settingsService.getThemeMode();
    state = _parseThemeMode(themeStr);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    await _settingsService.setThemeMode(mode.name);
  }

  ThemeMode _parseThemeMode(String themeStr) {
    switch (themeStr) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'system':
      default:
        return ThemeMode.system;
    }
  }
}

final themeModeProvider = StateNotifierProvider<ThemeNotifier, ThemeMode>((
  ref,
) {
  final settings = ref.watch(settingsServiceProvider);
  return ThemeNotifier(settings);
});

class HapticNotifier extends StateNotifier<String> {
  final SettingsService _settingsService;

  HapticNotifier(this._settingsService) : super('light') {
    _loadLevel();
  }

  Future<void> _loadLevel() async {
    state = await _settingsService.getHapticFeedbackLevel();
  }

  Future<void> setLevel(String level) async {
    await _settingsService.setHapticFeedbackLevel(level);
    state = level;
  }
}

final hapticFeedbackProvider = StateNotifierProvider<HapticNotifier, String>((
  ref,
) {
  final settings = ref.watch(settingsServiceProvider);
  return HapticNotifier(settings);
});

class DashboardTransparencyNotifier extends StateNotifier<double> {
  final SettingsService _settingsService;

  DashboardTransparencyNotifier(this._settingsService) : super(1.0) {
    _loadTransparency();
  }

  Future<void> _loadTransparency() async {
    state = await _settingsService.getDashboardTransparency();
  }

  Future<void> setTransparency(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    state = clamped;
    await _settingsService.setDashboardTransparency(clamped);
  }
}

final dashboardTransparencyProvider =
    StateNotifierProvider<DashboardTransparencyNotifier, double>((ref) {
  final settings = ref.watch(settingsServiceProvider);
  return DashboardTransparencyNotifier(settings);
});

class SyncNotifier extends StateNotifier<AsyncValue<void>> {
  final Ref _ref;
  bool _hasPendingSync = false;

  SyncNotifier(this._ref) : super(const AsyncData(null));

  Future<void> syncNow({bool interactive = false}) async {
    if (state is AsyncLoading) {
      _hasPendingSync = true;
      return;
    }
    state = const AsyncLoading();
    try {
      final syncService = _ref.read(cloudSyncServiceProvider);
      bool didRestore = false;
      await syncService.sync(
        interactive: interactive,
        onBeforeRestore: () async {
          // We don't close the DB here because CloudSyncService needs it to wipe and insert tables.
          didRestore = true;
        },
      );
      if (didRestore) {
        _ref.invalidate(passwordsProvider);
        _ref.invalidate(passwordRepositoryProvider);
        _ref.invalidate(notesRepositoryProvider);
        _ref.invalidate(notesProvider);
        _ref.invalidate(cardsRepositoryProvider);
        _ref.invalidate(cardsProvider);
      } else {
        // If a merge occurred, refresh UI providers to load merged data from the open DB
        _ref.invalidate(passwordsProvider);
        // Note: For StateNotifierProviders, invalidating the repository or provider works.
        _ref.invalidate(passwordRepositoryProvider);
        _ref.invalidate(notesRepositoryProvider);
        _ref.invalidate(notesProvider);
        _ref.invalidate(cardsRepositoryProvider);
        _ref.invalidate(cardsProvider);
      }
      state = const AsyncData(null);
    } catch (e, st) {
      if (!interactive) {
        try {
          final settings = _ref.read(settingsServiceProvider);
          final autoSync = await settings.isAutoSyncEnabled();
          if (autoSync) {
            await settings.setAutoSyncEnabled(false);
          }
        } catch (_) {}
      }
      _handleError(e, st);
    } finally {
      if (_hasPendingSync) {
        _hasPendingSync = false;
        Future.microtask(() => syncNow(interactive: false));
      }
    }
  }

  Future<void> forceBackup() async {
    if (state is AsyncLoading) return;
    state = const AsyncLoading();
    try {
      final syncService = _ref.read(cloudSyncServiceProvider);
      await syncService.forceBackup();
      state = const AsyncData(null);
    } catch (e, st) {
      _handleError(e, st);
    }
  }

  Future<void> forceRestore() async {
    if (state is AsyncLoading) return;
    state = const AsyncLoading();
    try {
      final syncService = _ref.read(cloudSyncServiceProvider);
      bool didRestore = false;
      await syncService.forceRestore(
        onBeforeRestore: () async {
          // We don't close the DB here because CloudSyncService needs it to wipe and insert tables.
          didRestore = true;
        },
      );
      if (didRestore) {
        _ref.invalidate(passwordsProvider);
        _ref.invalidate(passwordRepositoryProvider);
        _ref.invalidate(notesRepositoryProvider);
        _ref.invalidate(notesProvider);
        _ref.invalidate(cardsRepositoryProvider);
        _ref.invalidate(cardsProvider);
      }
      state = const AsyncData(null);
    } catch (e, st) {
      _handleError(e, st);
    }
  }

  void _handleError(Object e, StackTrace st) {
    if (e.toString().contains('SecretBoxAuthenticationError') ||
        e.toString().contains('wrong message authentication code') ||
        e.toString().contains('Passphrase or Secret Key is incorrect')) {
      state = AsyncError(
        'Master password does not match the backup data. Please use the correct master password.',
        st,
      );
    } else {
      state = AsyncError(e, st);
    }
  }
}

final syncNotifierProvider =
    StateNotifierProvider<SyncNotifier, AsyncValue<void>>((ref) {
      return SyncNotifier(ref);
    });

/// Atomically wipes the local vault:
/// 1. Closes the active database connection
/// 2. Deletes SQLite database files (main db, wal, shm)
/// 3. Purges all Media/ files
/// 4. Purges all offline files
/// 5. Clears clipboard secrets immediately
/// 6. Deletes Secure Storage items and Secret Key
/// 7. Clears Settings & SharedPreferences
/// 8. Signs out from Cloud providers
/// 9. Invalidates all Riverpod cache providers
/// 10. Resets AuthState to unauthenticated
Future<void> performFullVaultWipe(dynamic ref) async {
  try {
    final db = ref.read(databaseProvider);
    ref.read(databaseProvider.notifier).state = null;
    await db?.close();
  } catch (_) {}

  try {
    await deleteDatabaseFiles();
  } catch (_) {}

  try {
    await ref.read(mediaStorageServiceProvider).clearAllMedia();
    await ref.read(mediaStorageServiceProvider).clearDecryptedTempMedia();
  } catch (_) {}

  try {
    clearSketchCache();
  } catch (_) {}

  try {
    await ref.read(offlineFilesProvider.notifier).clearAllOfflineFiles();
    await OfflineFilesNotifier.clearDecryptedTempFiles();
  } catch (_) {}

  try {
    await ref.read(clipboardSecurityServiceProvider).clearImmediate();
  } catch (_) {}

  try {
    await ref.read(masterPasswordServiceProvider).factoryReset();
  } catch (_) {}

  try {
    await ref.read(settingsServiceProvider).clearAll();
  } catch (_) {}

  try {
    await ref.read(gDriveAuthStateProvider.notifier).logout();
  } catch (_) {}

  try {
    await ref.read(oneDriveServiceProvider).logout();
  } catch (_) {}

  ref.invalidate(passwordsProvider);
  ref.invalidate(passwordRepositoryProvider);
  ref.invalidate(notesProvider);
  ref.invalidate(notesRepositoryProvider);
  ref.invalidate(cardsProvider);
  ref.invalidate(cardsRepositoryProvider);
  ref.invalidate(offlineFilesProvider);

  ref.read(appLockedProvider.notifier).state = false;
  ref.read(authStateProvider.notifier).state = AuthState.unauthenticated;
}
