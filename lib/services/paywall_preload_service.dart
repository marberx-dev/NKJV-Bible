import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:biblebookapp/constant/app_api_constant.dart';
import 'package:biblebookapp/view/constants/share_preferences.dart';
import 'package:biblebookapp/view/screens/dashboard/constants.dart';
import 'package:biblebookapp/core/notifiers/download.notifier.dart';
import 'package:biblebookapp/Model/product_details_model.dart' as m;
import 'package:biblebookapp/view/screens/dashboard/remove_add-screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Service to preload Paywall Screen data at app startup
class PaywallPreloadService {
  static final InAppPurchase _inAppPurchase = InAppPurchase.instance;
  static bool _isPreloading = false;
  static bool _isPreloaded = false;
  static bool? _isAvailable;
  static List<ProductDetails> _preloadedProducts = [];
  static bool _iosDelegateSet = false;
  static const String _cacheKey = 'product_details_list';

  // ---- One App Store price request per plan, per app session ----
  // Every plan id Apple has answered for since the app started. Asked again
  // only in a new session (or when the user taps "Try Again").
  static final Map<String, ProductDetails> _sessionProducts =
      <String, ProductDetails>{};
  static final Set<String> _sessionNotFound = <String>{};
  static Future<ProductDetailsResponse>? _sessionQuery;

  static void _rememberSessionAnswer(
    Iterable<ProductDetails> found,
    Iterable<String> notFound, {
    required bool trustNotFound,
  }) {
    for (final p in found) {
      _sessionProducts[p.id] = p;
      _sessionNotFound.remove(p.id);
    }
    if (!trustNotFound) return;
    for (final id in notFound) {
      if (!_sessionProducts.containsKey(id)) _sessionNotFound.add(id);
    }
  }

  /// Same result as `InAppPurchase.queryProductDetails(ids)`, but each plan id
  /// is requested from Apple only once per app session. Ids already answered
  /// come from memory. A failed request is not remembered, so it can be tried
  /// again. [force] asks again for ids Apple did not return last time.
  static Future<ProductDetailsResponse> queryProductsOncePerSession(
    Set<String> ids, {
    bool force = false,
  }) async {
    final wanted =
        ids.map((id) => id.trim()).where((id) => id.isNotEmpty).toSet();

    Set<String> missing() => wanted
        .where((id) =>
            !_sessionProducts.containsKey(id) &&
            (force || !_sessionNotFound.contains(id)))
        .toSet();

    var toAsk = missing();
    final running = _sessionQuery;
    if (toAsk.isNotEmpty && running != null) {
      // Another screen is already asking: wait for it, then see what is left.
      try {
        await running;
      } catch (_) {}
      toAsk = missing();
    }

    IAPError? error;
    if (toAsk.isNotEmpty) {
      final nothingKnown =
          !wanted.any((id) => _sessionProducts.containsKey(id));
      final request = _inAppPurchase.queryProductDetails(toAsk);
      _sessionQuery = request;
      try {
        final response = await request;
        error = response.error;
        _rememberSessionAnswer(
          response.productDetails,
          response.notFoundIDs,
          trustNotFound: response.error == null,
        );
        if (nothingKnown && toAsk.length == wanted.length) {
          // First request for these ids: hand back Apple's own answer.
          return response;
        }
      } finally {
        if (identical(_sessionQuery, request)) _sessionQuery = null;
      }
    }

    return ProductDetailsResponse(
      productDetails: <ProductDetails>[
        for (final id in wanted)
          if (_sessionProducts.containsKey(id)) _sessionProducts[id]!,
      ],
      notFoundIDs: <String>[
        for (final id in wanted)
          if (!_sessionProducts.containsKey(id)) id,
      ],
      error: error,
    );
  }

