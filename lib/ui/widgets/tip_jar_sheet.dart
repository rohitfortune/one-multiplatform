import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers.dart';
import '../../core/services/tip_jar_service.dart';

/// Modal bottom sheet displaying voluntary Tip Jar tiers starting at $1.
class TipJarSheet extends ConsumerStatefulWidget {
  const TipJarSheet({super.key});

  @override
  ConsumerState<TipJarSheet> createState() => _TipJarSheetState();
}

class _TipJarSheetState extends ConsumerState<TipJarSheet> {
  TipJarLoadResult? _loadResult;
  bool _loading = true;
  bool _purchasing = false;
  StreamSubscription<TipPurchaseEvent>? _eventSub;

  @override
  void initState() {
    super.initState();
    final service = ref.read(tipJarServiceProvider);
    _eventSub = service.purchaseEvents.listen(_handlePurchaseEvent);
    _loadProducts();
  }

  Future<void> _loadProducts() async {
    final result = await ref.read(tipJarServiceProvider).loadProducts();
    if (!mounted) return;
    setState(() {
      _loadResult = result;
      _loading = false;
    });
  }

  void _handlePurchaseEvent(TipPurchaseEvent event) {
    if (!mounted) return;
    switch (event.state) {
      case TipPurchaseState.pending:
        setState(() => _purchasing = true);
        break;
      case TipPurchaseState.purchased:
        setState(() => _purchasing = false);
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(event.message ?? 'Thank you for supporting Bindery One!'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        break;
      case TipPurchaseState.canceled:
        setState(() => _purchasing = false);
        break;
      case TipPurchaseState.error:
        setState(() => _purchasing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(event.message ?? 'Unable to complete tip.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        break;
    }
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = _loadResult;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                Icon(Icons.volunteer_activism_rounded, color: Colors.pink.shade500),
                const SizedBox(width: 10),
                Text(
                  'Support Bindery One',
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Bindery One is free and open-source with no ads or subscriptions. All features are unlocked for everyone—tips are 100% voluntary.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.72),
              ),
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (result != null) ...[
              if (!result.storeAvailable && result.errorMessage != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      result.errorMessage!,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ),
              ...result.tiers.map((tier) {
                final canBuy = result.storeAvailable &&
                    tier.productDetails != null &&
                    !_purchasing;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    title: Text(
                      tier.title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(tier.subtitle),
                    trailing: FilledButton.tonal(
                      onPressed: canBuy
                          ? () => ref.read(tipJarServiceProvider).buyTip(tier)
                          : null,
                      child: Text(tier.displayPrice),
                    ),
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}
