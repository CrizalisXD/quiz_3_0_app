// In-App Purchase manager.
// Wraps `in_app_purchase` for consumable and non-consumable products.
//
// Product IDs follow the Game Master Document convention:
//   kumo_gems_100, kumo_gems_500, kumo_energy_refill, kumo_premium_pass, etc.
//
// Usage:
//   await IapManager.instance.init();
//   IapManager.instance.buyProduct('kumo_gems_100');
//   IapManager.instance.restorePurchases();

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

/// Callback when a purchase is successfully completed.
typedef IapPurchaseCallback = void Function(
    String productId, PurchaseDetails details);

class IapManager {
  IapManager._();
  static final IapManager instance = IapManager._();

  final InAppPurchase _iap = InAppPurchase.instance;

  StreamSubscription<List<PurchaseDetails>>? _sub;
  bool _available = false;
  List<ProductDetails> _products = [];
  final Set<String> _ownedNonConsumables = {};
  bool _loggedStorekitNoResponse = false;

  IapPurchaseCallback? onPurchaseSuccess;
  void Function(String error)? onPurchaseError;

  // Product IDs — keep in sync with App Store / Google Play console
  static const Set<String> _consumableIds = {
    'kumo_gems_100',
    'kumo_gems_500',
    'kumo_gems_1200',
    'kumo_energy_refill',
    'kumo_energy_pack_5',
  };

  static const Set<String> _nonConsumableIds = {
    'kumo_premium_pass',
    'kumo_ad_free',
  };

  Set<String> get allProductIds => {..._consumableIds, ..._nonConsumableIds};

  List<ProductDetails> get products => List.unmodifiable(_products);
  bool get isAvailable => _available;
  bool ownsPremium(String productId) =>
      _ownedNonConsumables.contains(productId);

  /// Initialise the IAP connection and load products.
  Future<void> init() async {
    _available = await _iap.isAvailable();
    if (!_available) {
      debugPrint('[IAP] Store not available');
      return;
    }

    _sub = _iap.purchaseStream.listen(
      _onPurchaseUpdate,
      onError: (e) => debugPrint('[IAP] Stream error: $e'),
    );

    final response = await _iap.queryProductDetails(allProductIds);
    if (response.error != null) {
      final errText = '${response.error}';
      final isNoResponse = errText.contains('storekit_no_response');
      if (isNoResponse) {
        if (!_loggedStorekitNoResponse) {
          _loggedStorekitNoResponse = true;
          debugPrint(
              '[IAP] StoreKit no response (debug environment). Products unavailable now.');
        }
      } else {
        debugPrint('[IAP] Product query error: ${response.error}');
      }
    }
    _products = response.productDetails;
    if (_products.isNotEmpty) {
      debugPrint('[IAP] Loaded ${_products.length} products');
    }
  }

  /// Buy a product by ID.
  void buyProduct(String productId) {
    final details = _products.firstWhere(
      (p) => p.id == productId,
      orElse: () => throw StateError('Product $productId not found'),
    );

    final purchaseParam = PurchaseParam(productDetails: details);

    if (_consumableIds.contains(productId)) {
      _iap.buyConsumable(purchaseParam: purchaseParam);
    } else {
      _iap.buyNonConsumable(purchaseParam: purchaseParam);
    }
  }

  /// Restore non-consumable purchases (required by App Store guidelines).
  Future<void> restorePurchases() async {
    await _iap.restorePurchases();
  }

  void _onPurchaseUpdate(List<PurchaseDetails> purchaseDetailsList) {
    for (final purchase in purchaseDetailsList) {
      if (purchase.status == PurchaseStatus.purchased ||
          purchase.status == PurchaseStatus.restored) {
        _handleSuccessfulPurchase(purchase);
      } else if (purchase.status == PurchaseStatus.error) {
        onPurchaseError?.call(purchase.error?.message ?? 'Unknown IAP error');
      }

      // Always complete pending purchases
      if (purchase.pendingCompletePurchase) {
        _iap.completePurchase(purchase);
      }
    }
  }

  void _handleSuccessfulPurchase(PurchaseDetails details) {
    final productId = details.productID;
    debugPrint('[IAP] Successful purchase: $productId');

    if (_nonConsumableIds.contains(productId)) {
      _ownedNonConsumables.add(productId);
    }

    onPurchaseSuccess?.call(productId, details);
  }

  /// Get a product's formatted price string.
  String? priceForProduct(String productId) {
    final match = _products.where((p) => p.id == productId);
    return match.isEmpty ? null : match.first.price;
  }

  /// Dispose the IAP subscription.
  void dispose() {
    _sub?.cancel();
    _sub = null;
  }
}
