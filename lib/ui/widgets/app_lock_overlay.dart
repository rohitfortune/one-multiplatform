import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers.dart';
import '../../data/database/database.dart';
import '../../features/cards/cards_provider.dart';
import '../../features/notes/notes_provider.dart';
import '../../features/notes/presentation/note_editor_screen.dart';
import '../../features/file_manager/offline_files_provider.dart';
import 'lock_screen_reset_dialog.dart';

class AppLockOverlay extends ConsumerStatefulWidget {
  final Widget child;
  const AppLockOverlay({super.key, required this.child});

  @override
  ConsumerState<AppLockOverlay> createState() => _AppLockOverlayState();
}

class _AppLockOverlayState extends ConsumerState<AppLockOverlay>
    with WidgetsBindingObserver {
  bool _showPasswordInput = kIsWeb;
  final _pwdController = TextEditingController();
  DateTime? _pausedAt;
  Timer? _lockTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _lockTimer?.cancel();
    _pwdController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  int _remainingLockout = 0;

  void _lockVault() {
    final db = ref.read(databaseProvider);
    ref.read(databaseProvider.notifier).state = null;
    db?.close();
    ref.read(masterPasswordServiceProvider).lock();
    try {
      ref.read(clipboardSecurityServiceProvider).clearImmediate();
    } catch (_) {}
    try {
      ref.read(passwordsProvider.notifier).clearOnLock();
    } catch (_) {}
    try {
      ref.read(notesProvider.notifier).clearOnLock();
    } catch (_) {}
    try {
      ref.read(cardsProvider.notifier).clearOnLock();
    } catch (_) {}
    try {
      ref.read(offlineFilesProvider.notifier).clearOnLock();
      OfflineFilesNotifier.clearDecryptedTempFiles();
    } catch (_) {}
    try {
      ref.read(mediaStorageServiceProvider).clearDecryptedTempMedia();
    } catch (_) {}
    try {
      clearSketchCache();
    } catch (_) {}
    _pwdController.clear();
    ref.read(appLockedProvider.notifier).state = true;
  }

  void _reloadProvidersAfterUnlock() {
    ref.invalidate(passwordsProvider);
    ref.invalidate(notesProvider);
    ref.invalidate(cardsProvider);
    ref.invalidate(offlineFilesProvider);
  }

  Duration? _timeoutDuration(String timeout) => switch (timeout) {
    '30sec' => const Duration(seconds: 30),
    '1min' => const Duration(minutes: 1),
    _ => null,
  };

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    final settings = ref.read(settingsServiceProvider);
    final isAppLockEnabled = await settings.isAppLockEnabled();
    final isAuthenticated =
        ref.read(authStateProvider) == AuthState.authenticated;

    if (!isAppLockEnabled || !isAuthenticated) {
      _lockTimer?.cancel();
      _pausedAt = null;
      return;
    }

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _pausedAt = DateTime.now();
      final timeoutDuration = _timeoutDuration(
        await settings.getAppLockTimeout(),
      );

      if (timeoutDuration != null) {
        _lockTimer?.cancel();
        _lockTimer = Timer(timeoutDuration, () {
          if (mounted &&
              ref.read(authStateProvider) == AuthState.authenticated) {
            _lockVault();
          }
        });
      } else {
        // Immediately
        _lockVault();
      }
    } else if (state == AppLifecycleState.resumed) {
      _lockTimer?.cancel();
      if (_pausedAt != null) {
        final timeoutDuration = _timeoutDuration(
          await settings.getAppLockTimeout(),
        );
        final elapsed = DateTime.now().difference(_pausedAt!);
        _pausedAt = null;

        if (timeoutDuration != null) {
          if (elapsed.isNegative || elapsed >= timeoutDuration) {
            _lockVault();
          }
        } else {
          // Immediately
          _lockVault();
        }
      }
    }
  }

  Future<void> _unlock() async {
    final isBioEnabled = await ref
        .read(settingsServiceProvider)
        .isBiometricsEnabled();
    if (isBioEnabled) {
      final success = await ref.read(biometricServiceProvider).authenticate();
      if (success) {
        final storedPwd = await ref
            .read(masterPasswordServiceProvider)
            .retrievePasswordForBiometrics();
        if (storedPwd != null) {
          final unlocked = await ref
              .read(masterPasswordServiceProvider)
              .unlock(storedPwd);
          if (unlocked) {
            final hexKey = ref.read(masterPasswordServiceProvider).activeHexKey;
            ref.read(databaseProvider.notifier).state =
                AppDatabase(hexKey: hexKey);
            _reloadProvidersAfterUnlock();
            ref.read(appLockedProvider.notifier).state = false;
            return;
          }
        }
      }
    }

    // Fallback or if biometrics disabled: require password directly in UI
    if (mounted) {
      setState(() {
        _showPasswordInput = true;
      });
    }
  }

  Future<void> _submitPassword() async {
    final remaining = await ref
        .read(masterPasswordServiceProvider)
        .getRemainingLockoutSeconds();
    if (remaining > 0) {
      setState(() => _remainingLockout = remaining);
      return;
    }

    final success = await ref
        .read(masterPasswordServiceProvider)
        .unlock(_pwdController.text.trim());
    if (success) {
      final hexKey = ref.read(masterPasswordServiceProvider).activeHexKey;
      ref.read(databaseProvider.notifier).state = AppDatabase(hexKey: hexKey);
      _reloadProvidersAfterUnlock();
      _pwdController.clear();
      setState(() {
        _showPasswordInput = false;
        _remainingLockout = 0;
      });
      ref.read(appLockedProvider.notifier).state = false;
    } else {
      final rem = await ref
          .read(masterPasswordServiceProvider)
          .getRemainingLockoutSeconds();
      if (mounted) {
        _pwdController.clear();
        setState(() => _remainingLockout = rem);
      }
    }
  }
  bool _showResetDialog = false;

  Future<void> _promptReset() async {
    final bioService = ref.read(biometricServiceProvider);
    final canVerifyDevice = await bioService.canCheckBiometrics();
    if (canVerifyDevice) {
      final authenticated = await bioService.authenticate(
        localizedReason: 'Verify your device lock to reset vault',
      );
      if (!authenticated || !mounted) return;
    }

    if (mounted) {
      setState(() {
        _showResetDialog = true;
      });
    }
  }
  Future<void> _performReset() async {
    await performFullVaultWipe(ref);

    if (mounted) {
      _pwdController.clear();
      setState(() {
        _showPasswordInput = false;
        _showResetDialog = false;
      });
    }
  }

  bool _obscureText = true;

  @override
  Widget build(BuildContext context) {
    final isLocked = ref.watch(appLockedProvider);
    final theme = Theme.of(context);

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: theme.scaffoldBackgroundColor,
        child: Stack(
          children: [
            widget.child,
            if (isLocked)
              Positioned.fill(
                child: Scaffold(
                  backgroundColor: theme.scaffoldBackgroundColor,
                  body: SafeArea(
                    child: Stack(
                      children: [
                        Positioned(
                          top: 8,
                          right: 8,
                          child: GestureDetector(
                            onTap: _promptReset,
                            child: const Padding(
                              padding: EdgeInsets.all(16.0),
                              child: Icon(Icons.logout_rounded, color: Colors.grey),
                            ),
                          ),
                        ),
                        Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 32.0,
                          vertical: 24.0,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(24),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primaryContainer
                                    .withValues(alpha: 0.5),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.lock_person_rounded,
                                size: 72,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            const SizedBox(height: 32),
                            Text(
                              'Vault Locked',
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Enter your master password to unlock.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 48),

                            if (_showPasswordInput || kIsWeb) ...[
                              if (_remainingLockout > 0) ...[
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  margin: const EdgeInsets.only(bottom: 16),
                                  decoration: BoxDecoration(
                                    color: Colors.red.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: Colors.red.shade400),
                                  ),
                                  child: Text(
                                    'Locked for $_remainingLockout seconds.',
                                    style: const TextStyle(
                                      color: Colors.red,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                              TextField(
                                controller: _pwdController,
                                obscureText: _obscureText,
                                autocorrect: false,
                                enableSuggestions: false,
                                textCapitalization: TextCapitalization.none,
                                keyboardType: TextInputType.visiblePassword,
                                onSubmitted: (_) => _submitPassword(),
                                textInputAction: TextInputAction.done,
                                decoration: InputDecoration(
                                  labelText: 'Master Password',
                                  prefixIcon: const Icon(Icons.key_rounded),
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      _obscureText
                                          ? Icons.visibility_rounded
                                          : Icons.visibility_off_rounded,
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _obscureText = !_obscureText;
                                      });
                                    },
                                  ),
                                  filled: true,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide.none,
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(
                                      color: theme.colorScheme.primary,
                                      width: 2,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 32),
                              FilledButton(
                                onPressed: _submitPassword,
                                style: FilledButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                                child: const Text(
                                  'Unlock Vault',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              if (!kIsWeb)
                                TextButton.icon(
                                  onPressed: _unlock,
                                  icon: Icon(
                                    Icons.fingerprint,
                                    size: 20,
                                    color: theme.colorScheme.primary,
                                  ),
                                  label: Text(
                                    'Use Biometrics',
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      color: theme.colorScheme.primary,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                            ] else if (!kIsWeb) ...[
                              FilledButton.icon(
                                onPressed: _unlock,
                                icon: const Icon(Icons.fingerprint),
                                label: const Text(
                                  'Unlock Vault',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                style: FilledButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              TextButton.icon(
                                onPressed: () {
                                  setState(() {
                                    _showPasswordInput = true;
                                  });
                                },
                                icon: Icon(
                                  Icons.key_rounded,
                                  size: 20,
                                  color: theme.colorScheme.primary,
                                ),
                                label: Text(
                                  'Use Password',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_showResetDialog)
              Positioned.fill(
                child: Container(
                  color: Colors.black54,
                  child: Center(
                    child: LockScreenResetDialog(
                      onCancel: () => setState(() => _showResetDialog = false),
                      onConfirm: _performReset,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
