import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../domain/file_item.dart';
import '../file_manager_provider.dart';
import '../services/tls_certificate_helper.dart';
import '../services/wifi_transfer_service.dart';

class WifiTransferScreen extends ConsumerStatefulWidget {
  const WifiTransferScreen({super.key});

  @override
  ConsumerState<WifiTransferScreen> createState() => _WifiTransferScreenState();
}

enum _WifiScreenState {
  loading,
  unsupportedPlatform,
  permissionRequired,
  running,
  error,
}

class _WifiTransferScreenState extends ConsumerState<WifiTransferScreen> {
  static const String androidSharedRoot = '/storage/emulated/0/OneShared';

  late final WifiTransferService _wifiService;
  List<String> _ipAddresses = [];
  int _port = 8443;
  String _sharedPath = '';
  String _certFingerprint = '';
  _WifiScreenState _screenState = _WifiScreenState.loading;

  bool get _isMobilePlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void initState() {
    super.initState();
    _wifiService = ref.read(wifiTransferServiceProvider);
    _startTransferServer();
  }

  Future<void> _startTransferServer() async {
    if (!_isMobilePlatform) {
      if (mounted) {
        setState(() => _screenState = _WifiScreenState.unsupportedPlatform);
      }
      return;
    }

    if (mounted) {
      setState(() => _screenState = _WifiScreenState.loading);
    }

    if (Platform.isAndroid) {
      final hasPermission =
          await ref.read(localStorageServiceProvider).requestPermissions();
      if (!hasPermission) {
        if (mounted) {
          setState(() => _screenState = _WifiScreenState.permissionRequired);
        }
        return;
      }
      // Best-effort notification permission for Android 13+ foreground service banner.
      await Permission.notification.request();
    }

    final wifiService = ref.read(wifiTransferServiceProvider);
    final ips = await wifiService.getLocalIpAddresses();
    if (ips.isEmpty) {
      if (mounted) {
        setState(() => _screenState = _WifiScreenState.error);
      }
      return;
    }

    final String rootPath;
    if (Platform.isAndroid) {
      rootPath = androidSharedRoot;
    } else {
      final appDir = await getApplicationDocumentsDirectory();
      rootPath = p.join(appDir.path, 'OneShared');
    }

    final sharedDir = Directory(rootPath);
    if (!await sharedDir.exists()) {
      await sharedDir.create(recursive: true);
    }

    if (wifiService.isRunning) {
      _certFingerprint = wifiService.certFingerprint;
      if (mounted) {
        setState(() {
          _ipAddresses = ips;
          _port = wifiService.serverPort;
          _sharedPath = wifiService.rootPath.isNotEmpty
              ? wifiService.rootPath
              : rootPath;
          _screenState = _WifiScreenState.running;
        });
      }
      return;
    }

    final tlsBundle = await TlsCertificateHelper.createSelfSignedContext(
      ipAddresses: ips,
    );
    _certFingerprint = tlsBundle.sha256Fingerprint;
    await wifiService.startServer(
      rootPath,
      securityContext: tlsBundle.securityContext,
      certFingerprint: tlsBundle.sha256Fingerprint,
      displayHost: ips.first,
    );

    if (mounted) {
      setState(() {
        _ipAddresses = ips;
        _port = wifiService.serverPort;
        _sharedPath = rootPath;
        _screenState = _WifiScreenState.running;
      });
    }
  }

  Future<void> _stopTransferServer() async {
    await _wifiService.stopServer();
    if (mounted) {
      context.pop();
    }
  }

  Future<void> _openSharedFolderInApp() async {
    if (_sharedPath.isEmpty) return;
    final notifier = ref.read(fileManagerProvider.notifier);
    final item = FileItem(
      id: _sharedPath,
      name: 'OneShared',
      path: _sharedPath,
      isDirectory: true,
      size: 0,
      modifiedAt: DateTime.now(),
      systemType: FileSystemType.local,
    );
    await notifier.loadDirectory(item, targetTab: FileManagerTab.local);
    if (mounted) {
      context.pop();
    }
  }

