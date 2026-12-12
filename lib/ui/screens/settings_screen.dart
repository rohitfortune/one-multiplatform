import 'dart:io' as io;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/providers.dart';
import '../../core/utils/passphrase_generator.dart';
import '../../features/notes/notes_provider.dart';
import '../../features/cards/cards_provider.dart';
import '../../features/file_manager/offline_files_provider.dart';
import '../widgets/google_sign_in_button.dart';
import '../widgets/tip_jar_sheet.dart';
import 'user_manual_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _appLockEnabled = false;
  String _appLockTimeout = 'immediately';
  bool _biometricsEnabled = false;
  bool _autoSyncEnabled = false;
  String _syncProvider = 'none';
  DateTime? _lastSyncTime;
  bool _telemetryEnabled = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ref.read(gDriveAuthStateProvider).valueOrNull != true) {
        ref.read(gDriveAuthStateProvider.notifier).checkStatus();
      }
      if (ref.read(oneDriveAuthStateProvider).valueOrNull != true) {
        ref.read(oneDriveAuthStateProvider.notifier).checkStatus();
      }
    });
  }

  Future<void> _loadSettings() async {
    final settings = ref.read(settingsServiceProvider);
    final appLock = await settings.isAppLockEnabled();
    final timeout = await settings.getAppLockTimeout();
    final bio = await settings.isBiometricsEnabled();
    final autoSync = await settings.isAutoSyncEnabled();
    final provider = await settings.getSyncProvider();
    final lastSync = await settings.getLastSyncTime();
    final telemetry = await settings.isTelemetryEnabled();
    setState(() {
      _appLockEnabled = appLock;
      _appLockTimeout = timeout;
      _biometricsEnabled = bio;
      _autoSyncEnabled = autoSync;
      _syncProvider = provider == 'onedrive' ? 'none' : provider;
      _lastSyncTime = lastSync;
      _telemetryEnabled = telemetry;
    });
  }

  Future<void> _toggleBiometrics(bool val) async {
    if (val) {
      final bioService = ref.read(biometricServiceProvider);
      final canCheck = await bioService.canCheckBiometrics();
      if (!canCheck) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Biometrics not available on this device.'),
          ),
        );
        return;
      }

      final authenticated = await bioService.authenticate(
        localizedReason: 'Authenticate to enable biometric unlock',
      );
      if (!authenticated || !mounted) return;

      final masterPwdService = ref.read(masterPasswordServiceProvider);
      final passphrase = masterPwdService.activePassphrase ??
          await masterPwdService.retrievePasswordForBiometrics();

      if (passphrase != null && passphrase.isNotEmpty) {
        await masterPwdService.storePasswordForBiometrics(passphrase);
        await ref.read(settingsServiceProvider).setBiometricsEnabled(true);
        if (mounted) setState(() => _biometricsEnabled = true);
      } else {
        if (!mounted) return;
        final verifiedPassphrase = await showDialog<String?>(
          context: context,
          builder: (context) => const _MasterPassphraseDialog(
            title: 'Confirm Passphrase',
            message: 'Confirm your passphrase to enable biometric unlock.',
            confirmLabel: 'Enable',
          ),
        );

        if (verifiedPassphrase != null) {
          await masterPwdService.storePasswordForBiometrics(verifiedPassphrase);
          await ref.read(settingsServiceProvider).setBiometricsEnabled(true);
          if (mounted) setState(() => _biometricsEnabled = true);
        }
      }
    } else {
      await ref
          .read(masterPasswordServiceProvider)
          .clearPasswordForBiometrics();
      await ref
          .read(settingsServiceProvider)
          .setBiometricsEnabled(false);
      if (mounted) setState(() => _biometricsEnabled = false);
    }
  }

  Future<void> _viewSecretKey() async {
    // Authenticate with biometrics or master password first
    bool authenticated = false;
    final isBio = await ref.read(settingsServiceProvider).isBiometricsEnabled();
    if (isBio) {
      authenticated = await ref.read(biometricServiceProvider).authenticate();
    }

    if (!authenticated && mounted) {
      final verifiedPassphrase = await showDialog<String?>(
        context: context,
        builder: (ctx) => const _MasterPassphraseDialog(
          title: 'Authentication Required',
          message: 'Enter your Master Passphrase to view your Secret Key.',
          confirmLabel: 'Confirm',
        ),
      );
      authenticated = verifiedPassphrase != null;
    }

    if (!authenticated || !mounted) return;

    final secretKey =
        await ref.read(secretKeyServiceProvider).getSecretKey();
    if (secretKey == null || secretKey.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No Secret Key configured.')),
        );
      }
      return;
    }

    // Allow pop transition of auth dialog to settle cleanly before presenting secret key
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: const [
            Icon(Icons.vpn_key, color: Colors.teal),
            SizedBox(width: 8),
            Expanded(child: Text('Your Secret Key')),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Only needed when restoring from an imported offline backup (.onevault). Not required when restoring from Google Drive on a new device.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SelectableText(
                  secretKey,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  ref
                      .read(clipboardSecurityServiceProvider)
                      .copySensitiveSecret(secretKey);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Secret Key copied to clipboard (clears in 45s).',
                      ),
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('Copy Secret Key'),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _changeMasterPassphrase() async {
    // Biometric Recovery Superpower: If biometric is active, authenticate directly
    bool authenticated = false;
    final isBio = await ref.read(settingsServiceProvider).isBiometricsEnabled();
    if (isBio) {
      authenticated = await ref.read(biometricServiceProvider).authenticate();
    }

    if (!mounted) return;

    final newPwd = await showDialog<String?>(
      context: context,
      builder: (ctx) => _ChangeMasterPassphraseDialog(
        isBiometricallyVerified: authenticated,
      ),
    );

    if (newPwd == null || !mounted) return;

    try {
      final secretKey = await ref
          .read(secretKeyServiceProvider)
          .getSecretKey();
      if (secretKey == null) {
        throw StateError("Secret Key missing.");
      }

      // Atomically rekey master password, SQLCipher database, and secure storage
      final db = ref.read(databaseProvider);
      await ref
          .read(masterPasswordServiceProvider)
          .rekeyMasterPassword(newPwd, db: db);

      // Update cloud secret key envelope if Google Drive is connected
      try {
        await ref
            .read(cloudSyncServiceProvider)
            .uploadSecretKeyEnvelope(newPwd);
      } catch (e) {
        debugPrint("Cloud envelope sync deferred: $e");
      }

      // Update biometric storage if enabled
      if (isBio) {
        await ref
            .read(masterPasswordServiceProvider)
            .storePasswordForBiometrics(newPwd);
      }

      bool syncFailed = false;
      Object? syncError;

      // Attempt standard sync if cloud sync is enabled
      try {
        final syncProvider =
            await ref.read(settingsServiceProvider).getSyncProvider();
        if (syncProvider != 'none' && syncProvider.isNotEmpty) {
          await ref.read(syncNotifierProvider.notifier).syncNow(interactive: false);
          final err = ref.read(syncNotifierProvider).error;
          if (err != null) {
            syncFailed = true;
            syncError = err;
          }
        }
      } catch (e) {
        syncFailed = true;
        syncError = e;
      }

      if (mounted) {
        if (syncFailed) {
          _showPostRekeySyncFailedDialog(context, syncError);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.teal,
              content: Text(
                'Master passphrase changed and vault re-keyed!',
              ),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Failed to change passphrase: $e'),
          ),
        );
      }
    }
  }

  Future<void> _showRecoverVaultDialog() async {
    showDialog(
      context: context,
      builder: (ctx) => const _RecoverVaultDialog(),
    );
  }

  Future<void> _handleSyncConflict(BuildContext context) async {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: const [
            Icon(Icons.warning_amber_rounded, color: Colors.amber),
            SizedBox(width: 8),
            Expanded(child: Text('Sync Conflict Detected')),
          ],
        ),
        content: const Text(
          'Both your local vault and Google Drive contain data. How would you like to resolve this conflict?',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await ref.read(syncNotifierProvider.notifier).forceRestore();
            },
            child: const Text('Overwrite Local'),
          ),
          OutlinedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await ref.read(syncNotifierProvider.notifier).forceBackup();
            },
            child: const Text('Overwrite Cloud'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await ref
                  .read(cloudSyncServiceProvider)
                  .mergeFromCloud('gdrive', null, true);
              await ref
                  .read(cloudSyncServiceProvider)
                  .syncToCloud(null, true);
              ref.invalidate(passwordsProvider);
              ref.invalidate(notesProvider);
              ref.invalidate(cardsProvider);
            },
            child: const Text('Merge Both (LWW)'),
          ),
        ],
      ),
    );
  }

  Future<void> _showPostRekeySyncFailedDialog(
    BuildContext context,
    Object? error,
  ) async {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: const [
            Icon(Icons.sync_problem_rounded, color: Colors.orange),
            SizedBox(width: 8),
            Expanded(child: Text('Cloud Sync Notice')),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your master passphrase was changed locally, but updating your Google Drive backup could not be completed automatically.',
                style: TextStyle(fontSize: 13),
              ),
              if (error != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    error.toString(),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              const Text(
                'What you can do next:\n'
                '• Overwrite Cloud: If you intentionally changed your passphrase on this device and want Google Drive to use it, select "Overwrite Cloud".\n\n'
                '• Keep Local: Leave the cloud backup intact (recommended if you changed passphrase on another device or made a typo). You can sync anytime from Settings.',
                style: TextStyle(fontSize: 13),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Keep Local'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await ref.read(syncNotifierProvider.notifier).forceBackup();
              if (context.mounted) {
                final err = ref.read(syncNotifierProvider).error;
                if (err == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      backgroundColor: Colors.teal,
                      content: Text(
                        'Google Drive backup updated with new master passphrase!',
                      ),
                    ),
                  );
                  final lastTime =
                      await ref.read(settingsServiceProvider).getLastSyncTime();
                  if (mounted) {
                    setState(() => _lastSyncTime = lastTime);
                  }
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: Colors.red,
                      content: Text('Failed to update cloud backup: $err'),
                    ),
                  );
                }
              }
            },
            child: const Text('Overwrite Cloud'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleMasterPasswordMismatch(BuildContext context) async {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: const [
            Icon(Icons.lock_reset_rounded, color: Colors.orange),
            SizedBox(width: 8),
            Expanded(child: Text('Passphrase Mismatch')),
          ],
        ),
        content: const Text(
          'The master passphrase of your Google Drive backup does not match this device.\n\n'
          'If you changed your master passphrase on this device, select "Overwrite Cloud" to re-encrypt and update your cloud backup with the new passphrase.\n\n'
          'If you changed your passphrase on another device, update your master passphrase on this device to match.',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await ref.read(syncNotifierProvider.notifier).forceBackup();
              if (context.mounted) {
                final err = ref.read(syncNotifierProvider).error;
                if (err == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      backgroundColor: Colors.teal,
                      content: Text('Google Drive backup updated with new master passphrase!'),
                    ),
                  );
                  final lastTime = await ref.read(settingsServiceProvider).getLastSyncTime();
                  if (mounted) {
                    setState(() => _lastSyncTime = lastTime);
                  }
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: Colors.red,
                      content: Text('Failed to update cloud backup: $err'),
                    ),
                  );
                }
              }
            },
            child: const Text('Overwrite Cloud'),
          ),
        ],
      ),
    );
  }

  Future<void> _enableAutoSyncWithVerification(BuildContext context) async {
    await ref.read(syncNotifierProvider.notifier).syncNow(interactive: true);
    if (!mounted) return;

    final err = ref.read(syncNotifierProvider).error;
    if (err != null) {
      await ref.read(settingsServiceProvider).setAutoSyncEnabled(false);
      setState(() => _autoSyncEnabled = false);

      if (context.mounted) {
        _showAutoSyncFailedDialog(context, err);
      }
    } else {
      await ref.read(settingsServiceProvider).setAutoSyncEnabled(true);
      setState(() => _autoSyncEnabled = true);
      final lastTime =
          await ref.read(settingsServiceProvider).getLastSyncTime();
      if (mounted) {
        setState(() => _lastSyncTime = lastTime);
      }

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.teal,
            content: Text('Auto Sync enabled and synced successfully!'),
          ),
        );
      }
    }
  }

  Future<void> _showAutoSyncFailedDialog(
    BuildContext context,
    Object error,
  ) async {
    final isMasterMismatch =
        error.toString().contains('Master password does not match');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              isMasterMismatch
                  ? Icons.lock_reset_rounded
                  : Icons.sync_problem_rounded,
              color: Colors.orange,
            ),
            const SizedBox(width: 8),
            const Expanded(child: Text('Auto Sync Disabled')),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isMasterMismatch
                    ? 'Auto Sync could not be enabled because your local Master Passphrase does not match the Google Drive backup.'
                    : 'Auto Sync could not be enabled because synchronization failed.',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  error.toString(),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                isMasterMismatch
                    ? 'Please check and update your Master Passphrase, or overwrite the cloud backup from Settings before enabling Auto Sync.'
                    : 'Please check your internet connection, master passphrase, and Google Drive account, then try again.',
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Dismiss'),
          ),
          if (isMasterMismatch) ...[
            OutlinedButton(
              onPressed: () {
                Navigator.pop(ctx);
                _changeMasterPassphrase();
              },
              child: const Text('Update Passphrase'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await ref.read(syncNotifierProvider.notifier).forceBackup();
                if (context.mounted) {
                  final backupErr = ref.read(syncNotifierProvider).error;
                  if (backupErr == null) {
                    await ref
                        .read(settingsServiceProvider)
                        .setAutoSyncEnabled(true);
                    setState(() => _autoSyncEnabled = true);
                    final lastTime = await ref
                        .read(settingsServiceProvider)
                        .getLastSyncTime();
                    if (mounted) {
                      setState(() => _lastSyncTime = lastTime);
                    }
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          backgroundColor: Colors.teal,
                          content: Text(
                            'Cloud backup updated and Auto Sync enabled!',
                          ),
                        ),
                      );
                    }
                  } else {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: Colors.red,
                          content:
                              Text('Failed to update cloud backup: $backupErr'),
                        ),
                      );
                    }
                  }
                }
              },
              child: const Text('Overwrite Cloud'),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _exportOneVaultBackup() async {
    final db = ref.read(databaseProvider);
    if (db == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vault is locked.')),
      );
      return;
    }

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.vpn_key_rounded, color: Colors.amber.shade700),
            const SizedBox(width: 8),
            const Expanded(child: Text('Note Your Secret Key')),
          ],
        ),
        content: const Text(
          'Your offline backup (.onevault) does not include your Secret Key.\n\n'
          'Please note down your Secret Key as well — both your Master Passphrase and Secret Key are required to restore an imported backup.',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'view_key'),
            child: const Text('View Secret Key'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'export'),
            child: const Text('Export Backup'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (action == 'view_key') {
      await _viewSecretKey();
      return;
    }
    if (action != 'export') return;

    try {
      // Clean up previous stale backup files in system temp directory
      try {
        final tempDir = io.Directory.systemTemp;
        final staleFiles = tempDir.listSync().whereType<io.File>().where((f) {
          final name = f.uri.pathSegments.isNotEmpty ? f.uri.pathSegments.last : '';
          return name.startsWith('vault_backup_') && name.endsWith('.onevault');
        });
        for (final stale in staleFiles) {
          try {
            stale.deleteSync();
          } catch (_) {}
        }
      } catch (_) {}

      final backupBytes =
          await ref.read(vaultBackupServiceProvider).exportBackupBytes(db);
      final filename =
          'vault_backup_${DateTime.now().toIso8601String().split('T')[0]}.onevault';

      final tempFile = io.File('${io.Directory.systemTemp.path}/$filename');
      await tempFile.writeAsBytes(backupBytes);

      await Share.shareXFiles(
        [XFile(tempFile.path)],
        text: 'One Multiplatform Encrypted Backup (.onevault)',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Export failed: $e'),
          ),
        );
      }
    }
  }

  Future<void> _importOneVaultBackup() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: false,
      withData: true,
    );

    if (result == null || result.files.isEmpty) return;
    Uint8List? fileBytes = result.files.single.bytes;
    if (fileBytes == null && result.files.single.path != null) {
      final file = io.File(result.files.single.path!);
      if (await file.exists()) {
        fileBytes = await file.readAsBytes();
      }
    }
    if (fileBytes == null) return;
    final Uint8List validBytes = fileBytes;

    if (!mounted) return;

    final credentials = await showDialog<({String passphrase, String secretKey})?>(
      context: context,
      builder: (ctx) => const _ImportBackupDialog(),
    );

    if (credentials == null || !mounted) return;

    try {
      final currentDb = ref.read(databaseProvider);
      final restoredDb = await ref
          .read(vaultBackupServiceProvider)
          .restoreInitialVaultFromBackup(
            backupBytes: validBytes,
            passphrase: credentials.passphrase,
            secretKey: credentials.secretKey,
            existingDbToClose: currentDb,
          );

      ref.read(databaseProvider.notifier).state = restoredDb;
      ref.invalidate(passwordsProvider);
      ref.invalidate(passwordRepositoryProvider);
      ref.invalidate(notesProvider);
      ref.invalidate(notesRepositoryProvider);
      ref.invalidate(cardsProvider);
      ref.invalidate(cardsRepositoryProvider);
      ref.invalidate(offlineFilesProvider);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.teal,
            content: Text('Backup successfully restored!'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Restore failed: $e'),
          ),
        );
      }
    }
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 20),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  Widget _buildGroupCard(List<Widget> children) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.35),
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (int i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                indent: 64,
                color: colorScheme.outlineVariant.withValues(alpha: 0.25),
              ),
            children[i],
          ],
        ],
      ),
    );
  }

  Widget _buildLeadingIcon(IconData icon, Color color) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: color, size: 20),
    );
  }

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.month}/${local.day} $hour:$minute';
  }

  Widget _buildHeroBanner() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colorScheme.primaryContainer.withValues(alpha: 0.45),
            colorScheme.surfaceContainerLow,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.2),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colorScheme.primary.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.shield_outlined, color: colorScheme.primary, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'One Vault',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Zero-Knowledge AES-256-GCM',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton.filledTonal(
            tooltip: 'User Manual',
            icon: const Icon(Icons.menu_book_rounded, size: 20),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const UserManualScreen()),
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<void>>(syncNotifierProvider, (previous, next) {
      ref.read(settingsServiceProvider).getLastSyncTime().then((lastTime) {
        if (mounted && _lastSyncTime != lastTime) {
          setState(() => _lastSyncTime = lastTime);
        }
      });
      if (next.hasError && mounted) {
        ref.read(settingsServiceProvider).isAutoSyncEnabled().then((val) {
          if (mounted && _autoSyncEnabled != val) {
            setState(() => _autoSyncEnabled = val);
          }
        });
      }
    });

    final theme = Theme.of(context);
    final gDriveAuthState = ref.watch(gDriveAuthStateProvider);
    final oneDriveAuthState = ref.watch(oneDriveAuthStateProvider);
    final themeMode = ref.watch(themeModeProvider);
    final hapticLevel = ref.watch(hapticFeedbackProvider);
    final dashboardTransparency = ref.watch(dashboardTransparencyProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings', style: TextStyle(fontWeight: FontWeight.w600)),
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 1,
        automaticallyImplyLeading: false,
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          _buildHeroBanner(),

          // Security & Keys
          _buildSectionHeader('Security & Access'),
          _buildGroupCard([
            ListTile(
              leading: _buildLeadingIcon(Icons.vpn_key_rounded, Colors.amber.shade700),
              title: const Text('Secret Key', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: _viewSecretKey,
            ),
            ListTile(
              leading: _buildLeadingIcon(Icons.password_rounded, Colors.blue.shade600),
              title: const Text('Master Passphrase', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: _changeMasterPassphrase,
            ),
            ListTile(
              leading: _buildLeadingIcon(Icons.history_rounded, Colors.orange.shade700),
              title: const Text('Recover Previous Data', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              subtitle: const Text('Restore items encrypted with an older passphrase', style: TextStyle(fontSize: 12)),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: _showRecoverVaultDialog,
            ),
            if (!kIsWeb)
              SwitchListTile.adaptive(
                secondary: _buildLeadingIcon(Icons.fingerprint_rounded, Colors.purple.shade500),
                title: const Text('Biometric Unlock', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
                value: _biometricsEnabled,
                onChanged: _toggleBiometrics,
              ),
            SwitchListTile.adaptive(
              secondary: _buildLeadingIcon(Icons.phonelink_lock_rounded, Colors.teal.shade600),
              title: const Text('App Lock', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              value: _appLockEnabled,
              onChanged: (val) async {
                await ref.read(settingsServiceProvider).setAppLockEnabled(val);
                setState(() => _appLockEnabled = val);
              },
            ),
            if (_appLockEnabled)
              ListTile(
                leading: _buildLeadingIcon(Icons.timer_outlined, Colors.indigo.shade500),
                title: const Text('Lock Timeout', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
                trailing: PopupMenuButton<String>(
                  initialValue: _appLockTimeout,
                  onSelected: (newValue) async {
                    await ref
                        .read(settingsServiceProvider)
                        .setAppLockTimeout(newValue);
                    setState(() => _appLockTimeout = newValue);
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        switch (_appLockTimeout) {
                          '30sec' => '30 seconds',
                          '1min' => '1 minute',
                          _ => 'Immediately',
                        },
                        style: TextStyle(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w500,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.unfold_more_rounded, size: 18, color: theme.colorScheme.onSurfaceVariant),
                    ],
                  ),
                  itemBuilder: (ctx) => const [
                    PopupMenuItem(value: 'immediately', child: Text('Immediately')),
                    PopupMenuItem(value: '30sec', child: Text('30 seconds')),
                    PopupMenuItem(value: '1min', child: Text('1 minute')),
                  ],
                ),
              ),
            ListTile(
              leading: _buildLeadingIcon(Icons.lock_outline_rounded, Colors.orange.shade700),
              title: const Text('Lock Vault', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: () async {
                final db = ref.read(databaseProvider);
                ref.read(databaseProvider.notifier).state = null;
                await db?.close();
                ref.read(masterPasswordServiceProvider).lock();
                ref.read(authStateProvider.notifier).state = AuthState.unauthenticated;
              },
            ),
          ]),

          // Cloud Sync
          _buildSectionHeader('Cloud Synchronization'),
          _buildGroupCard([
            ListTile(
              leading: _buildLeadingIcon(Icons.cloud_outlined, Colors.blue.shade600),
              title: const Text('Google Drive', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              subtitle: gDriveAuthState.when(
                data: (isLoggedIn) => Text(
                  isLoggedIn ? 'Connected' : 'Not connected',
                  style: TextStyle(
                    color: isLoggedIn ? Colors.teal : theme.colorScheme.onSurfaceVariant,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                loading: () => const Text('Checking...', style: TextStyle(fontSize: 12)),
                error: (_, _) => const Text('Error', style: TextStyle(fontSize: 12, color: Colors.red)),
              ),
              trailing: gDriveAuthState.maybeWhen(
                data: (isLoggedIn) {
                  if (kIsWeb && !isLoggedIn) {
                    return buildWebGoogleSignInButton(onPressed: () {});
                  }
                  if (isLoggedIn) {
                    return PopupMenuButton<String>(
                      onSelected: (action) {
                        if (action == 'switch') {
                          ref.read(gDriveAuthStateProvider.notifier).login();
                        } else if (action == 'logout') {
                          ref.read(gDriveAuthStateProvider.notifier).logout();
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Account', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                            const SizedBox(width: 4),
                            Icon(Icons.arrow_drop_down, size: 18, color: theme.colorScheme.onSurfaceVariant),
                          ],
                        ),
                      ),
                      itemBuilder: (ctx) => const [
                        PopupMenuItem(value: 'switch', child: Text('Switch Account')),
                        PopupMenuItem(value: 'logout', child: Text('Disconnect', style: TextStyle(color: Colors.red))),
                      ],
                    );
                  } else {
                    return FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      ),
                      onPressed: () => ref.read(gDriveAuthStateProvider.notifier).login(),
                      child: const Text('Connect', style: TextStyle(fontSize: 13)),
                    );
                  }
                },
                orElse: () => null,
              ),
            ),
            ListTile(
              leading: _buildLeadingIcon(Icons.cloud_queue_rounded, Colors.blue.shade800),
              title: const Text('OneDrive', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              subtitle: oneDriveAuthState.when(
                data: (isLoggedIn) => Text(
                  isLoggedIn ? 'Connected' : 'Not connected',
                  style: TextStyle(
                    color: isLoggedIn ? Colors.teal : theme.colorScheme.onSurfaceVariant,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                loading: () => const Text('Checking...', style: TextStyle(fontSize: 12)),
                error: (_, _) => const Text('Error', style: TextStyle(fontSize: 12, color: Colors.red)),
              ),
              trailing: oneDriveAuthState.maybeWhen(
                data: (isLoggedIn) {
                  if (isLoggedIn) {
                    return PopupMenuButton<String>(
                      onSelected: (action) {
                        if (action == 'switch') {
                          ref.read(oneDriveAuthStateProvider.notifier).login();
                        } else if (action == 'logout') {
                          ref.read(oneDriveAuthStateProvider.notifier).logout();
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Account', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                            const SizedBox(width: 4),
                            Icon(Icons.arrow_drop_down, size: 18, color: theme.colorScheme.onSurfaceVariant),
                          ],
                        ),
                      ),
                      itemBuilder: (ctx) => const [
                        PopupMenuItem(value: 'switch', child: Text('Switch Account')),
                        PopupMenuItem(value: 'logout', child: Text('Disconnect', style: TextStyle(color: Colors.red))),
                      ],
                    );
                  } else {
                    return FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      ),
                      onPressed: () => ref.read(oneDriveAuthStateProvider.notifier).login(),
                      child: const Text('Connect', style: TextStyle(fontSize: 13)),
                    );
                  }
                },
                orElse: () => null,
              ),
            ),
            ListTile(
              leading: _buildLeadingIcon(Icons.cloud_sync_rounded, Colors.indigo.shade600),
              title: const Text('Sync Provider', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              trailing: PopupMenuButton<String>(
                initialValue: _syncProvider,
                onSelected: (newValue) async {
                  await ref
                      .read(settingsServiceProvider)
                      .setSyncProvider(newValue);
                  setState(() => _syncProvider = newValue);
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _syncProvider == 'gdrive' ? 'Google Drive' : 'None',
                      style: TextStyle(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w500,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.unfold_more_rounded, size: 18, color: theme.colorScheme.onSurfaceVariant),
                  ],
                ),
                itemBuilder: (ctx) => const [
                  PopupMenuItem(value: 'none', child: Text('None')),
                  PopupMenuItem(value: 'gdrive', child: Text('Google Drive')),
                ],
              ),
            ),
            SwitchListTile.adaptive(
              secondary: _buildLeadingIcon(Icons.sync_rounded, Colors.cyan.shade600),
              title: const Text('Auto Sync', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              value: _autoSyncEnabled,
              onChanged: _syncProvider == 'none' || ref.watch(syncNotifierProvider).isLoading
                  ? null
                  : (val) async {
                      if (!val) {
                        await ref
                            .read(settingsServiceProvider)
                            .setAutoSyncEnabled(false);
                        setState(() => _autoSyncEnabled = false);
                        return;
                      }

                      await _enableAutoSyncWithVerification(context);
                    },
            ),
            ListTile(
              leading: _buildLeadingIcon(Icons.refresh_rounded, Colors.teal.shade600),
              title: const Text('Sync Now', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              subtitle: _lastSyncTime != null
                  ? Text('Last synced: ${_formatTime(_lastSyncTime!)}', style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant))
                  : null,
              enabled: _syncProvider != 'none' && !ref.watch(syncNotifierProvider).isLoading,
              trailing: ref.watch(syncNotifierProvider).isLoading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.chevron_right_rounded, size: 20, color: theme.colorScheme.onSurfaceVariant),
              onTap: () async {
                await ref
                    .read(syncNotifierProvider.notifier)
                    .syncNow(interactive: true);
                if (!mounted) return;

                final lastTime =
                    await ref.read(settingsServiceProvider).getLastSyncTime();
                if (mounted) {
                  setState(() => _lastSyncTime = lastTime);
                }

                final err = ref.read(syncNotifierProvider).error;
                if (err != null && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: Colors.red,
                      duration: const Duration(seconds: 4),
                      content: Text('Sync failed: $err'),
                    ),
                  );
                  if (err.toString().contains('Sync conflict')) {
                    _handleSyncConflict(context);
                  } else if (err.toString().contains('Master password does not match')) {
                    _handleMasterPasswordMismatch(context);
                  }
                } else if (err == null && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      backgroundColor: Colors.green,
                      duration: Duration(seconds: 2),
                      content: Text('Synced successfully'),
                    ),
                  );
                }
              },
            ),
          ]),

          // Backups
          _buildSectionHeader('Offline Backups'),
          _buildGroupCard([
            ListTile(
              leading: _buildLeadingIcon(Icons.file_upload_outlined, Colors.green.shade600),
              title: const Text('Export Backup', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: _exportOneVaultBackup,
            ),
            ListTile(
              leading: _buildLeadingIcon(Icons.file_download_outlined, Colors.teal.shade600),
              title: const Text('Import Backup', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: _importOneVaultBackup,
            ),
          ]),

          // Preferences
          _buildSectionHeader('Preferences'),
          _buildGroupCard([
            ListTile(
              leading: _buildLeadingIcon(Icons.palette_outlined, Colors.deepPurple.shade500),
              title: const Text('Theme', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              trailing: PopupMenuButton<ThemeMode>(
                initialValue: themeMode,
                onSelected: (mode) => ref.read(themeModeProvider.notifier).setThemeMode(mode),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      themeMode == ThemeMode.system
                          ? 'System'
                          : themeMode == ThemeMode.light
                              ? 'Light'
                              : 'Dark',
                      style: TextStyle(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w500,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.unfold_more_rounded, size: 18, color: theme.colorScheme.onSurfaceVariant),
                  ],
                ),
                itemBuilder: (ctx) => const [
                  PopupMenuItem(value: ThemeMode.system, child: Text('System')),
                  PopupMenuItem(value: ThemeMode.light, child: Text('Light')),
                  PopupMenuItem(value: ThemeMode.dark, child: Text('Dark')),
                ],
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: _buildLeadingIcon(Icons.blur_on_rounded, Colors.cyan.shade600),
                  title: const Text(
                    'Dashboard Transparency',
                    style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15),
                  ),
                  trailing: Text(
                    '${(dashboardTransparency * 100).round()}%',
                    style: TextStyle(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w500,
                      fontSize: 14,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Slider(
                    value: dashboardTransparency,
                    min: 0.0,
                    max: 1.0,
                    divisions: 20,
                    label: '${(dashboardTransparency * 100).round()}%',
                    onChanged: (value) {
                      ref
                          .read(dashboardTransparencyProvider.notifier)
                          .setTransparency(value);
                    },
                  ),
                ),
              ],
            ),
            ListTile(
              leading: _buildLeadingIcon(Icons.vibration_rounded, Colors.amber.shade800),
              title: const Text('Haptic Feedback', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              trailing: PopupMenuButton<String>(
                initialValue: hapticLevel,
                onSelected: (level) => ref.read(hapticFeedbackProvider.notifier).setLevel(level),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      hapticLevel == 'off'
                          ? 'Off'
                          : hapticLevel == 'light'
                              ? 'Light'
                              : 'Heavy',
                      style: TextStyle(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w500,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.unfold_more_rounded, size: 18, color: theme.colorScheme.onSurfaceVariant),
                  ],
                ),
                itemBuilder: (ctx) => const [
                  PopupMenuItem(value: 'off', child: Text('Off')),
                  PopupMenuItem(value: 'light', child: Text('Light')),
                  PopupMenuItem(value: 'heavy', child: Text('Heavy')),
                ],
              ),
            ),
            SwitchListTile.adaptive(
              secondary: _buildLeadingIcon(Icons.bug_report_outlined, Colors.blueGrey.shade600),
              title: const Text('Crash Diagnostics', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              value: _telemetryEnabled,
              onChanged: (val) async {
                await ref
                    .read(settingsServiceProvider)
                    .setTelemetryEnabled(val);
                setState(() => _telemetryEnabled = val);
              },
            ),
          ]),

          // About & Support
          _buildSectionHeader('About & Support'),
          _buildGroupCard([
            if (ref.read(tipJarServiceProvider).isSupportedPlatform)
              ListTile(
                leading: _buildLeadingIcon(Icons.volunteer_activism_outlined, Colors.pink.shade500),
                title: const Text('Tip Jar', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
                subtitle: Text(
                  r'Voluntary support starting at $1',
                  style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65)),
                ),
                trailing: Icon(Icons.chevron_right_rounded, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.35), size: 20),
                onTap: () {
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                    ),
                    builder: (_) => const TipJarSheet(),
                  );
                },
              ),
            ListTile(
              leading: _buildLeadingIcon(Icons.code_rounded, Colors.indigo.shade500),
              title: const Text('View Source Code on GitHub', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              subtitle: Text(
                'github.com/rohitfortune/one-multiplatform',
                style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65)),
              ),
              trailing: Icon(Icons.open_in_new_rounded, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.35), size: 18),
              onTap: () async {
                final uri = Uri.parse('https://github.com/rohitfortune/one-multiplatform');
                final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
                if (!launched && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Could not open GitHub repository.')),
                  );
                }
              },
            ),
            ListTile(
              leading: _buildLeadingIcon(Icons.description_outlined, Colors.teal.shade600),
              title: const Text('Open-Source License', style: TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
              subtitle: Text(
                'GNU GPL v3.0',
                style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65)),
              ),
              trailing: Icon(Icons.chevron_right_rounded, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.35), size: 20),
              onTap: () {
                showLicensePage(
                  context: context,
                  applicationName: 'Bindery One',
                  applicationLegalese: 'Licensed under the GNU General Public License v3.0 (GPL-3.0).',
                );
              },
            ),
          ]),

          // Danger Zone
          _buildSectionHeader('Danger Zone'),
          _buildGroupCard([
            ListTile(
              leading: _buildLeadingIcon(Icons.delete_forever_rounded, Colors.red.shade600),
              title: const Text(
                'Reset Vault',
                style: TextStyle(color: Colors.red, fontWeight: FontWeight.w600, fontSize: 15),
              ),
              trailing: const Icon(Icons.chevron_right_rounded, color: Colors.red, size: 20),
              onTap: () async {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Reset Vault?'),
                    content: const Text(
                      'This permanently wipes all passwords, notes, cards, Secret Key, and databases from this device.',
                    ),
                    actions: [
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.red.shade700,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                        ),
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Permanently Reset'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                        ),
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                );

                if (confirm == true) {
                  await performFullVaultWipe(ref);
                }
              },
            ),
          ]),
          SizedBox(height: MediaQuery.paddingOf(context).bottom + 64),
        ],
      ),
    );
  }
}

