import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/providers.dart';
import '../cards_provider.dart';
import '../domain/card_model.dart';
import '../domain/scanned_card_data.dart';
import 'scanner/camera_card_scanner_sheet.dart';
import 'scanner/nfc_card_scanner_sheet.dart';

class CardEditorScreen extends ConsumerStatefulWidget {
  final PaymentCardModel? card;
  final ScannedCardData? scannedData;

  const CardEditorScreen({super.key, this.card, this.scannedData});

  @override
  ConsumerState<CardEditorScreen> createState() => _CardEditorScreenState();
}

class _CardEditorScreenState extends ConsumerState<CardEditorScreen>
    with SingleTickerProviderStateMixin {
  late TextEditingController _titleController;
  late TextEditingController _cardholderController;
  late TextEditingController _cardNumberController;
  late TextEditingController _expiryController;
  late TextEditingController _cvvController;
  late TextEditingController _pinController;
  late TextEditingController _notesController;

  bool _obscureCvv = true;
  bool _obscurePin = true;

  late final VoidCallback _syncListener;

  late final AnimationController _flipController;
  late final Animation<double> _flipAnimation;
  bool _isCardFlipped = false;

  @override
  void initState() {
    super.initState();
    final defaultTitle = widget.card?.title ??
        (widget.scannedData?.cardType != null
            ? '${widget.scannedData!.cardType} Card'
            : '');
    _titleController = TextEditingController(text: defaultTitle);
    _cardholderController = TextEditingController(
      text: widget.card?.cardholderName ??
          widget.scannedData?.cardholderName ??
          '',
    );
    String initialCardNumber =
        widget.card?.cardNumber ?? widget.scannedData?.cardNumber ?? '';
    if (initialCardNumber.isNotEmpty && !initialCardNumber.contains(' ')) {
      final buffer = StringBuffer();
      for (int i = 0; i < initialCardNumber.length; i++) {
        if (i > 0 && i % 4 == 0) buffer.write(' ');
        buffer.write(initialCardNumber[i]);
      }
      initialCardNumber = buffer.toString();
    }
    _cardNumberController = TextEditingController(text: initialCardNumber);
    _expiryController = TextEditingController(
      text: widget.card?.expiryDate ?? widget.scannedData?.expiryDate ?? '',
    );
    _cvvController = TextEditingController(text: widget.card?.cvv ?? '');
    _pinController = TextEditingController(text: widget.card?.pin ?? '');
    _notesController = TextEditingController(text: widget.card?.notes ?? '');

    _syncListener = () {
      if (mounted) setState(() {});
    };
    _cardNumberController.addListener(_syncListener);
    _cardholderController.addListener(_syncListener);
    _expiryController.addListener(_syncListener);
    _cvvController.addListener(_syncListener);
    _titleController.addListener(_syncListener);
    _pinController.addListener(_syncListener);

    _flipController = AnimationController(
      duration: const Duration(milliseconds: 400),
      vsync: this,
    );
    _flipAnimation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _flipController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _cardNumberController.removeListener(_syncListener);
    _cardholderController.removeListener(_syncListener);
    _expiryController.removeListener(_syncListener);
    _cvvController.removeListener(_syncListener);
    _titleController.removeListener(_syncListener);
    _pinController.removeListener(_syncListener);

    _flipController.dispose();
    _titleController.dispose();
    _cardholderController.dispose();
    _cardNumberController.dispose();
    _expiryController.dispose();
    _cvvController.dispose();
    _pinController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _toggleCardFlip() {
    if (_isCardFlipped) {
      _flipController.reverse();
    } else {
      _flipController.forward();
    }
    setState(() {
      _isCardFlipped = !_isCardFlipped;
    });
  }

  Future<void> _save() async {
    final trimmedTitle = _titleController.text.trim();
    final cleanCardNumber = _cardNumberController.text.replaceAll(' ', '').trim();
    if (trimmedTitle.isEmpty || cleanCardNumber.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Text('Title and Card Number are required'),
        ),
      );
      return;
    }

    final model = PaymentCardModel(
      id: widget.card?.id ?? '',
      title: trimmedTitle,
      cardholderName: _cardholderController.text.trim(),
      cardNumber: cleanCardNumber,
      expiryDate: _expiryController.text.trim(),
      cvv: _cvvController.text.trim(),
      pin: _pinController.text.trim().isEmpty ? null : _pinController.text.trim(),
      notes: _notesController.text.trim().isEmpty ? null : _notesController.text,
      createdAt: widget.card?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );

    try {
      await ref.read(cardsProvider.notifier).saveCard(model);
      if (mounted) {
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red,
            content: Text('Failed to save card: $e'),
          ),
        );
      }
    }
  }

  Future<void> _delete() async {
    if (widget.card == null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Card'),
        content: Text(
          'Are you sure you want to delete "${widget.card!.title}"? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      try {
        await ref.read(cardsProvider.notifier).deleteCard(widget.card!.id);
        if (mounted) {
          context.pop();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.red,
              content: Text('Failed to delete card: $e'),
            ),
          );
        }
      }
    }
  }

  Future<void> _scanCard() async {
    final scanned = await CameraCardScannerSheet.show(context);
    if (scanned != null && mounted) {
      setState(() {
        if (scanned.cardNumber != null && scanned.cardNumber!.isNotEmpty) {
          _cardNumberController.text = scanned.cardNumber!;
        }
        if (scanned.expiryDate != null && scanned.expiryDate!.isNotEmpty) {
          _expiryController.text = scanned.expiryDate!;
        }
        if (scanned.cardholderName != null &&
            scanned.cardholderName!.isNotEmpty) {
          _cardholderController.text = scanned.cardholderName!;
        }
        if (_titleController.text.trim().isEmpty && scanned.cardType != null) {
          _titleController.text = '${scanned.cardType} Card';
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Text('Card details scanned successfully'),
        ),
      );
    }
  }

  Future<void> _scanCardNfc() async {
    final scanned = await NfcCardScannerSheet.show(context);
    if (scanned != null && mounted) {
      setState(() {
        if (scanned.cardNumber != null && scanned.cardNumber!.isNotEmpty) {
          _cardNumberController.text = scanned.cardNumber!;
        }
        if (scanned.expiryDate != null && scanned.expiryDate!.isNotEmpty) {
          _expiryController.text = scanned.expiryDate!;
        }
        if (scanned.cardholderName != null &&
            scanned.cardholderName!.isNotEmpty) {
          _cardholderController.text = scanned.cardholderName!;
        }
        if (_titleController.text.trim().isEmpty && scanned.cardType != null) {
          _titleController.text = '${scanned.cardType} Card';
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 2),
          content: Text('Card details read via NFC successfully'),
        ),
      );
    }
  }

  void _copyToClipboard(String text, String fieldName) {
    if (text.isNotEmpty) {
      ref.read(clipboardSecurityServiceProvider).copySensitiveSecret(text);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$fieldName copied (auto-clears in 45s)'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.card != null;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(isEditing ? 'Edit Card' : 'New Card'),
        actions: [
          IconButton(
            icon: const Icon(Icons.nfc_rounded),
            tooltip: 'Tap Card via NFC',
            onPressed: _scanCardNfc,
          ),
          IconButton(
            icon: const Icon(Icons.document_scanner_rounded),
            tooltip: 'Scan Card with Camera',
            onPressed: _scanCard,
          ),
          if (isEditing)
            IconButton(
              icon: Icon(
                Icons.delete_outline_rounded,
                color: theme.colorScheme.error,
              ),
              tooltip: 'Delete',
              onPressed: _delete,
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Modern 3D Flip Virtual Card Preview
              _buildVirtualCard(theme),
              const SizedBox(height: 14),

              // Card Information Section
              Card(
                elevation: 0,
                margin: EdgeInsets.zero,
                color: theme.colorScheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12.0,
                    vertical: 14.0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 10),
                        child: Row(
                          children: [
                            Icon(
                              Icons.credit_card_rounded,
                              size: 16,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Card Information',
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _buildTextField(
                        controller: _titleController,
                        label: 'Nickname (e.g. My Visa)',
                        icon: Icons.label_outline_rounded,
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 10),
                      _buildTextField(
                        controller: _cardholderController,
                        label: 'Cardholder Name',
                        icon: Icons.person_outline_rounded,
                        textInputAction: TextInputAction.next,
                        suffixIcon: ExcludeFocus(
                          child: IconButton(
                            icon: const Icon(Icons.copy_rounded, size: 18),
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _copyToClipboard(
                              _cardholderController.text,
                              'Cardholder Name',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Card Number with maximum visibility on mobile screens
                      _buildTextField(
                        controller: _cardNumberController,
                        label: 'Card Number',
                        prefixWidget: Padding(
                          padding: const EdgeInsets.only(left: 8, right: 6),
                          child: PaymentCardModel(
                            id: '',
                            title: '',
                            cardholderName: '',
                            cardNumber: _cardNumberController.text,
                            expiryDate: '',
                            cvv: '',
                            createdAt: DateTime.now(),
                            updatedAt: DateTime.now(),
                          ).getCardIconWidget(
                            size: 22,
                            defaultColor: theme.colorScheme.primary,
                          ),
                        ),
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.next,
                        inputFormatters: [_CardNumberFormatter()],
                        textStyle: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.0,
                        ),
                        suffixIcon: ExcludeFocus(
                          child: IconButton(
                            icon: const Icon(Icons.copy_rounded, size: 18),
                            tooltip: 'Copy Number',
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _copyToClipboard(
                              _cardNumberController.text,
                              'Card Number',
                            ),
                          ),
                        ),
                      ),
                      Builder(
                        builder: (context) {
                          final clean = _cardNumberController.text.replaceAll(
                            RegExp(r'[^0-9]'),
                            '',
                          );
                          if (clean.length < 13) return const SizedBox.shrink();
                          final valid = isValidLuhn(clean);
                          return Padding(
                            padding: const EdgeInsets.only(top: 4, left: 6, bottom: 2),
                            child: Row(
                              children: [
                                Icon(
                                  valid
                                      ? Icons.check_circle_outline_rounded
                                      : Icons.warning_amber_rounded,
                                  size: 13,
                                  color: valid ? Colors.green : Colors.orange,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    valid
                                        ? 'Valid card checksum (Luhn)'
                                        : 'Invalid card number checksum',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: valid ? Colors.green : Colors.orange,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 10),

                      // Side-by-side Expiry and CVV to maximize vertical space
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _buildTextField(
                              controller: _expiryController,
                              label: 'Expiry (MM/YY)',
                              hintText: 'MM/YY',
                              icon: Icons.calendar_month_rounded,
                              keyboardType: TextInputType.datetime,
                              textInputAction: TextInputAction.next,
                              inputFormatters: [_ExpiryDateFormatter()],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _buildTextField(
                              controller: _cvvController,
                              label: 'CVV',
                              hintText: '123',
                              icon: Icons.security_rounded,
                              keyboardType: TextInputType.number,
                              obscureText: _obscureCvv,
                              textInputAction: TextInputAction.next,
                              suffixIcon: ExcludeFocus(
                                child: IconButton(
                                  icon: Icon(
                                    _obscureCvv
                                        ? Icons.visibility_rounded
                                        : Icons.visibility_off_rounded,
                                    size: 18,
                                  ),
                                  constraints: const BoxConstraints(
                                    minWidth: 32,
                                    minHeight: 32,
                                  ),
                                  padding: EdgeInsets.zero,
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () {
                                    setState(() {
                                      _obscureCvv = !_obscureCvv;
                                    });
                                  },
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Security & Notes Section
              Card(
                elevation: 0,
                margin: EdgeInsets.zero,
                color: theme.colorScheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12.0,
                    vertical: 14.0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 10),
                        child: Row(
                          children: [
                            Icon(
                              Icons.lock_outline_rounded,
                              size: 16,
                              color: theme.colorScheme.secondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Security & Notes',
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _buildTextField(
                        controller: _pinController,
                        label: 'PIN (Optional)',
                        icon: Icons.pin_rounded,
                        keyboardType: TextInputType.number,
                        obscureText: _obscurePin,
                        textInputAction: TextInputAction.next,
                        suffixIcon: ExcludeFocus(
                          child: IconButton(
                            icon: Icon(
                              _obscurePin
                                  ? Icons.visibility_rounded
                                  : Icons.visibility_off_rounded,
                              size: 18,
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              setState(() {
                                _obscurePin = !_obscurePin;
                              });
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _buildTextField(
                        controller: _notesController,
                        label: 'Notes',
                        icon: Icons.notes_rounded,
                        maxLines: 2,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Save Button
              FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.check_rounded, size: 20),
                label: Text(
                  isEditing ? 'Update Card' : 'Save Card',
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVirtualCard(ThemeData theme) {
    final cleanNumber =
        _cardNumberController.text.replaceAll(RegExp(r'[^0-9]'), '');
    final last4 =
        cleanNumber.length > 4 ? cleanNumber.substring(cleanNumber.length - 4) : cleanNumber;

    final cardModel = PaymentCardModel(
      id: '',
      title: _titleController.text,
      cardholderName: _cardholderController.text,
      cardNumber: _cardNumberController.text,
      expiryDate: _expiryController.text,
      cvv: _cvvController.text,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    return GestureDetector(
      onTap: _toggleCardFlip,
      child: AnimatedBuilder(
        animation: _flipAnimation,
        builder: (context, child) {
          final angle = _flipAnimation.value * math.pi;
          final isFrontVisible = angle <= math.pi / 2;

          return Transform(
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0015)
              ..rotateY(angle),
            alignment: Alignment.center,
            child: isFrontVisible
                ? _buildCardFront(theme, cardModel, cleanNumber, last4)
                : Transform(
                    transform: Matrix4.identity()..rotateY(math.pi),
                    alignment: Alignment.center,
                    child: _buildCardBack(theme),
                  ),
          );
        },
      ),
    );
  }

  Widget _buildCardFront(
    ThemeData theme,
    PaymentCardModel cardModel,
    String cleanNumber,
    String last4,
  ) {
    final holderName = _cardholderController.text.trim();
    final expiry = _expiryController.text.trim();

    return AspectRatio(
      aspectRatio: 1.68,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF1E2640),
              Color(0xFF141829),
              Color(0xFF0C0E17),
            ],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.15),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Top row: Chip + Contactless + Flip hint + Brand Logo
            Row(
              children: [
                // Metallic EMV Chip
                Container(
                  width: 32,
                  height: 24,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFFFFE082),
                        Color(0xFFFFB300),
                        Color(0xFFFFA000),
                      ],
                    ),
                    border: Border.all(color: const Color(0xFFD48800), width: 0.7),
                  ),
                  child: CustomPaint(painter: _ChipLinesPainter()),
                ),
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _scanCardNfc,
                  child: const Tooltip(
                    message: 'Tap Card via NFC',
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Icon(
                        Icons.contactless_rounded,
                        color: Colors.white70,
                        size: 20,
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                const Icon(
                  Icons.flip_camera_android_rounded,
                  color: Colors.white38,
                  size: 14,
                ),
                const SizedBox(width: 8),
                cardModel.getCardIconWidget(size: 26, defaultColor: Colors.white),
              ],
            ),

            // Middle row: Card Number Preview (masked luxury format)
            Center(
              child: Text(
                cleanNumber.isEmpty
                    ? '••••  ••••  ••••  ••••'
                    : (cleanNumber.length <= 4
                        ? '••••  ••••  ••••  $cleanNumber'
                        : '••••  ••••  ••••  $last4'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 2.0,
                  fontFamily: 'monospace',
                ),
              ),
            ),

            // Bottom row: Cardholder Name + Expiry Date
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'CARDHOLDER',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: 8.5,
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        holderName.isEmpty
                            ? 'YOUR NAME'
                            : holderName.toUpperCase().split('').join(' '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'EXPIRES',
                      style: TextStyle(
                        color: Colors.white54,
                        fontSize: 8.5,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'VALID THRU ${expiry.isEmpty ? 'MM/YY' : expiry}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCardBack(ThemeData theme) {
    return AspectRatio(
      aspectRatio: 1.68,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF1E2640),
              Color(0xFF141829),
              Color(0xFF0C0E17),
            ],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.15),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Top black magnetic stripe
            Container(
              margin: const EdgeInsets.only(top: 14),
              height: 32,
              color: Colors.black.withValues(alpha: 0.9),
            ),

            // Signature strip with CVV
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Container(
                      height: 28,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'SECURITY SIGNATURE',
                        style: TextStyle(
                          fontSize: 7.5,
                          letterSpacing: 1.5,
                          fontStyle: FontStyle.italic,
                          color: Colors.grey.shade700,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: Colors.black38,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: Colors.white24, width: 0.8),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _cvvController.text.trim().isEmpty
                          ? 'CVV'
                          : (_obscureCvv ? '•••' : _cvvController.text.trim()),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Bottom row: PIN info & Flip hint
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _pinController.text.trim().isEmpty
                        ? 'SECURE ENCRYPTED CARD'
                        : 'PIN: ${_obscurePin ? '••••' : _pinController.text.trim()}',
                    style: const TextStyle(
                      fontSize: 9,
                      letterSpacing: 1.1,
                      color: Colors.white54,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const Icon(
                    Icons.flip_camera_android_rounded,
                    color: Colors.white38,
                    size: 14,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    IconData? icon,
    Widget? prefixWidget,
    String? hintText,
    bool obscureText = false,
    Widget? suffixIcon,
    int maxLines = 1,
    TextInputType? keyboardType,
    TextInputAction? textInputAction,
    List<TextInputFormatter>? inputFormatters,
    TextStyle? textStyle,
  }) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, child) {
        final bool shouldObscure = obscureText && value.text.isNotEmpty;

        return TextField(
          controller: controller,
          obscureText: shouldObscure,
          maxLines: obscureText ? 1 : maxLines,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          inputFormatters: inputFormatters,
          style: textStyle ?? const TextStyle(fontSize: 15),
          onEditingComplete: textInputAction == TextInputAction.newline
              ? null
              : () {
                  if (textInputAction == TextInputAction.next) {
                    FocusScope.of(context).nextFocus();
                  } else {
                    FocusScope.of(context).unfocus();
                  }
                },
          decoration: InputDecoration(
            labelText: label,
            hintText: hintText ?? label,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 12,
            ),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 38,
              minHeight: 38,
            ),
            prefixIcon:
                prefixWidget ?? (icon != null ? Icon(icon, size: 20) : null),
            suffixIcon: suffixIcon,
            filled: true,
            fillColor: Theme.of(context).colorScheme.surface,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: Theme.of(
                  context,
                ).colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: Theme.of(
                  context,
                ).colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: Theme.of(context).colorScheme.primary,
                width: 1.8,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ChipLinesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFC78400)
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;

    canvas.drawLine(
      Offset(0, size.height * 0.5),
      Offset(size.width, size.height * 0.5),
      paint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(size.width * 0.5, size.height * 0.5),
          width: size.width * 0.45,
          height: size.height * 0.55,
        ),
        const Radius.circular(2),
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CardNumberFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digitsOnly = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.length > 19) {
      digitsOnly = digitsOnly.substring(0, 19);
    }

    final buffer = StringBuffer();
    for (int i = 0; i < digitsOnly.length; i++) {
      if (i > 0 && i % 4 == 0) {
        buffer.write(' ');
      }
      buffer.write(digitsOnly[i]);
    }

    final formatted = buffer.toString();
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

bool isValidLuhn(String cardNumber) {
  final clean = cardNumber.replaceAll(RegExp(r'[^0-9]'), '');
  if (clean.length < 13 || clean.length > 19) return false;

  int sum = 0;
  bool alternate = false;
  for (int i = clean.length - 1; i >= 0; i--) {
    int digit = int.parse(clean[i]);
    if (alternate) {
      digit *= 2;
      if (digit > 9) {
        digit -= 9;
      }
    }
    sum += digit;
    alternate = !alternate;
  }
  return sum % 10 == 0;
}

class _ExpiryDateFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var newText = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (newText.length > 4) {
      newText = newText.substring(0, 4);
    }

    var buffer = StringBuffer();
    for (int i = 0; i < newText.length; i++) {
      buffer.write(newText[i]);
      if (i == 1 && newText.length > 2) {
        buffer.write('/');
      }
    }

    var finalString = buffer.toString();

    // Auto add slash if user just typed the second digit
    if (newText.length == 2 && oldValue.text.length < newValue.text.length) {
      finalString += '/';
    }

    return TextEditingValue(
      text: finalString,
      selection: TextSelection.collapsed(offset: finalString.length),
    );
  }
}
