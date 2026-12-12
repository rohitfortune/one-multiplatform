import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/scanned_card_data.dart';
import '../../services/nfc_card_reader_service.dart';
import 'camera_card_scanner_sheet.dart';

enum _NfcStatus {
  idle,
  listening,
  reading,
  success,
  error,
  unsupported,
}

class NfcCardScannerSheet extends ConsumerStatefulWidget {
  const NfcCardScannerSheet({super.key});

  /// Helper static method to launch the NFC reader modal bottom sheet
  static Future<ScannedCardData?> show(BuildContext context) {
    return showModalBottomSheet<ScannedCardData>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const NfcCardScannerSheet(),
    );
  }

  @override
  ConsumerState<NfcCardScannerSheet> createState() =>
      _NfcCardScannerSheetState();
}

class _NfcCardScannerSheetState extends ConsumerState<NfcCardScannerSheet>
    with SingleTickerProviderStateMixin {
  _NfcStatus _status = _NfcStatus.idle;
  String? _errorMessage;
  ScannedCardData? _scannedData;
  Timer? _successTimer;

  late final NfcCardReaderService _nfcService;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _nfcService = ref.read(nfcCardReaderServiceProvider);
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    );
    _pulseAnimation = CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeInOut,
    );

    _startNfcScan();
  }

  @override
  void dispose() {
    _successTimer?.cancel();
    _pulseController.stop();
    _pulseController.dispose();
    _nfcService.stopReading();
    super.dispose();
  }

  Future<void> _startNfcScan() async {
    if (!_nfcService.isPlatformSupported) {
      if (mounted) {
        setState(() {
          _status = _NfcStatus.unsupported;
          _errorMessage =
              'NFC card tap is available on Android devices with NFC hardware enabled.';
        });
        _pulseController.stop();
      }
      return;
    }

    setState(() {
      _status = _NfcStatus.listening;
      _errorMessage = null;
    });
    if (!_pulseController.isAnimating) {
      _pulseController.repeat(reverse: true);
    }

    try {
      HapticFeedback.selectionClick();
      final data = await _nfcService.readCard();
      if (!mounted) return;

      if (data != null && data.isNotEmpty) {
        _pulseController.stop();
        HapticFeedback.heavyImpact();
        setState(() {
          _status = _NfcStatus.success;
          _scannedData = data;
        });

        _successTimer = Timer(const Duration(milliseconds: 650), () {
          if (mounted) {
            Navigator.of(context).pop(data);
          }
        });
      } else {
        _pulseController.stop();
        setState(() {
          _status = _NfcStatus.error;
          _errorMessage =
              'Card read interrupted. Hold your card steady and try again';
        });
      }
    } catch (e) {
      if (mounted) {
        _pulseController.stop();
        setState(() {
          _status = _NfcStatus.error;
          _errorMessage =
              'Card read interrupted. Hold your card steady and try again';
        });
      }
    }
  }

  void _switchToCamera() async {
    Navigator.of(context).pop();
    final data = await CameraCardScannerSheet.show(context);
    if (data != null && mounted) {
      // Return camera data
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
            // Drag handle pill
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),

            // Header Title
            Text(
              'Tap Card to Read',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _status == _NfcStatus.unsupported
                  ? 'NFC Tap not supported on this device'
                  : 'Hold your contactless credit or debit card against the back of your phone.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 28),

            // Animated Visual Contactless Graphic
            _buildAnimatedContactlessGraphic(theme),
            const SizedBox(height: 28),

            // Status Badge / Message
            _buildStatusBadge(theme),
            const SizedBox(height: 24),

            // Actions
            if (_status == _NfcStatus.error || _status == _NfcStatus.unsupported) ...[
              if (_status == _NfcStatus.error)
                FilledButton.icon(
                  onPressed: _startNfcScan,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try Again'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _switchToCamera,
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('Scan with Camera Instead'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ] else if (_status == _NfcStatus.listening || _status == _NfcStatus.reading) ...[
              OutlinedButton.icon(
                onPressed: _switchToCamera,
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('Use Camera Scanner Instead'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    ),
  );
  }

  Widget _buildAnimatedContactlessGraphic(ThemeData theme) {
    if (_status == _NfcStatus.success) {
      return Container(
        width: 120,
        height: 120,
        decoration: BoxDecoration(
          color: Colors.green.withValues(alpha: 0.15),
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.check_circle_rounded,
          size: 72,
          color: Colors.green,
        ),
      );
    }

    if (_status == _NfcStatus.error || _status == _NfcStatus.unsupported) {
      return Container(
        width: 120,
        height: 120,
        decoration: BoxDecoration(
          color: theme.colorScheme.errorContainer.withValues(alpha: 0.5),
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.credit_card_off_rounded,
          size: 64,
          color: theme.colorScheme.error,
        ),
      );
    }

    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (context, child) {
        final scale = 1.0 + (_pulseAnimation.value * 0.12);
        final opacity = 0.4 + (_pulseAnimation.value * 0.4);

        return Stack(
          alignment: Alignment.center,
          children: [
            // Outermost ripple ring
            Transform.scale(
              scale: scale * 1.25,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: theme.colorScheme.primary.withValues(alpha: (1.0 - _pulseAnimation.value) * 0.3),
                    width: 2,
                  ),
                ),
              ),
            ),
            // Middle ripple ring
            Transform.scale(
              scale: scale,
              child: Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: theme.colorScheme.primaryContainer.withValues(alpha: opacity * 0.5),
                ),
              ),
            ),
            // Inner Core
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    theme.colorScheme.primary,
                    theme.colorScheme.primary.withValues(alpha: 0.8),
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: theme.colorScheme.primary.withValues(alpha: 0.35),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Icon(
                Icons.contactless_rounded,
                size: 40,
                color: theme.colorScheme.onPrimary,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildStatusBadge(ThemeData theme) {
    if (_status == _NfcStatus.success) {
      final type = _scannedData?.cardType ?? 'Card';
      final last4 = _scannedData?.cardNumber != null && _scannedData!.cardNumber!.length > 4
          ? _scannedData!.cardNumber!.substring(_scannedData!.cardNumber!.length - 4)
          : '';

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.green.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.green.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.check_circle_rounded, color: Colors.green, size: 20),
            const SizedBox(width: 8),
            Text(
              last4.isNotEmpty
                  ? '$type (•••• $last4) detected!'
                  : '$type detected!',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.green,
                fontSize: 14,
              ),
            ),
          ],
        ),
      );
    }

    if (_status == _NfcStatus.error) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.errorContainer.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: theme.colorScheme.error.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded,
                color: theme.colorScheme.error, size: 20),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                _errorMessage ?? 'Read failed',
                style: TextStyle(
                  color: theme.colorScheme.error,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_status == _NfcStatus.unsupported) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          _errorMessage ?? 'NFC not supported',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation(theme.colorScheme.primary),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            _status == _NfcStatus.reading
                ? 'Reading card details...'
                : 'Ready to scan • Hold card to phone',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}
