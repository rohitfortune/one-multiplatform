import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import '../io_compat.dart' as io;

/// Metadata for a consumable Tip Jar tier.
class TipTier {
  final String productId;
  final String title;
  final String subtitle;
  final String fallbackPrice;
  final ProductDetails? productDetails;

  const TipTier({
    required this.productId,
    required this.title,
    required this.subtitle,
    required this.fallbackPrice,
    this.productDetails,
  });

  String get displayPrice => productDetails?.price ?? fallbackPrice;

  TipTier withProductDetails(ProductDetails? details) {
    return TipTier(
      productId: productId,
      title: title,
      subtitle: subtitle,
      fallbackPrice: fallbackPrice,
      productDetails: details,
    );
  }
}

/// Result of querying available Tip Jar products from the platform store.
class TipJarLoadResult {
  final bool storeAvailable;
  final List<TipTier> tiers;
  final String? errorMessage;

  const TipJarLoadResult({
    required this.storeAvailable,
    required this.tiers,
    this.errorMessage,
  });
}

enum TipPurchaseState { pending, purchased, canceled, error }

class TipPurchaseEvent {
  final TipPurchaseState state;
  final String? message;

  const TipPurchaseEvent(this.state, {this.message});
}

/// Handles voluntary consumable In-App Purchases for the Tip Jar.
class TipJarService {
  static const List<TipTier> defaultTiers = [
    TipTier(
      productId: 'tip_1',
      title: 'Small Tip',
      subtitle: 'A kind gesture',
      fallbackPrice: r'$1',
    ),
    TipTier(
      productId: 'tip_3',
      title: 'Coffee Tip',
      subtitle: 'Fuel a coding session',
      fallbackPrice: r'$3',
    ),
    TipTier(
      productId: 'tip_5',
      title: 'Lunch Tip',
      subtitle: 'Keep Bindery One thriving',
      fallbackPrice: r'$5',
    ),
    TipTier(
      productId: 'tip_10',
      title: 'Generous Tip',
      subtitle: 'Supercharge development',
      fallbackPrice: r'$10',
    ),
  ];

  final _eventsController = StreamController<TipPurchaseEvent>.broadcast();
  StreamSubscription<List<PurchaseDetails>>? _purchaseSubscription;

  Stream<TipPurchaseEvent> get purchaseEvents => _eventsController.stream;

  bool get isSupportedPlatform {
    if (kIsWeb) return false;
    return io.Platform.isIOS || io.Platform.isAndroid || io.Platform.isMacOS;
  }

  void _ensurePurchaseListener() {
    if (_purchaseSubscription != null || !isSupportedPlatform) return;
    _purchaseSubscription = InAppPurchase.instance.purchaseStream.listen(
      _onPurchaseUpdated,
      onError: (Object error) {
        _eventsController.add(
          TipPurchaseEvent(
            TipPurchaseState.error,
            message: 'Purchase stream error: $error',
          ),
        );
      },
    );
  }

  Future<TipJarLoadResult> loadProducts() async {
    if (!isSupportedPlatform) {
      return const TipJarLoadResult(
        storeAvailable: false,
        tiers: defaultTiers,
        errorMessage: 'In-app tips are only available on App Store and Google Play builds.',
      );
    }

    _ensurePurchaseListener();

    try {
      final available = await InAppPurchase.instance.isAvailable();
      if (!available) {
        return const TipJarLoadResult(
          storeAvailable: false,
          tiers: defaultTiers,
          errorMessage: 'Store billing is currently unavailable on this device.',
        );
      }

      final ids = defaultTiers.map((t) => t.productId).toSet();
      final response = await InAppPurchase.instance.queryProductDetails(ids);

      final byId = {
        for (final product in response.productDetails) product.id: product,
      };

      final resolvedTiers = defaultTiers
          .map((tier) => tier.withProductDetails(byId[tier.productId]))
          .toList();

      return TipJarLoadResult(
        storeAvailable: true,
        tiers: resolvedTiers,
        errorMessage: response.error?.message,
      );
    } catch (e) {
      return TipJarLoadResult(
        storeAvailable: false,
        tiers: defaultTiers,
        errorMessage: 'Failed to load Tip Jar options: $e',
      );
    }
  }

  Future<void> buyTip(TipTier tier) async {
    final details = tier.productDetails;
    if (details == null) {
      _eventsController.add(
        const TipPurchaseEvent(
          TipPurchaseState.error,
          message: 'This tip tier is not configured in the store yet.',
        ),
      );
      return;
    }

    _ensurePurchaseListener();
    final param = PurchaseParam(productDetails: details);
    await InAppPurchase.instance.buyConsumable(
      purchaseParam: param,
      autoConsume: true,
    );
  }

  Future<void> _onPurchaseUpdated(List<PurchaseDetails> purchases) async {
    for (final purchase in purchases) {
      switch (purchase.status) {
        case PurchaseStatus.pending:
          _eventsController.add(const TipPurchaseEvent(TipPurchaseState.pending));
          break;
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          if (purchase.pendingCompletePurchase) {
            await InAppPurchase.instance.completePurchase(purchase);
          }
          _eventsController.add(
            const TipPurchaseEvent(
              TipPurchaseState.purchased,
              message: 'Thank you for supporting Bindery One!',
            ),
          );
          break;
        case PurchaseStatus.canceled:
          _eventsController.add(const TipPurchaseEvent(TipPurchaseState.canceled));
          break;
        case PurchaseStatus.error:
          _eventsController.add(
            TipPurchaseEvent(
              TipPurchaseState.error,
              message: purchase.error?.message ?? 'Purchase failed.',
            ),
          );
          break;
      }
    }
  }

  void dispose() {
    _purchaseSubscription?.cancel();
    _eventsController.close();
  }
}
