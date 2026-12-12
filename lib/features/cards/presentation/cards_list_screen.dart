import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../cards_provider.dart';
import '../domain/card_model.dart';
import '../../../core/providers.dart';
import 'scanner/camera_card_scanner_sheet.dart';
import 'scanner/nfc_card_scanner_sheet.dart';

class CardsListScreen extends ConsumerStatefulWidget {
  const CardsListScreen({super.key});

  @override
  ConsumerState<CardsListScreen> createState() => _CardsListScreenState();
}

class _CardsListScreenState extends ConsumerState<CardsListScreen> {
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openCard(BuildContext context, [PaymentCardModel? card]) {
    context.push('/card-editor', extra: card);
  }

  Future<void> _scanNewCard() async {
    final scanned = await CameraCardScannerSheet.show(context);
    if (scanned != null && mounted) {
      context.push('/card-editor', extra: scanned);
    }
  }

  Future<void> _scanNewCardViaNfc() async {
    final scanned = await NfcCardScannerSheet.show(context);
    if (scanned != null && mounted) {
      context.push('/card-editor', extra: scanned);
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

  void _deleteCard(BuildContext context, PaymentCardModel card) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Card'),
        content: Text('Are you sure you want to delete "${card.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.errorContainer,
            ),
            onPressed: () {
              ref.read(cardsProvider.notifier).deleteCard(card.id);
              Navigator.pop(context);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cardsAsync = ref.watch(filteredCardsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            title: _isSearching
                ? TextField(
                    controller: _searchController,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Search cards...',
                      border: InputBorder.none,
                    ),
                    onChanged: (val) {
                      ref.read(cardsProvider.notifier).setSearchQuery(val);
                    },
                  )
                : const Text('Payment Cards'),
            floating: true,
            pinned: true,
            actions: [
              IconButton(
                icon: const Icon(Icons.nfc_rounded),
                tooltip: 'Tap Card via NFC',
                onPressed: _scanNewCardViaNfc,
              ),
              IconButton(
                icon: const Icon(Icons.document_scanner_rounded),
                tooltip: 'Scan Card with Camera',
                onPressed: _scanNewCard,
              ),
              IconButton(
                icon: Icon(_isSearching ? Icons.close : Icons.search),
                onPressed: () {
                  setState(() {
                    if (_isSearching) {
                      _isSearching = false;
                      _searchController.clear();
                      ref.read(cardsProvider.notifier).setSearchQuery('');
                    } else {
                      _isSearching = true;
                    }
                  });
                },
              ),
            ],
          ),
          cardsAsync.when(
            data: (cards) {
              if (cards.isEmpty) {
                return SliverFillRemaining(
                  child: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.credit_card_off_rounded,
                          size: 80,
                          color: theme.colorScheme.surfaceContainerHighest,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _searchController.text.isEmpty
                              ? 'No payment cards'
                              : 'No results found',
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (_searchController.text.isEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Tap + to securely store a card.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }
              return SliverPadding(
                padding: EdgeInsets.only(
                  left: 16,
                  right: 16,
                  top: 8,
                  bottom: 160 + MediaQuery.paddingOf(context).bottom,
                ),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final card = cards[index];
                    return _CardListItem(
                      card: card,
                      onTap: () => _openCard(context, card),
                      onLongPress: () => _deleteCard(context, card),
                      onCopy: _copyToClipboard,
                    );
                  }, childCount: cards.length),
                ),
              );
            },
            loading: () => const SliverFillRemaining(
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (err, st) {
              ref.read(crashReportingProvider).logError(err, st);
              return const SliverFillRemaining(
                child: Center(child: Text('Failed to load data')),
              );
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'cards_fab',
        onPressed: () => _openCard(context),
        child: const Icon(Icons.add_rounded, size: 28, weight: 700),
      ),
    );
  }
}

class _CardListItem extends StatefulWidget {
  final PaymentCardModel card;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final void Function(String, String) onCopy;

  const _CardListItem({
    required this.card,
    required this.onTap,
    required this.onLongPress,
    required this.onCopy,
  });

  @override
  State<_CardListItem> createState() => _CardListItemState();
}

class _CardListItemState extends State<_CardListItem> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _animation;
  bool _isFlipped = false;
  Timer? _autoFlipTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 400),
      vsync: this,
    );
    _animation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _autoFlipTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _toggleFlip() {
    _autoFlipTimer?.cancel();
    if (_isFlipped) {
      _controller.reverse();
      setState(() {
        _isFlipped = false;
      });
    } else {
      _controller.forward();
      setState(() {
        _isFlipped = true;
      });
      _autoFlipTimer = Timer(const Duration(seconds: 4), () {
        if (mounted && _isFlipped) {
          _controller.reverse();
          setState(() {
            _isFlipped = false;
          });
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = widget.card;
    
    final last4 = card.cardNumber.length > 4
        ? card.cardNumber.substring(card.cardNumber.length - 4)
        : card.cardNumber;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
          child: Row(
            children: [
              GestureDetector(
                onTap: _toggleFlip,
                child: AnimatedBuilder(
                  animation: _animation,
                  builder: (context, child) {
                    final angle = _animation.value * math.pi;
                    final isFrontVisible = angle <= math.pi / 2;
                    
                    return Transform(
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.001)
                        ..rotateY(angle),
                      alignment: Alignment.center,
                      child: isFrontVisible
                          ? Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHighest,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: card.getCardIconWidget(
                                defaultColor: theme.colorScheme.onSurfaceVariant,
                              ),
                            )
                          : Transform(
                              transform: Matrix4.identity()..rotateY(math.pi),
                              alignment: Alignment.center,
                              child: Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.primaryContainer,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  card.cvv.isNotEmpty ? card.cvv : '***',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: theme.colorScheme.onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      card.expiryDate.isNotEmpty
                          ? '•••• $last4  ${card.expiryDate}'
                          : '•••• $last4',
                      style: TextStyle(
                        fontSize: 14,
                        fontFamily: 'monospace',
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.copy_rounded),
                onPressed: () => widget.onCopy(
                  card.cardNumber,
                  'Card Number',
                ),
                tooltip: 'Copy Card Number',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