  /// Preload paywall data (call this at app startup)
  static Future<void> preloadPaywallData() async {
    if (_isPreloading || _isPreloaded) {
      return;
    }

    _isPreloading = true;
    debugPrint('PaywallPreloadService: Starting preload...');

    try {
      // Get product IDs from SharedPreferences
      final sixMonthPlan = AppApiConstant.resolveSubscriptionProductId(
        await SharPreferences.getString('sixMonthPlan'),
        BibleInfo.sixMonthPlanid,
      );
      final oneYearPlan = AppApiConstant.resolveSubscriptionProductId(
        await SharPreferences.getString('oneYearPlan'),
        BibleInfo.oneYearPlanid,
      );
      // Skip if product IDs are not available yet
      if (sixMonthPlan.isEmpty || oneYearPlan.isEmpty) {
        debugPrint('PaywallPreloadService: Product IDs not available yet, skipping preload');
        _isPreloading = false;
        return;
      }

      // Check availability of InApp Purchases
      _isAvailable = await _inAppPurchase.isAvailable();
      debugPrint('PaywallPreloadService: IAP Available: $_isAvailable');

      if (_isAvailable == true) {
        // Set iOS delegate if needed (set to null for preloading - delegate will be set in subscription screen)
        if (Platform.isIOS && !_iosDelegateSet) {
          try {
            final InAppPurchaseStoreKitPlatformAddition iosPlatformAddition =
                _inAppPurchase
                    .getPlatformAddition<InAppPurchaseStoreKitPlatformAddition>();
            // Set delegate to null for preloading - the subscription screen will set proper delegate
            await iosPlatformAddition.setDelegate(null);
            _iosDelegateSet = true;
            debugPrint('PaywallPreloadService: iOS delegate set to null for preloading');
          } catch (e) {
            debugPrint('PaywallPreloadService: Error setting iOS delegate: $e');
          }
        }

      final lifeTimePlan = AppApiConstant.resolveSubscriptionProductId(
        await SharPreferences.getString('lifeTimePlan'),
        BibleInfo.lifeTimePlanid,
      );
      final dotIndex = sixMonthPlan.lastIndexOf('.');
      final bundlePrefix = dotIndex > 0
          ? sixMonthPlan.substring(0, dotIndex)
          : BibleInfo.ios_Bundle_Id;
      final twoYearPlanId = '$bundlePrefix.twoyearadsfree';

      // Query product details (include adfree/adsfree spelling variants)
        final Set<String> ids = AppApiConstant.paywallStoreQueryIds(
          sixMonthPlan: sixMonthPlan,
          oneYearPlan: oneYearPlan,
          twoYearPlan: twoYearPlanId,
          lifeTimePlan: lifeTimePlan,
        );
        // Classic paywall 1-month SKU (always query so Paywall 1 can resolve it).
        ids.addAll(AppApiConstant.subscriptionProductIdQueryVariants(
            BibleInfo.oneMonthPlanid));
        if (BibleInfo.isAutoRenewablePaywallMode) {
          ids.addAll(AppApiConstant.subscriptionProductIdQueryVariants(
              BibleInfo.arOneMonthPlanid));
          ids.addAll(AppApiConstant.subscriptionProductIdQueryVariants(
              BibleInfo.arSixMonthPlanid));
          ids.addAll(AppApiConstant.subscriptionProductIdQueryVariants(
              BibleInfo.arOneYearPlanid));
        }
        debugPrint('PaywallPreloadService: App bundle prefix: $bundlePrefix');
        debugPrint('PaywallPreloadService: Querying product details for: $ids');

        final ProductDetailsResponse response =
            await _inAppPurchase.queryProductDetails(ids);
        
        if (response.notFoundIDs.isNotEmpty) {
          debugPrint(
              'PaywallPreloadService: Products not found in store: ${response.notFoundIDs}');
        }
        // Keep this answer for the session so paywalls do not ask again.
        _rememberSessionAnswer(
          response.productDetails
              .where((product) => product.id.startsWith('$bundlePrefix.')),
          response.notFoundIDs,
          trustNotFound: response.error == null,
        );

        if (response.productDetails.isNotEmpty) {
          _preloadedProducts = response.productDetails
              .where((product) => product.id.startsWith('$bundlePrefix.'))
              .toList();
          if (_preloadedProducts.length != response.productDetails.length) {
            final stale = response.productDetails
                .where((product) => !product.id.startsWith('$bundlePrefix.'))
                .map((product) => product.id)
                .toList();
            debugPrint(
              'PaywallPreloadService: Ignored stale products from other bundle: '
              '$stale',
            );
          }
          // Prefer Lifetime over 2-Year in preload display list when both exist.
          final hasLifetime = _preloadedProducts.any(
            (p) => p.id == lifeTimePlan || p.id.contains('lifetime'),
          );
          if (hasLifetime) {
            _preloadedProducts.removeWhere(
              (p) => p.id == twoYearPlanId || p.id.contains('twoyear'),
            );
          }
          _preloadedProducts.sort((a, b) {
            int order(String id) {
              if (id == sixMonthPlan ||
                  BibleInfo.isOneMonthProductId(id) ||
                  id.contains('sixmonth')) {
                return 0;
              }
              if (id == oneYearPlan ||
                  BibleInfo.isArOneYearProductId(id) ||
                  id.contains('oneyear')) {
                return 1;
              }
              if (id == lifeTimePlan || id.contains('lifetime')) return 2;
              if (id == twoYearPlanId || id.contains('twoyear')) return 3;
              return 4;
            }

            return order(a.id).compareTo(order(b.id));
          });
          await _cachePreloadedProducts(_preloadedProducts);
          
          // Save to DownloadProvider cache if available
          try {
            // Note: We can't access Provider here without context, so we'll save directly
            // The screen will handle saving to DownloadProvider
            debugPrint(
                'PaywallPreloadService: Preloaded ${_preloadedProducts.length} products');
            for (var i = 0; i < _preloadedProducts.length; i++) {
              final product = _preloadedProducts[i];
              final slot = BibleInfo.isOneMonthProductId(product.id)
                  ? '1M'
                  : product.id.contains('sixmonth') ||
                          BibleInfo.isArSixMonthProductId(product.id)
                      ? '6M'
                      : product.id.contains('oneyear') ||
                              BibleInfo.isArOneYearProductId(product.id)
                          ? '1Y'
                          : product.id.contains('lifetime')
                              ? 'LT'
                              : product.id.contains('twoyear')
                                  ? '2Y'
                                  : '?';
              debugPrint(
                '  preload[$i] slot=$slot | id=${product.id} | '
                'price=${product.price} | rawPrice=${product.rawPrice} | '
                'currency=${product.currencyCode}',
              );
            }
          } catch (e) {
            debugPrint('PaywallPreloadService: Error saving to cache: $e');
          }
        } else {
          debugPrint('PaywallPreloadService: No products found in response');
        }
      }

      _isPreloaded = true;
      debugPrint('PaywallPreloadService: Preload completed');
    } catch (e) {
      debugPrint('PaywallPreloadService: Error during preload: $e');
    } finally {
      _isPreloading = false;
    }
  }

