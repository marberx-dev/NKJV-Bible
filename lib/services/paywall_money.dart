import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';

/// [amount] written like the store's own price text of [ref] (same currency
/// symbol and decimal mark), for figures the paywall calculates from store
/// prices ("just $0.08 a day", "Save $41.89").
///
/// Returns null when the store text is not in a "symbol first" form, so the
/// caller hides the calculated figure instead of guessing a format.
/// [roundUp] is for "Less than X" lines: the result is always above [amount].
String? paywallMoneyLike(
  ProductDetails? ref,
  double amount, {
  bool roundUp = false,
}) {
  if (ref == null || amount <= 0) return null;
  final price = ref.price.trim();
  final lead = RegExp(r'^(\D+?)\s?\d').firstMatch(price);
  if (lead == null) return null;
  final symbol = lead.group(1)!.trim();
  if (symbol.isEmpty) return null;
  final minor = RegExp(r'([.,])(\d{2})$').firstMatch(price);
  if (minor == null) {
    // Currency without cents.
    final whole = roundUp ? amount.ceil() : amount.round();
    return whole > 0 ? '$symbol$whole' : null;
  }
  final cents = amount * 100;
  int c;
  if (roundUp) {
    final exact = (cents - cents.roundToDouble()).abs() < 1e-6;
    c = exact ? cents.round() + 1 : cents.ceil();
  } else {
    c = cents.round();
  }
  if (c <= 0) return null;
  final text = (c / 100).toStringAsFixed(2);
  return '$symbol${minor.group(1) == ',' ? text.replaceAll('.', ',') : text}';
}

int _periodDays(String unit, int count) {
  if (count <= 0) return 0;
  switch (unit) {
    case 'day':
      return count;
    case 'week':
      return count * 7;
    case 'month':
      return count * 30;
    case 'year':
      return count * 365;
  }
  return 0;
}

/// Length in days of the FREE TRIAL the store has set on [product]
/// (App Store Connect introductory offer, payment mode "free trial").
/// 3 days gives 3, 1 week gives 7. Null when the product has no free trial
/// or the store did not say; callers then use their fallback.
///
/// Enum values are compared by name so this needs no StoreKit 1 wrapper
/// import. Note the plugin's own StoreKit 1 spelling is "freeTrail".
int? paywallTrialDays(ProductDetails? product) {
  try {
    if (product is AppStoreProduct2Details) {
      final offers =
          product.sk2Product.subscription?.promotionalOffers ?? const [];
      for (final offer in offers) {
        if (offer.type.name == 'introductory' &&
            offer.paymentMode.name == 'freeTrial') {
          final days = _periodDays(
            offer.period.unit.name,
            offer.period.value * (offer.periodCount > 0 ? offer.periodCount : 1),
          );
          if (days > 0) return days;
        }
      }
      return null;
    }
    if (product is AppStoreProductDetails) {
      final intro = product.skProduct.introductoryPrice;
      if (intro == null) return null;
      final mode = intro.paymentMode.name;
      if (mode != 'freeTrail' && mode != 'freeTrial') return null;
      final days = _periodDays(
        intro.subscriptionPeriod.unit.name,
        intro.subscriptionPeriod.numberOfUnits *
            (intro.numberOfPeriods > 0 ? intro.numberOfPeriods : 1),
      );
      return days > 0 ? days : null;
    }
  } catch (e) {
    debugPrint('paywallTrialDays: $e');
  }
  return null;
}

final Map<String, bool> _introEligibleThisSession = <String, bool>{};

/// Asks StoreKit 2 whether this Apple ID may still use an introductory offer
/// (free trial or intro price) on [productId]. Apple decides this per
/// subscription group: someone who already used the free trial on the
/// 1 Month or 1 Year plan is NOT eligible for the first-year exit price.
///
/// true / false = Apple's answer (kept for the app session, so Apple is
/// asked once). null = could not be checked (iOS below 15, StoreKit 1 mode,
/// no network, plugin error).
Future<bool?> paywallIntroOfferEligible(String productId) async {
  final id = productId.trim();
  if (id.isEmpty) return null;
  final known = _introEligibleThisSession[id];
  if (known != null) return known;
  try {
    final eligible = await SK2Product.isIntroductoryOfferEligible(id)
        .timeout(const Duration(seconds: 6));
    _introEligibleThisSession[id] = eligible;
    debugPrint('PAYWALL INTRO ELIGIBILITY: $id eligible=$eligible');
    return eligible;
  } catch (e) {
    debugPrint('PAYWALL INTRO ELIGIBILITY: $id could not be checked: $e');
    return null;
  }
}
