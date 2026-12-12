import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers.dart';
import '../../core/utils/passphrase_generator.dart';
import '../../data/database/database.dart';
import '../../features/file_manager/file_manager_provider.dart';
import '../../features/notes/notes_provider.dart';
import '../../features/cards/cards_provider.dart';
import '../../features/file_manager/offline_files_provider.dart';
import '../widgets/lock_screen_reset_dialog.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _restorePassphraseController = TextEditingController();
  final _restoreSecretKeyController = TextEditingController();

  bool _isSetup = false;
  bool _isBioEnabled = false;
  bool _obscureText = true;
  bool _isRestoring = false;
  int _createModeTab = 0; // 0 = Create New, 1 = Restore Existing

  int _remainingLockout = 0;
  Timer? _lockoutTimer;

  PassphraseStrength _strength = const PassphraseStrength(
    level: StrengthLevel.veryWeak,
    score: 0,
    label: 'Empty',
    color: Colors.grey,
    isAcceptable: false,
  );

  @override
  void initState() {
    super.initState();
    _passwordController.addListener(_onPasswordChanged);
    _checkSetup();
  }

  @override
  void dispose() {
    _passwordController.removeListener(_onPasswordChanged);
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _restorePassphraseController.dispose();
    _restoreSecretKeyController.dispose();
    _lockoutTimer?.cancel();
    super.dispose();
  }

  void _onPasswordChanged() {
    setState(() {
      _strength = PassphraseGenerator.evaluateStrength(_passwordController.text);
    });
  }

  Future<void> _checkSetup() async {
    final setup = await ref.read(masterPasswordServiceProvider).isSetup();
    final isBioEnabled =
        await ref.read(settingsServiceProvider).isBiometricsEnabled();
    final remaining =
        await ref.read(masterPasswordServiceProvider).getRemainingLockoutSeconds();

    setState(() {
      _isSetup = setup;
      _isBioEnabled = isBioEnabled;
      _remainingLockout = remaining;
    });

    if (remaining > 0) {
      _startLockoutCountdown();
    }

    if (setup && isBioEnabled && remaining == 0) {
      await _triggerBiometrics();
    }
  }

  void _startLockoutCountdown() {
    _lockoutTimer?.cancel();
    _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_remainingLockout <= 1) {
        timer.cancel();
        setState(() => _remainingLockout = 0);
      } else {
        setState(() => _remainingLockout--);
      }
    });
  }

  Future<void> _triggerBiometrics() async {
    final isBioEnabled =
        await ref.read(settingsServiceProvider).isBiometricsEnabled();
    if (isBioEnabled) {
      final bioSuccess =
          await ref.read(biometricServiceProvider).authenticate();
      if (bioSuccess) {
        final storedPwd = await ref
            .read(masterPasswordServiceProvider)
            .retrievePasswordForBiometrics();
        if (storedPwd != null) {
          final success =
              await ref.read(masterPasswordServiceProvider).unlock(storedPwd);
          if (success) {
            final hexKey =
                ref.read(masterPasswordServiceProvider).activeHexKey;
            ref.read(databaseProvider.notifier).state =
                AppDatabase(hexKey: hexKey);
            ref.read(authStateProvider.notifier).state =
                AuthState.authenticated;
          } else {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Biometric credential verification failed. Please enter your Master Passphrase.',
                  ),
                ),
              );
            }
          }
        }
      }
    }
  }

  Future<void> _submitUnlock() async {
    if (_remainingLockout > 0) return;

    final pwd = _passwordController.text.trim();
    if (pwd.isEmpty) return;

    final success =
        await ref.read(masterPasswordServiceProvider).unlock(pwd);
    if (success) {
      final isBioEnabled =
          await ref.read(settingsServiceProvider).isBiometricsEnabled();
      if (isBioEnabled) {
        await ref
            .read(masterPasswordServiceProvider)
            .storePasswordForBiometrics(pwd);
      }

      final hexKey = ref.read(masterPasswordServiceProvider).activeHexKey;
      ref.read(databaseProvider.notifier).state =
          AppDatabase(hexKey: hexKey);
      ref.read(authStateProvider.notifier).state = AuthState.authenticated;
    } else {
      final remaining = await ref
          .read(masterPasswordServiceProvider)
          .getRemainingLockoutSeconds();
      setState(() {
        _remainingLockout = remaining;
        _passwordController.clear();
      });

      if (remaining > 0) {
        _startLockoutCountdown();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.red.shade800,
              content: Text(
                'Too many failed attempts. Locked for $remaining seconds.',
              ),
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              duration: Duration(seconds: 2),
              content: Text('Invalid master passphrase.'),
            ),
          );
        }
      }
    }
  }

  Future<void> _submitCreateVault() async {
    final pwd = _passwordController.text.trim();
    final confirm = _confirmPasswordController.text.trim();

    if (pwd.length < 12) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Passphrase must be at least 12 characters long.'),
        ),
      );
      return;
    }

    if (pwd != confirm) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Passphrases do not match.')),
      );
      return;
    }

    if (!_strength.isAcceptable) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please choose a stronger passphrase or generate a Diceware phrase.',
          ),
        ),
      );
      return;
    }

    await ref.read(masterPasswordServiceProvider).setupMasterPassword(pwd);
    final hexKey = ref.read(masterPasswordServiceProvider).activeHexKey;
    ref.read(databaseProvider.notifier).state = AppDatabase(hexKey: hexKey);
    try {
      await ref.read(cloudSyncServiceProvider).uploadSecretKeyEnvelope(pwd);
    } catch (_) {}
    ref.read(authStateProvider.notifier).state = AuthState.authenticated;
  }

  void _generateDiceware() {
    final phrase = PassphraseGenerator.generatePassphrase(wordCount: 6);
    setState(() {
      _passwordController.text = phrase;
      _confirmPasswordController.text = phrase;
      _obscureText = false; // Show so the user can read and note it
    });
    ref.read(clipboardSecurityServiceProvider).copySensitiveSecret(phrase);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          '6-word Diceware generated & copied to clipboard (clears in 45s).',
        ),
        duration: Duration(seconds: 3),
      ),
    );
  }

  Future<void> _restoreFromOneVaultFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: false,
      withData: true,
    );

    if (result == null || result.files.isEmpty) return;
    final fileBytes = result.files.single.bytes;
    if (fileBytes == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to read backup file.')),
        );
      }
      return;
    }

    if (!mounted) return;

    // Show dialog requesting Passphrase AND Secret Key
    showDialog(
      context: context,
      builder: (ctx) {
        bool obscureRestorePwd = true;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('Restore .onevault Backup'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Enter your Master Passphrase and 128-bit Secret Key to decrypt your offline backup.',
                      style: TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _restorePassphraseController,
                      obscureText: obscureRestorePwd,
                      autocorrect: false,
                      enableSuggestions: false,
                      textCapitalization: TextCapitalization.none,
                      keyboardType: TextInputType.visiblePassword,
                      decoration: InputDecoration(
                        labelText: 'Master Passphrase',
                        prefixIcon: const Icon(Icons.password),
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscureRestorePwd
                                ? Icons.visibility
                                : Icons.visibility_off,
                          ),
                          onPressed: () => setDialogState(
                            () => obscureRestorePwd = !obscureRestorePwd,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _restoreSecretKeyController,
                      autocorrect: false,
                      enableSuggestions: false,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Secret Key (e.g. A3K9-7M2P...)',
                        prefixIcon: Icon(Icons.vpn_key),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    _restorePassphraseController.clear();
                    _restoreSecretKeyController.clear();
                    Navigator.pop(ctx);
                  },
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () async {
                    final pwd = _restorePassphraseController.text.trim();
                    final key = _restoreSecretKeyController.text.trim();
                    if (pwd.isEmpty || key.isEmpty) return;

                    Navigator.pop(ctx);
                    setState(() => _isRestoring = true);

                    try {
                      final existingDb = ref.read(databaseProvider);
                      final restoredDb = await ref
                          .read(vaultBackupServiceProvider)
                          .restoreInitialVaultFromBackup(
                            backupBytes: fileBytes,
                            passphrase: pwd,
                            secretKey: key,
                            existingDbToClose: existingDb,
                          );

                      ref.read(databaseProvider.notifier).state = restoredDb;
                      ref.invalidate(passwordsProvider);
                      ref.invalidate(passwordRepositoryProvider);
                      ref.invalidate(notesProvider);
                      ref.invalidate(notesRepositoryProvider);
                      ref.invalidate(cardsProvider);
                      ref.invalidate(cardsRepositoryProvider);
                      ref.invalidate(offlineFilesProvider);
                      ref.read(authStateProvider.notifier).state =
                          AuthState.authenticated;
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            backgroundColor: Colors.red,
                            content: Text('Restore failed: $e'),
                          ),
                        );
                      }
                    } finally {
                      _restorePassphraseController.clear();
                      _restoreSecretKeyController.clear();
                      if (mounted) setState(() => _isRestoring = false);
                    }
                  },
                  child: const Text('Restore'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _restoreFromGoogleDrive() async {
    setState(() => _isRestoring = true);
    try {
      final gdrive = ref.read(gDriveServiceProvider);
      final signedIn = await gdrive.authenticate(interactive: true);
      if (!signedIn) {
        setState(() => _isRestoring = false);
        return;
      }

      // Check for remote backup file and secret key envelope in appDataFolder
      final backupMeta = await gdrive.getFileMetadata(
        'vault_backup.enc',
        'appDataFolder',
        interactive: false,
      );

      if (backupMeta == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No vault backup found in Google Drive appDataFolder.'),
            ),
          );
        }
        setState(() => _isRestoring = false);
        return;
      }

      // Prompt for passphrase to decrypt cloud secret key and vault backup
      if (!mounted) return;
      setState(() => _isRestoring = false);
      showDialog(
        context: context,
        builder: (ctx) {
          bool obscurePwd = true;
          return StatefulBuilder(
            builder: (ctx, setDialogState) {
              return AlertDialog(
                title: const Text('Google Drive Restore'),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Enter your Master Passphrase to decrypt your cloud vault.',
                        style: TextStyle(fontSize: 13),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _restorePassphraseController,
                        obscureText: obscurePwd,
                        autocorrect: false,
                        enableSuggestions: false,
                        textCapitalization: TextCapitalization.none,
                        keyboardType: TextInputType.visiblePassword,
                        decoration: InputDecoration(
                          labelText: 'Master Passphrase',
                          prefixIcon: const Icon(Icons.password),
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscurePwd ? Icons.visibility : Icons.visibility_off,
                            ),
                            onPressed: () => setDialogState(
                              () => obscurePwd = !obscurePwd,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () {
                      _restorePassphraseController.clear();
                      _restoreSecretKeyController.clear();
                      Navigator.pop(ctx);
                    },
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () async {
                      final pwd = _restorePassphraseController.text.trim();
                      if (pwd.isEmpty) return;
                      Navigator.pop(ctx);

                      setState(() => _isRestoring = true);
                      try {
                        // Check for secret key envelope
                        final secretKeyMeta = await gdrive.getFileMetadata(
                          'vault_secret_key.enc',
                          'appDataFolder',
                          interactive: false,
                        );

                        String? secretKey;
                        if (secretKeyMeta != null) {
                          final envelopeBytes = await gdrive.downloadFileAsBytes(
                            secretKeyMeta['id'],
                            interactive: false,
                          );
                          secretKey = await ref
                              .read(secretKeyServiceProvider)
                              .decryptSecretKeyFromCloud(pwd, envelopeBytes);
                        }

                        if (secretKey != null && secretKey.isNotEmpty) {
                          final backupBytes = await gdrive.downloadFileAsBytes(
                            backupMeta['id'],
                            interactive: false,
                          );

                          final existingDb = ref.read(databaseProvider);
                          final restoredDb = await ref
                              .read(cloudSyncServiceProvider)
                              .restoreInitialVaultFromCloud(
                                masterPassphrase: pwd,
                                secretKey: secretKey,
                                backupBytes: backupBytes,
                                existingDbToClose: existingDb,
                              );

                          ref.read(databaseProvider.notifier).state = restoredDb;
                          ref.invalidate(passwordsProvider);
                          ref.invalidate(passwordRepositoryProvider);
                          ref.invalidate(notesProvider);
                          ref.invalidate(notesRepositoryProvider);
                          ref.invalidate(cardsProvider);
                          ref.invalidate(cardsRepositoryProvider);
                          ref.invalidate(offlineFilesProvider);
                          ref.read(authStateProvider.notifier).state =
                              AuthState.authenticated;
                        } else {
                          throw StateError(
                            "Cloud secret key not found in Google Drive appDataFolder.",
                          );
                        }
                      } catch (e) {
                        if (mounted) {
                          final errorStr = e.toString().toLowerCase();
                          final isCanceled = errorStr.contains('sign_in_canceled') ||
                              errorStr.contains('12501') ||
                              errorStr.contains('canceled') ||
                              errorStr.contains('cancelled');
                          if (!isCanceled) {
                            final cleanMsg = e.toString().replaceFirst('Exception: ', '');
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: Colors.red,
                                content: Text('Cloud restore error: $cleanMsg'),
                              ),
                            );
                          }
                        }
                      } finally {
                        _restorePassphraseController.clear();
                        _restoreSecretKeyController.clear();
                        if (mounted) setState(() => _isRestoring = false);
                      }
                    },
                    child: const Text('Decrypt & Restore'),
                  ),
                ],
              );
            },
          );
        },
      );
    } catch (e) {
      if (mounted) {
        final errorStr = e.toString().toLowerCase();
        final isCanceled = errorStr.contains('sign_in_canceled') ||
            errorStr.contains('12501') ||
            errorStr.contains('canceled') ||
            errorStr.contains('cancelled') ||
            errorStr.contains('notconnectedexception');
        if (!isCanceled) {
          final cleanMsg = e.toString().replaceFirst('Exception: ', '');
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.red,
              content: Text('Google Drive error: $cleanMsg'),
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _isRestoring = false);
    }
  }

  Future<void> _confirmReset(BuildContext context) async {
    final bioService = ref.read(biometricServiceProvider);
    final canVerifyDevice = await bioService.canCheckBiometrics();
    if (canVerifyDevice) {
      final authenticated = await bioService.authenticate(
        localizedReason: 'Verify your device lock to reset vault',
      );
      if (!authenticated || !mounted) return;
    }

    if (!context.mounted) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => LockScreenResetDialog(
        onCancel: () => Navigator.pop(ctx, false),
        onConfirm: () => Navigator.pop(ctx, true),
      ),
    );

    if (confirm == true && mounted) {
      await performFullVaultWipe(ref);
      setState(() {
        _isSetup = false;
        _isBioEnabled = false;
        _passwordController.clear();
        _confirmPasswordController.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (_isRestoring) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Decrypting & restoring vault...'),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            if (_isSetup)
              Positioned(
                top: 8,
                right: 8,
                child: IconButton(
                  icon: const Icon(Icons.logout_rounded, color: Colors.grey),
                  tooltip: 'Reset Vault',
                  onPressed: () => _confirmReset(context),
                ),
              ),
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 28.0,
                  vertical: 24.0,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: _isSetup
                      ? _buildUnlockView(theme)
                      : _buildSetupView(theme),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnlockView(ThemeData theme) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.lock_person_rounded,
            size: 64,
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'Welcome Back',
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Enter your master passphrase to unlock.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 32),

        if (_remainingLockout > 0) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.red.shade400),
            ),
            child: Row(
              children: [
                const Icon(Icons.timer, color: Colors.red),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Locked out for $_remainingLockout seconds due to repeated failed attempts.',
                    style: const TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],

        TextField(
          controller: _passwordController,
          obscureText: _obscureText,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.none,
          keyboardType: TextInputType.visiblePassword,
          onSubmitted: (_) => _submitUnlock(),
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: 'Master Passphrase',
            prefixIcon: const Icon(Icons.key_rounded),
            suffixIcon: IconButton(
              icon: Icon(
                _obscureText
                    ? Icons.visibility_rounded
                    : Icons.visibility_off_rounded,
              ),
              onPressed: () => setState(() => _obscureText = !_obscureText),
            ),
            filled: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 24),

        FilledButton(
          onPressed: _remainingLockout > 0 ? null : _submitUnlock,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: const Text(
            'Unlock Vault',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),

        if (_isBioEnabled) ...[
          const SizedBox(height: 16),
          TextButton.icon(
            onPressed: _remainingLockout > 0 ? null : _triggerBiometrics,
            icon: Icon(Icons.fingerprint, color: theme.colorScheme.primary),
            label: Text(
              'Unlock with Biometrics',
              style: TextStyle(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSetupView(ThemeData theme) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.shield_rounded,
            size: 56,
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Zero-Knowledge Vault',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          'End-to-end encrypted with Argon2id & AES-256-GCM',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),

        // Tabs: Create New vs Restore
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(
              value: 0,
              label: Text('Create New'),
              icon: Icon(Icons.add_circle_outline),
            ),
            ButtonSegment(
              value: 1,
              label: Text('Restore'),
              icon: Icon(Icons.cloud_download_outlined),
            ),
          ],
          selected: {_createModeTab},
          onSelectionChanged: (set) =>
              setState(() => _createModeTab = set.first),
        ),
        const SizedBox(height: 24),

        if (_createModeTab == 0) ...[
          // Passphrase Input
          TextField(
            controller: _passwordController,
            obscureText: _obscureText,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            keyboardType: TextInputType.visiblePassword,
            decoration: InputDecoration(
              labelText: 'Master Passphrase',
              prefixIcon: const Icon(Icons.key_rounded),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureText
                      ? Icons.visibility_rounded
                      : Icons.visibility_off_rounded,
                ),
                onPressed: () => setState(() => _obscureText = !_obscureText),
              ),
              filled: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Strength Bar & Label
          if (_passwordController.text.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (_strength.score + 1) / 5.0,
                color: _strength.color,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                minHeight: 6,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _strength.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: _strength.color,
                  ),
                ),
                Text(
                  '${_passwordController.text.length} chars',
                  style: TextStyle(
                    fontSize: 11,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],

          // Diceware Button
          OutlinedButton.icon(
            onPressed: _generateDiceware,
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: const Text('Generate 6-Word Diceware Passphrase'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Confirm Passphrase
          TextField(
            controller: _confirmPasswordController,
            obscureText: _obscureText,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            keyboardType: TextInputType.visiblePassword,
            decoration: InputDecoration(
              labelText: 'Confirm Master Passphrase',
              prefixIcon: const Icon(Icons.lock_reset_rounded),
              filled: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 24),

          FilledButton(
            onPressed: _submitCreateVault,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: const Text(
              'Create Vault',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ] else ...[
          // Restore Options
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: ListTile(
              leading: const CircleAvatar(
                child: Icon(Icons.cloud_outlined),
              ),
              title: const Text('Google Drive Restore'),
              subtitle: const Text('Restore from appDataFolder backup'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: _restoreFromGoogleDrive,
            ),
          ),
          const SizedBox(height: 12),
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: ListTile(
              leading: const CircleAvatar(
                child: Icon(Icons.folder_zip_outlined),
              ),
              title: const Text('Offline .onevault File'),
              subtitle: const Text('Restore with Passphrase + Secret Key'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: _restoreFromOneVaultFile,
            ),
          ),
        ],
      ],
    );
  }
}