  /// Cache preloaded products to shared preferences for quick retrieval
  static Future<void> _cachePreloadedProducts(
      List<ProductDetails> products) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final List<String> jsonList = products.map((iapProduct) {
        return jsonEncode(m.ProductDetails(
          id: iapProduct.id,
          title: iapProduct.title,
          description: iapProduct.description,
          price: iapProduct.price,
          rawPrice: iapProduct.rawPrice,
          currencyCode: iapProduct.currencyCode,
          currencySymbol: iapProduct.currencySymbol,
        ).toJson());
      }).toList();

      await prefs.setStringList(_cacheKey, jsonList);
      debugPrint(
          'PaywallPreloadService: Cached ${products.length} products for quick load');
    } catch (e) {
      debugPrint('PaywallPreloadService: Error caching products: $e');
    }
  }

  /// Get preloaded IAP availability status
  static bool? getPreloadedAvailability() {
    return _isAvailable;
  }

  /// Get preloaded products
  static List<ProductDetails> getPreloadedProducts() {
    return List.from(_preloadedProducts);
  }

  /// Check if data has been preloaded
  static bool isPreloaded() {
    return _isPreloaded;
  }

  /// Whether onboarding should show the IAP paywall.
  /// When dashboard IAP is enabled, show it. Do not wait on product cache.
  static Future<bool> canShowOnboardingPaywall() async {
    try {
      final iapEnabled =
          await SharPreferences.getBoolean('isSubscriptionEnabled') ?? true;
      if (!iapEnabled) {
        debugPrint(
            'PaywallPreloadService: Skip onboarding paywall — dashboard IAP disabled');
        return false;
      }
      return true;
    } catch (e) {
      debugPrint('PaywallPreloadService: canShowOnboardingPaywall error: $e');
      return false;
    }
  }

  /// Reset preload status (useful for testing or re-preloading)
  static void reset() {
    _isPreloaded = false;
    _isPreloading = false;
    _isAvailable = null;
    _preloadedProducts.clear();
    _iosDelegateSet = false;
    _sessionProducts.clear();
    _sessionNotFound.clear();
    _sessionQuery = null;
  }
}