  Future<void> _scanAndApproveQr() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _QrScannerPage()),
    );
    if (scanned == null || !mounted) return;

    final wifiService = ref.read(wifiTransferServiceProvider);
    final pending = wifiService.getPendingPairing(scanned);
    if (pending == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invalid or expired pairing QR code.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Approve Browser Access'),
        content: Text(
          'Allow browser from ${pending.clientIp} to access $_sharedPath over HTTPS?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Deny'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Approve'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (approved == true) {
      final ok = wifiService.approvePairing(scanned);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Approved access for ${pending.clientIp}'
                : 'Pairing expired before approval.',
          ),
        ),
      );
    } else {
      wifiService.denyPairing(scanned);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('WiFi File Transfer'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
      ),
      body: switch (_screenState) {
        _WifiScreenState.loading =>
          const Center(child: CircularProgressIndicator()),
        _WifiScreenState.unsupportedPlatform => _buildUnsupportedState(theme),
        _WifiScreenState.permissionRequired => _buildPermissionState(theme),
        _WifiScreenState.running => _buildRunningState(theme),
        _WifiScreenState.error => _buildErrorState(theme),
      },
    );
  }

  Widget _buildUnsupportedState(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.phonelink_off, size: 72, color: Colors.grey),
            const SizedBox(height: 16),
            Text(
              'Mobile Only Feature',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(
              'Wi-Fi File Transfer is only supported on Android and iOS devices.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPermissionState(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.folder_off, size: 72, color: Colors.orange),
            const SizedBox(height: 16),
            Text(
              'Storage Permission Required',
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Please grant storage permission so transferred files can be saved to $androidSharedRoot and accessed in your phone\'s File Manager.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              icon: const Icon(Icons.security),
              label: const Text('Grant Permission'),
              onPressed: _startTransferServer,
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              icon: const Icon(Icons.settings),
              label: const Text('Open App Settings'),
              onPressed: openAppSettings,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRunningState(ThemeData theme) {
    final wifiService = ref.watch(wifiTransferServiceProvider);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.lock, size: 64, color: Colors.green),
          const SizedBox(height: 16),
          Text(
            'HTTPS Server Running',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Shared Folder: $_sharedPath',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (Platform.isIOS) ...[
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                icon: const Icon(Icons.folder_open),
                label: const Text('Open OneShared Folder'),
                onPressed: _openSharedFolderInApp,
              ),
            ),
          ],
          const SizedBox(height: 16),
          const Text(
            'Open your PC browser and go to:',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: Colors.grey),
          ),
          const SizedBox(height: 8),
          ..._ipAddresses.map((ip) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8.0),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SelectableText(
                  'https://$ip:$_port',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            );
          }),
          if (_ipAddresses.any((ip) => ip.startsWith('10.0.2.')))
            Padding(
              padding: const EdgeInsets.only(top: 4.0),
              child: SelectableText(
                'Emulator detected. Use https://localhost:$_port',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          const SizedBox(height: 12),
          Card(
            color: theme.colorScheme.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.all(12.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Self-Signed TLS Certificate',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Your browser will show a one-time security warning. Click Advanced → Proceed to continue.',
                    style: TextStyle(fontSize: 12),
                  ),
                  if (_certFingerprint.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    SelectableText(
                      'SHA-256: $_certFingerprint',
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Scan Browser QR to Approve'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            onPressed: _scanAndApproveQr,
          ),
          const SizedBox(height: 20),
          ValueListenableBuilder<int>(
            valueListenable: wifiService.sessionVersion,
            builder: (context, _, _) {
              final sessions = wifiService.activeSessions;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Active Browser Sessions (${sessions.length})',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (sessions.isEmpty)
                    const Text(
                      'No approved sessions yet. Open the URL on your PC and scan the QR code.',
                      style: TextStyle(color: Colors.grey, fontSize: 13),
                    )
                  else
                    ...sessions.map(
                      (s) => Card(
                        child: ListTile(
                          leading: const Icon(Icons.computer, color: Colors.green),
                          title: Text(s.clientIp),
                          subtitle: const Text('Authenticated via QR'),
                          trailing: TextButton(
                            onPressed: () =>
                                wifiService.revokeSession(s.sessionId),
                            child: const Text(
                              'Revoke',
                              style: TextStyle(color: Colors.red),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            icon: const Icon(Icons.stop),
            label: const Text('Stop Server'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            onPressed: _stopTransferServer,
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(ThemeData theme) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.wifi_off, size: 80, color: Colors.red),
          const SizedBox(height: 24),
          Text('Could not start server', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text(
            'Please ensure you are connected to a WiFi network.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: _startTransferServer,
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

class _QrScannerPage extends StatefulWidget {
  const _QrScannerPage();

  @override
  State<_QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<_QrScannerPage> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan Browser QR')),
      body: MobileScanner(
        onDetect: (capture) {
          if (_handled) return;
          for (final barcode in capture.barcodes) {
            final value = barcode.rawValue;
            if (value != null &&
                value.startsWith(WifiTransferService.pairingPrefix)) {
              _handled = true;
              Navigator.of(context).pop(value);
              return;
            }
          }
        },
      ),
    );
  }
}