class _MasterPassphraseDialog extends ConsumerStatefulWidget {
  final String title;
  final String? message;
  final String confirmLabel;

  const _MasterPassphraseDialog({
    required this.title,
    this.message,
    this.confirmLabel = 'Confirm',
  });

  @override
  ConsumerState<_MasterPassphraseDialog> createState() =>
      _MasterPassphraseDialogState();
}

class _MasterPassphraseDialogState
    extends ConsumerState<_MasterPassphraseDialog> {
  late final TextEditingController _pwdController;
  late final FocusNode _focusNode;
  bool _obscureText = true;
  bool _isValidating = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _pwdController = TextEditingController();
    _focusNode = FocusNode();
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _pwdController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final pwd = _pwdController.text.trim();
    if (pwd.isEmpty) return;

    setState(() {
      _isValidating = true;
      _errorMessage = null;
    });

    try {
      final isValid =
          await ref.read(masterPasswordServiceProvider).unlock(pwd);

      if (!mounted) return;

      if (isValid) {
        _focusNode.unfocus();
        Navigator.of(context).pop(pwd);
      } else {
        setState(() {
          _isValidating = false;
          _errorMessage = 'Incorrect master passphrase.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isValidating = false;
        _errorMessage = 'Authentication error: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.title,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.message != null) ...[
              Text(
                widget.message!,
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 16),
            ],
            TextField(
              controller: _pwdController,
              focusNode: _focusNode,
              obscureText: _obscureText,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              keyboardType: TextInputType.visiblePassword,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Master Passphrase',
                prefixIcon: const Icon(Icons.password),
                errorText: _errorMessage,
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscureText ? Icons.visibility : Icons.visibility_off,
                  ),
                  tooltip: _obscureText ? 'Show passphrase' : 'Hide passphrase',
                  onPressed: () {
                    setState(() => _obscureText = !_obscureText);
                  },
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isValidating
              ? null
              : () {
                  _focusNode.unfocus();
                  Navigator.of(context).pop(null);
                },
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isValidating ? null : _submit,
          child: _isValidating
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _ChangeMasterPassphraseDialog extends ConsumerStatefulWidget {
  final bool isBiometricallyVerified;

  const _ChangeMasterPassphraseDialog({
    required this.isBiometricallyVerified,
  });

  @override
  ConsumerState<_ChangeMasterPassphraseDialog> createState() =>
      _ChangeMasterPassphraseDialogState();
}

class _ChangeMasterPassphraseDialogState
    extends ConsumerState<_ChangeMasterPassphraseDialog> {
  late final TextEditingController _oldPwdController;
  late final TextEditingController _newPwdController;
  late final TextEditingController _confirmPwdController;

  bool _obscureOld = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _oldPwdController = TextEditingController();
    _newPwdController = TextEditingController();
    _confirmPwdController = TextEditingController();
  }

  @override
  void dispose() {
    _oldPwdController.dispose();
    _newPwdController.dispose();
    _confirmPwdController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final oldPwd = _oldPwdController.text.trim();
    final newPwd = _newPwdController.text.trim();
    final confirm = _confirmPwdController.text.trim();

    setState(() {
      _errorMessage = null;
    });

    if (!widget.isBiometricallyVerified) {
      if (oldPwd.isEmpty) {
        setState(() => _errorMessage = 'Please enter your current passphrase.');
        return;
      }
      setState(() => _isSubmitting = true);
      final valid = await ref.read(masterPasswordServiceProvider).unlock(oldPwd);
      if (!mounted) return;
      if (!valid) {
        setState(() {
          _isSubmitting = false;
          _errorMessage = 'Current passphrase incorrect.';
        });
        return;
      }
    }

    if (newPwd.length < 12) {
      setState(() {
        _isSubmitting = false;
        _errorMessage = 'New passphrase must be at least 12 characters.';
      });
      return;
    }

    if (newPwd != confirm) {
      setState(() {
        _isSubmitting = false;
        _errorMessage = 'Passphrases do not match.';
      });
      return;
    }

    if (!mounted) return;
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop(newPwd);
  }

  @override
  Widget build(BuildContext context) {
    final strength = PassphraseGenerator.evaluateStrength(_newPwdController.text);

    return AlertDialog(
      title: const Text(
        'Change Master Passphrase',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: Colors.red, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(
                          color: Colors.red,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (widget.isBiometricallyVerified) ...[
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.teal.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: const [
                    Icon(Icons.verified_user, color: Colors.teal, size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Biometrically verified. Current passphrase not required.',
                        style: TextStyle(
                          color: Colors.teal,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ] else ...[
              TextField(
                controller: _oldPwdController,
                obscureText: _obscureOld,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.none,
                keyboardType: TextInputType.visiblePassword,
                decoration: InputDecoration(
                  labelText: 'Current Passphrase',
                  prefixIcon: const Icon(Icons.lock),
                  suffixIcon: IconButton(
                    icon: Icon(_obscureOld ? Icons.visibility : Icons.visibility_off),
                    tooltip: _obscureOld ? 'Show passphrase' : 'Hide passphrase',
                    onPressed: () => setState(() => _obscureOld = !_obscureOld),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _newPwdController,
              obscureText: _obscureNew,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              keyboardType: TextInputType.visiblePassword,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'New Passphrase',
                prefixIcon: const Icon(Icons.vpn_key),
                suffixIcon: IconButton(
                  icon: Icon(_obscureNew ? Icons.visibility : Icons.visibility_off),
                  tooltip: _obscureNew ? 'Show passphrase' : 'Hide passphrase',
                  onPressed: () => setState(() => _obscureNew = !_obscureNew),
                ),
              ),
            ),
            if (_newPwdController.text.isNotEmpty) ...[
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (strength.score + 1) / 5.0,
                  color: strength.color,
                  minHeight: 4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                strength.label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: strength.color,
                ),
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () {
                final gen = PassphraseGenerator.generatePassphrase();
                setState(() {
                  _newPwdController.text = gen;
                  _confirmPwdController.text = gen;
                  _obscureNew = false;
                  _obscureConfirm = false;
                });
                ref.read(clipboardSecurityServiceProvider).copySensitiveSecret(gen);
              },
              icon: const Icon(Icons.auto_awesome, size: 16),
              label: const Text('Generate Diceware'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _confirmPwdController,
              obscureText: _obscureConfirm,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              keyboardType: TextInputType.visiblePassword,
              decoration: InputDecoration(
                labelText: 'Confirm New Passphrase',
                prefixIcon: const Icon(Icons.check_circle_outline),
                suffixIcon: IconButton(
                  icon: Icon(_obscureConfirm ? Icons.visibility : Icons.visibility_off),
                  tooltip: _obscureConfirm ? 'Show passphrase' : 'Hide passphrase',
                  onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isSubmitting ? null : _submit,
          child: _isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Update Passphrase'),
        ),
      ],
    );
  }
}

class _ImportBackupDialog extends StatefulWidget {
  const _ImportBackupDialog();

  @override
  State<_ImportBackupDialog> createState() => _ImportBackupDialogState();
}

class _ImportBackupDialogState extends State<_ImportBackupDialog> {
  late final TextEditingController _pwdController;
  late final TextEditingController _keyController;
  bool _obscurePwd = true;

  @override
  void initState() {
    super.initState();
    _pwdController = TextEditingController();
    _keyController = TextEditingController();
  }

  @override
  void dispose() {
    _pwdController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  void _submit() {
    final pwd = _pwdController.text.trim();
    final key = _keyController.text.trim();
    if (pwd.isEmpty || key.isEmpty) return;
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop((passphrase: pwd, secretKey: key));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Import .onevault Backup'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Enter the Master Passphrase and Secret Key used when creating this backup.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _pwdController,
              obscureText: _obscurePwd,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              keyboardType: TextInputType.visiblePassword,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Master Passphrase',
                prefixIcon: const Icon(Icons.password),
                suffixIcon: IconButton(
                  icon: Icon(_obscurePwd ? Icons.visibility : Icons.visibility_off),
                  tooltip: _obscurePwd ? 'Show passphrase' : 'Hide passphrase',
                  onPressed: () => setState(() => _obscurePwd = !_obscurePwd),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _keyController,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                labelText: 'Secret Key',
                prefixIcon: Icon(Icons.vpn_key),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Restore'),
        ),
      ],
    );
  }
}

class _RecoverVaultDialog extends ConsumerStatefulWidget {
  const _RecoverVaultDialog();

  @override
  ConsumerState<_RecoverVaultDialog> createState() => _RecoverVaultDialogState();
}

class _RecoverVaultDialogState extends ConsumerState<_RecoverVaultDialog> {
  final _oldPassphraseController = TextEditingController();
  bool _obscureText = true;
  bool _isLoading = false;
  String _statusMessage = '';
  String? _errorMessage;
  Uint8List? _selectedBackupBytes;
  String? _selectedFileName;

  @override
  void dispose() {
    _oldPassphraseController.dispose();
    super.dispose();
  }

  Future<void> _pickBackupFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.any);
      if (result != null && result.files.isNotEmpty && result.files.single.path != null) {
        final path = result.files.single.path!;
        final file = io.File(path);
        final bytes = await file.readAsBytes();
        setState(() {
          _selectedBackupBytes = bytes;
          _selectedFileName = result.files.single.name;
          _errorMessage = null;
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = "Failed to load backup file: $e";
      });
    }
  }

  Future<void> _recover() async {
    final oldPassphrase = _oldPassphraseController.text.trim();
    if (oldPassphrase.isEmpty) {
      setState(() => _errorMessage = "Please enter your previous Master Passphrase.");
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _statusMessage = "Searching revisions & re-encrypting vault...";
    });

    try {
      final recoveredCount = await ref
          .read(cloudSyncServiceProvider)
          .recoverRecordsWithPreviousPassphrase(
            oldPassphrase: oldPassphrase,
            backupFileBytes: _selectedBackupBytes,
          );

      // Invalidate UI providers so all views refresh immediately
      ref.invalidate(passwordsProvider);
      ref.invalidate(notesProvider);
      ref.invalidate(cardsProvider);
      ref.invalidate(syncNotifierProvider);

      if (mounted) {
        Navigator.of(context).pop();
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            icon: const Icon(Icons.check_circle_rounded, color: Colors.green, size: 48),
            title: const Text('Vault Data Recovered'),
            content: Text(
              recoveredCount > 0
                  ? 'Successfully recovered and re-encrypted $recoveredCount vault item${recoveredCount > 1 ? 's' : ''}! All items are now synchronized and protected under your new Master Passphrase.'
                  : 'No locked records were found to recover. Your vault is up to date.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Done'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = e.toString().replaceFirst('Exception: ', '').replaceFirst('FormatException: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.history_rounded, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Recover Vault Data',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'If you changed your Master Passphrase and your vault items disappeared, enter your previous Master Passphrase. The recovery tool will search your cloud history and local vault to restore and re-encrypt your items under your new passphrase.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 16),
            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.errorContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline, size: 20, color: Theme.of(context).colorScheme.error),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _oldPassphraseController,
              obscureText: _obscureText,
              enabled: !_isLoading,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              keyboardType: TextInputType.visiblePassword,
              decoration: InputDecoration(
                labelText: 'Previous Master Passphrase',
                prefixIcon: const Icon(Icons.password),
                suffixIcon: IconButton(
                  icon: Icon(_obscureText ? Icons.visibility : Icons.visibility_off),
                  tooltip: _obscureText ? 'Show passphrase' : 'Hide passphrase',
                  onPressed: () => setState(() => _obscureText = !_obscureText),
                ),
              ),
              onSubmitted: (_) => _isLoading ? null : _recover(),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: Icon(_selectedFileName != null ? Icons.check_circle : Icons.folder_open, size: 18),
              label: Text(
                _selectedFileName != null ? 'File: $_selectedFileName' : 'Select .onevault Backup (Optional)',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
              onPressed: _isLoading ? null : _pickBackupFile,
            ),
            if (_isLoading) ...[
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      _statusMessage,
                      style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _isLoading ? null : _recover,
          child: const Text('Recover Data'),
        ),
      ],
    );
  }
}
