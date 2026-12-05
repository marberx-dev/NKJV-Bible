import 'dart:async';

import 'package:biblebookapp/Model/get_audio_model.dart';

import 'package:biblebookapp/constant/app_api_constant.dart';

import 'package:biblebookapp/controller/dashboard_controller.dart';

import 'package:biblebookapp/core/notifiers/download.notifier.dart';

import 'package:biblebookapp/services/analytics/mixpanel_analytics_service.dart';
import 'package:biblebookapp/services/analytics/mixpanel_event_names.dart';
import 'package:biblebookapp/services/paywall_preload_service.dart';
import 'package:biblebookapp/services/paywall_price_cache.dart';
import 'package:biblebookapp/services/premium_entitlement_label_sync.dart';

import 'package:biblebookapp/streak_flow/streak_flow_screens.dart';

import 'package:biblebookapp/view/constants/share_preferences.dart';

import 'package:biblebookapp/view/screens/dashboard/constants.dart';

import 'package:biblebookapp/view/screens/dashboard/home_screen.dart';

import 'package:biblebookapp/view/screens/intro_subcribtion_screen.dart';
import 'package:biblebookapp/view/screens/paywall_navigation.dart';

import 'package:flutter/material.dart';

import 'package:flutter_easyloading/flutter_easyloading.dart';

import 'package:get/get.dart';

import 'package:in_app_purchase/in_app_purchase.dart';

import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';

import 'package:internet_connection_checker_plus/internet_connection_checker_plus.dart';

import 'package:provider/provider.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:url_launcher/url_launcher.dart';

/// Multi-select paywall UI (Old Paper Irresistible HTML).
/// Product IDs / prices come from the same sources as [SubscriptionScreen].
/// Purchases run through the existing invisible [SubscriptionScreen] host —
/// no changes to that purchase / restore logic.

class MultiSelectPaywall extends StatefulWidget {
  const MultiSelectPaywall({
    super.key,
    required this.sixMonthPlan,
    required this.oneYearPlan,
    required this.lifeTimePlan,
    required this.checkad,
    this.selectLifetime = false,
    this.onboardingIntent,
  });

  final String sixMonthPlan;

  final String oneYearPlan;

  final String lifeTimePlan;

  final String checkad;

  /// Open with the Lifetime card selected (e.g. reading Lifetime prompt).
  final bool selectLifetime;

  /// Onboarding answer: `chat` or `pray` changes headline and benefits only.
  final String? onboardingIntent;

  @override
  State<MultiSelectPaywall> createState() => _MultiSelectPaywallState();
}

enum _PwCard { ai, lifetime }

enum _AiDur { sixMonth, oneYear }

/// Display-only price load UI (does not change buy / restore).
enum _PriceUiState { loading, retrying, ready, noInternet, unavailable }

class _MultiSelectPaywallState extends State<MultiSelectPaywall> {
  // Old Paper Irresistible paywall palette (UI only — from HTML).
  static const Color _cream = Color(0xFFF4E9D2);
  static const Color _paper = Color(0xFFFBF4E2);
  static const Color _ink = Color(0xFF2B1F13);
  static const Color _soft = Color(0xFF5A4A30);
  static const Color _gold = Color(0xFFB08B3F);
  static const Color _goldDeep = Color(0xFF96712E);
  static const Color _line = Color(0xFFE2D2B2);
  static const Color _selBorder = Color(0xFF9A5A2A);
  static const Color _ctaTop = Color(0xFFC07A3C);
  static const Color _ctaBot = Color(0xFF9A5323);
  static const String _serif = 'Georgia';

  late _PwCard _sel = widget.selectLifetime ? _PwCard.lifetime : _PwCard.ai;

  _AiDur _dur = _AiDur.oneYear;

  /// Exit / win-back sheet. First close during onboarding shows it once.
  /// In-app paywall does not pass an onboarding intent, so it stays off.
  static const String _exitOfferConsumedPref = 'ms_exit_offer_consumed';

  /// Set by Exit buy success host so MultiSelect can hand off if pop is null.
  static const String _exitOfferBuySuccessPref = 'ms_exit_offer_buy_success_v1';

  bool _exitOfferVisible = false;
  bool _exitOfferShownOnce = false;

  /// Invisible Exit buy host is on the stack (may linger after cancel-without-event).
  bool _exitInvisibleHostActive = false;

  /// Exit-offer product (GetappInfo field_num 8) — display + claim only.
  ProductDetails? _exitOfferProduct;
  String _exitOfferProductId = '';

  /// Display title for exit offer card (copy); product id still from API.
  String _exitOfferHeadline = 'Yearly Premium';
  String _exitOfferBadge = 'SAVE';
  String _exitOfferPrice = '';
  String _exitOfferRenewPrice = '';
  int? _exitOfferPercent;
  String? _exitOfferApiValuePercent;

  bool get _exitOfferEnabled =>
      widget.checkad == 'onboard' &&
      (widget.onboardingIntent == 'chat' || widget.onboardingIntent == 'pray');

  /// Prevents double Home handoff if host Get.offAll and fallback both fire.
  bool _purchaseSuccessHandoffDone = false;

  /// Close ✕: hidden briefly on open, then small / slightly transparent (no circle).
  bool _closeIconVisible = false;
  Timer? _closeIconTimer;

  String get _exitOfferDisplayPrice {
    if (_exitOfferPrice.isNotEmpty) return _exitOfferPrice;
    final live = _exitOfferProduct?.price ?? '';
    if (live.isNotEmpty) return live;
    return '';
  }

  String get _exitOfferOriginalPrice {
    if (_exitOfferRenewPrice.isNotEmpty) return _exitOfferRenewPrice;
    return '';
  }

  String get _exitOfferPercentLabel {
    final p = _resolvedExitOfferPercent();
    if (p > 0) return 'SAVE $p%';
    return 'SAVE';
  }

  String get _exitOfferCtaLabel {
    final p = _resolvedExitOfferPercent();
    if (p > 0) return 'Unlock $p% Off ›';
    return 'Unlock Offer ›';
  }

  Future<bool> _shouldShowExitOffer() async {
    if (!_exitOfferEnabled || _exitOfferShownOnce) return false;
    final consumed = await SharPreferences.getBoolean(_exitOfferConsumedPref);
    return consumed != true;
  }

  Future<void> _presentExitOffer() async {
    await _ensureExitOfferProductLoaded();
    await SharPreferences.setBoolean(_exitOfferConsumedPref, true);
    if (!mounted) return;
    setState(() {
      _exitOfferShownOnce = true;
      _exitOfferVisible = true;
    });
    final intent = widget.onboardingIntent ??
        await PaywallNavigation.savedOnboardingIntent() ??
        '';
    unawaited(MixpanelAnalyticsService.trackExitOfferShown(
      type: 'gift',
      paywallType: (intent == MixpanelEnums.intentChat ||
              intent == MixpanelEnums.intentPray)
          ? MixpanelEnums.autorenew
          : MixpanelEnums.onetime,
      intentAnswer: intent,
    ));
  }

  /// Always [BibleInfo.exitOfferPlanid] (`oneyearautoexit`) — never regular 1Y.
  Future<String> _resolveExitOfferProductId() async {
    try {
      if (Get.isRegistered<DashBoardController>()) {
        final fields =
            Get.find<DashBoardController>().audioData.value.data?.subFields;
        final match = BibleInfo.findExitOfferSubField(fields);
        final id = (match?.identifier ?? '').trim();
        if (id.isNotEmpty && BibleInfo.isExitOfferYearlyProductId(id)) {
          return id;
        }
      }
    } catch (_) {}
    final prefsId =
        (await SharPreferences.getString('exitOfferPlan') ?? '').trim();
    if (prefsId.isNotEmpty && BibleInfo.isExitOfferYearlyProductId(prefsId)) {
      return prefsId;
    }
    return BibleInfo.exitOfferPlanid;
  }

  Future<void> _loadExitOfferMetaFromApi(String productId) async {
    // Default matches GetappInfo field_num 8 value when live field missing.
    _exitOfferApiValuePercent ??= BibleInfo.exitOfferPlanDiscount;
    try {
      if (Get.isRegistered<DashBoardController>()) {
        final fields =
            Get.find<DashBoardController>().audioData.value.data?.subFields;
        final match = BibleInfo.findExitOfferSubField(fields);
        if (match != null) {
          final value = (match.value ?? '').trim();
          // Keep fixed exit-offer display copy (Yearly Premium / SAVE %).
          if (value.isNotEmpty) _exitOfferApiValuePercent = value;
        }
      }
      final prefsVal =
          (await SharPreferences.getString('exitOfferPlanValue') ?? '').trim();
      if (prefsVal.isNotEmpty) _exitOfferApiValuePercent = prefsVal;
    } catch (_) {}
    _exitOfferApiValuePercent ??= BibleInfo.exitOfferPlanDiscount;
  }

  String _formatMoney(double amount, String symbol) {
    final rounded = amount == amount.roundToDouble()
        ? amount.toStringAsFixed(0)
        : amount.toStringAsFixed(2);
    return '$symbol$rounded';
  }

  int _resolvedExitOfferPercent() {
    final live = _exitOfferPercent;
    if (live != null && live > 0 && live < 100) return live;
    final api = int.tryParse(
        _exitOfferApiValuePercent ?? BibleInfo.exitOfferPlanDiscount);
    if (api != null && api > 0 && api < 100) return api;
    return 25;
  }

  /// Same-id first-year vs renewal + strikethrough; API value=25 when no intro.
  void _applyExitOfferPricingFromStore(ProductDetails product) {
    if (!BibleInfo.isExitOfferYearlyProductId(product.id)) {
      debugPrint('MultiSelectPaywall: ignore non-exit product ${product.id}');
      return;
    }
    _exitOfferProduct = product;
    final symbol =
        product.currencySymbol.isNotEmpty ? product.currencySymbol : '\$';

    double? firstYear;
    double? renewYear = product.rawPrice;
    String firstDisplay = product.price;
    String renewDisplay = product.price;

    if (product is AppStoreProductDetails) {
      renewYear = double.tryParse(product.skProduct.price) ?? product.rawPrice;
      renewDisplay = product.skProduct.priceLocale.currencySymbol.isNotEmpty
          ? '${product.skProduct.priceLocale.currencySymbol}${product.skProduct.price}'
          : product.price;
      final intro = product.skProduct.introductoryPrice;
      if (intro != null) {
        firstYear = double.tryParse(intro.price);
        final sym = intro.priceLocale.currencySymbol.isNotEmpty
            ? intro.priceLocale.currencySymbol
            : symbol;
        firstDisplay = '$sym${intro.price}';
      }
    } else if (product is AppStoreProduct2Details) {
      renewYear = product.sk2Product.price;
      renewDisplay = product.sk2Product.displayPrice;
      final offers =
          product.sk2Product.subscription?.promotionalOffers ?? const [];
      for (final offer in offers) {
        if (offer.type == SK2SubscriptionOfferType.introductory &&
            offer.price > 0 &&
            renewYear != null &&
            renewYear > offer.price) {
          firstYear = offer.price;
          firstDisplay = _formatMoney(offer.price, symbol);
          break;
        }
      }
    }

    if (firstYear != null &&
        renewYear != null &&
        renewYear > 0 &&
        renewYear > firstYear) {
      _exitOfferPrice = firstDisplay;
      _exitOfferRenewPrice = renewDisplay;
      _exitOfferPercent = (((renewYear - firstYear) / renewYear) * 100).round();
      return;
    }

    // Store only returned one price ($39.99): treat it as offer, strike via value%.
    final pct = _resolvedExitOfferPercent();
    _exitOfferPercent = pct;
    _exitOfferPrice = product.price;
    if (product.rawPrice > 0 && pct > 0 && pct < 100) {
      final renew = product.rawPrice / (1 - (pct / 100.0));
      _exitOfferRenewPrice = _formatMoney(renew, symbol);
    } else {
      _exitOfferRenewPrice = '';
    }
  }

  Future<void> _ensureExitOfferProductLoaded() async {
    // Hard-lock to Exit Offer Yearly id — do not use regular oneyearauto.
    final id = BibleInfo.exitOfferPlanid;
    _exitOfferProductId = id;
    await _loadExitOfferMetaFromApi(id);

    try {
      await SharPreferences.setString('exitOfferPlan', id);
    } catch (_) {}

    if (_exitOfferProduct != null &&
        BibleInfo.isExitOfferYearlyProductId(_exitOfferProduct!.id)) {
      _applyExitOfferPricingFromStore(_exitOfferProduct!);
      if (_exitOfferPrice.isNotEmpty && _exitOfferRenewPrice.isNotEmpty) {
        return;
      }
    }

    try {
      if (await InAppPurchase.instance.isAvailable()) {
        final response = await InAppPurchase.instance.queryProductDetails(
            <String>{id}).timeout(const Duration(seconds: 10));
        ProductDetails? found;
        for (final p in response.productDetails) {
          if (BibleInfo.isExitOfferYearlyProductId(p.id)) {
            found = p;
            break;
          }
        }
        if (found != null) {
          _applyExitOfferPricingFromStore(found);
          return;
        }
        debugPrint('MultiSelectPaywall: exit offer id not in store response '
            '(notFound=${response.notFoundIDs})');
      }
    } catch (e) {
      debugPrint('MultiSelectPaywall: exit offer product load failed: $e');
    }

    _exitOfferPercent = _resolvedExitOfferPercent();
  }

  ProductDetails? _sixMonth;

  ProductDetails? _oneYear;

  ProductDetails? _lifetime;

  bool _loading = true;

  _PriceUiState _priceUi = _PriceUiState.loading;

  String? _cachedMonthPrice;
  String? _cachedYearPrice;
  String? _cachedLifetimePrice;

  String get _resolvedSixMonth => BibleInfo.isAutoRenewablePaywallMode
      ? BibleInfo.arOneMonthPlanid
      : AppApiConstant.resolveSubscriptionProductId(
          widget.sixMonthPlan,
          BibleInfo.sixMonthPlanid,
        );

  String get _resolvedOneYear => BibleInfo.isAutoRenewablePaywallMode
      ? BibleInfo.arOneYearPlanid
      : AppApiConstant.resolveSubscriptionProductId(
          widget.oneYearPlan,
          BibleInfo.oneYearPlanid,
        );

  String get _resolvedLifetime => AppApiConstant.resolveSubscriptionProductId(
        widget.lifeTimePlan,
        BibleInfo.lifeTimePlanid,
      );

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_onPaywallOpen());
    });

    _closeIconTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      setState(() => _closeIconVisible = true);
    });

    _loadProducts();
  }

  @override
  void dispose() {
    _closeIconTimer?.cancel();
    super.dispose();
  }

  Future<void> _onPaywallOpen() async {
    if (!mounted) return;

    if (!await SubscriptionScreen.isDashboardIapEnabled()) {
      await _leaveIfDashboardIapDisabled();

      return;
    }

    await SubscriptionScreen.trackAndMarkVisiblePaywallOpen();

    final intent = widget.onboardingIntent ?? '';
    final paywallType = (intent == MixpanelEnums.intentChat ||
            intent == MixpanelEnums.intentPray)
        ? MixpanelEnums.autorenew
        : MixpanelEnums.onetime;
    unawaited(MixpanelAnalyticsService.trackPaywallShown(
      trigger: MixpanelAnalyticsService.triggerFromCheckad(widget.checkad),
      paywallId: 'autorenew_paywall',
      paywallType: paywallType,
      planIdsShown: [
        _resolvedSixMonth,
        _resolvedOneYear,
        _resolvedLifetime,
      ],
      hasTrialOffer: paywallType == MixpanelEnums.autorenew,
    ));

    try {
      Provider.of<DownloadProvider>(context, listen: false).disableAd();
    } catch (_) {}

    await SharPreferences.setBoolean('closead', false);

    await SharPreferences.setString('OpenAd', '1');
  }

  Future<void> _leaveIfDashboardIapDisabled() async {
    if (!mounted) return;

    try {
      EasyLoading.dismiss();
    } catch (_) {}

    await _navigateAwayFromPaywall();
  }

  Future<void> _navigateAwayFromPaywall() async {
    if (!mounted) return;

    final intent = widget.onboardingIntent ?? '';
    final paywallType = (intent == MixpanelEnums.intentChat ||
            intent == MixpanelEnums.intentPray)
        ? MixpanelEnums.autorenew
        : MixpanelEnums.onetime;
    unawaited(MixpanelAnalyticsService.trackPaywallDismissed(
      paywallId: 'autorenew_paywall',
      paywallType: paywallType,
      trigger: MixpanelAnalyticsService.triggerFromCheckad(widget.checkad),
      dismissMethod: MixpanelEnums.dismissCloseButton,
    ));

    // If a buy just granted premium but Home handoff lagged, do not flip ads
    // back on — that made Close show "Upgrade to Premium" after a real buy.
    var premiumActive = false;
    try {
      if (Get.isRegistered<DashBoardController>()) {
        premiumActive = Get.find<DashBoardController>().adFree.value;
      }
      if (!premiumActive) {
        final rewarded =
            await SharPreferences.getBoolean('downloadreward') ?? false;
        premiumActive = rewarded;
      }
      if (!premiumActive) {
        premiumActive =
            await SharPreferences.getBoolean('ms_main_paywall_buy_success_v1') ??
                false;
      }
      if (!premiumActive) {
        premiumActive =
            await SharPreferences.getBoolean(_exitOfferBuySuccessPref) ?? false;
      }
    } catch (_) {}
    if (premiumActive) {
      // Close after a real buy → reading Home + Premium Unlocked, not Upgrade.
      try {
        EasyLoading.show(status: 'Processing......');
      } catch (_) {}
      if (Get.isRegistered<DashBoardController>()) {
        await Get.find<DashBoardController>().refreshPremiumStatusFromPrefs();
      }
      await SharPreferences.setBoolean(SharPreferences.deferUpgradeAlert, true);
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('premiumalrt', '1');
      } catch (_) {}
      if (!mounted) return;
      try {
        await EasyLoading.dismiss();
      } catch (_) {}
      Get.offAll(
        () => HomeScreen(
          From: 'premium',
          selectedVerseNumForRead: '',
          selectedBookForRead: '',
          selectedChapterForRead: '',
          selectedBookNameForRead: '',
          selectedVerseForRead: '',
        ),
      );
      return;
    }
    try {
      Provider.of<DownloadProvider>(context, listen: false).enableAd();
    } catch (_) {}

    await SharPreferences.setBoolean('closead', true);

    if (!mounted) return;

    if (Navigator.of(context).canPop()) {
      Get.back();

      return;
    }

    await StreakFlowNavigation.navigateToStreakFlowOrHome(context);
  }

  Future<void> _onInvisibleHostFinished(bool success,
      {required bool wasPurchase}) async {
    if (!success || !mounted) return;
    if (_purchaseSuccessHandoffDone) return;
    _purchaseSuccessHandoffDone = true;

    // Show Processing first so Exit never sits idle while prefs refresh.
    if (wasPurchase) {
      try {
        EasyLoading.show(status: 'Processing......');
      } catch (_) {}
    }

    if (Get.isRegistered<DashBoardController>()) {
      await Get.find<DashBoardController>().refreshPremiumStatusFromPrefs();
    }

    if (!mounted) return;

    if (!wasPurchase) {
      await _navigateAwayFromPaywall();

      return;
    }

    // AR purchase success (incl. onboard): show Premium Unlocked right away,
    // then go Home. Keep Processing visible so Exit never sits idle after Apple OK.
    try {
      EasyLoading.show(status: 'Processing......');
    } catch (_) {}

    await SharPreferences.setBoolean(SharPreferences.deferUpgradeAlert, true);

    try {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setString('premiumalrt', '1');
    } catch (_) {}

    if (!mounted) return;

    // Show Premium Unlocked on Home, not on this paywall — closing the
    // dialog here used to reveal the paywall again after a successful buy.
    try {
      final provider = Provider.of<DownloadProvider>(context, listen: false);

      await provider.warmDataBeforeHomeScreen();
    } catch (e) {
      debugPrint('warmDataBeforeHomeScreen error: $e');
    }

    if (!mounted) return;

    try {
      await EasyLoading.dismiss();
    } catch (_) {}

    Get.offAll(
      () => HomeScreen(
        From: "premium",
        selectedVerseNumForRead: "",
        selectedBookForRead: "",
        selectedChapterForRead: "",
        selectedBookNameForRead: "",
        selectedVerseForRead: "",
      ),
    );
  }

  Future<void> _readPriceCaches() async {
    _cachedMonthPrice = await PaywallPriceCache.read(_resolvedSixMonth);
    _cachedYearPrice = await PaywallPriceCache.read(_resolvedOneYear);
    _cachedLifetimePrice = await PaywallPriceCache.read(_resolvedLifetime);
  }

  Future<void> _persistLivePrices() async {
    final six = _sixMonth;
    if (six != null && six.price.isNotEmpty) {
      await PaywallPriceCache.save(six.id, six.price);
      _cachedMonthPrice = six.price;
    }
    final year = _oneYear;
    if (year != null && year.price.isNotEmpty) {
      await PaywallPriceCache.save(year.id, year.price);
      _cachedYearPrice = year.price;
    }
    final life = _lifetime;
    if (life != null && life.price.isNotEmpty) {
      await PaywallPriceCache.save(life.id, life.price);
      _cachedLifetimePrice = life.price;
    }
  }

  bool get _hasCachedDisplayPrices =>
      (_cachedMonthPrice?.isNotEmpty == true) ||
      (_cachedYearPrice?.isNotEmpty == true) ||
      (_cachedLifetimePrice?.isNotEmpty == true);

  bool get _hasLiveOrCachedPrices {
    final monthOk = (_sixMonth?.price.isNotEmpty == true) ||
        (_cachedMonthPrice?.isNotEmpty == true);
    final yearOk = (_oneYear?.price.isNotEmpty == true) ||
        (_cachedYearPrice?.isNotEmpty == true);
    final lifeOk = (_lifetime?.price.isNotEmpty == true) ||
        (_cachedLifetimePrice?.isNotEmpty == true);
    return monthOk || yearOk || lifeOk;
  }

  Future<void> _loadProducts({bool isRetry = false}) async {
    if (!mounted) return;

    await _readPriceCaches();
    if (!mounted) return;

    // Same data path as SubscriptionScreen / PaywallPreloadService.
    ProductDetails? six;
    ProductDetails? year;
    ProductDetails? life;

    void assignFrom(Iterable<ProductDetails> list) {
      for (final p in list) {
        final id = p.id.toLowerCase();
        // Paywall shows AR 1-month in the short slot (not AR 6-month).
        if (six == null &&
            (p.id == _resolvedSixMonth ||
                BibleInfo.isArOneMonthProductId(p.id))) {
          six = p;
        } else if (year == null &&
            (p.id == _resolvedOneYear ||
                BibleInfo.isArOneYearProductId(p.id))) {
          year = p;
        } else if (life == null &&
            (p.id == _resolvedLifetime ||
                (id.contains('lifetime') && !id.contains('exit')))) {
          life = p;
        }
      }
    }

    // Session preload first (no StoreKit) — paint prices immediately when known.
    assignFrom(PaywallPreloadService.getPreloadedProducts());
    final hasPreloadPrices = (six?.price.isNotEmpty == true) ||
        (year?.price.isNotEmpty == true) ||
        (life?.price.isNotEmpty == true);
    final canShowCached = _hasCachedDisplayPrices || hasPreloadPrices;

    if (canShowCached && !isRetry) {
      setState(() {
        _sixMonth = six ?? _sixMonth;
        _oneYear = year ?? _oneYear;
        _lifetime = life ?? _lifetime;
        if (_oneYear == null && _sixMonth != null) {
          _dur = _AiDur.sixMonth;
        }
        _loading = false;
        _priceUi = _PriceUiState.ready;
      });
    } else {
      setState(() {
        _loading = true;
        _priceUi = isRetry ? _PriceUiState.retrying : _PriceUiState.loading;
      });
    }

    final online = await InternetConnection().hasInternetAccess;
    if (!mounted) return;
    if (!online) {
      if (_hasCachedDisplayPrices || hasPreloadPrices) {
        setState(() {
          _sixMonth = six ?? _sixMonth;
          _oneYear = year ?? _oneYear;
          _lifetime = life ?? _lifetime;
          _loading = false;
          _priceUi = _PriceUiState.ready;
        });
      } else {
        setState(() {
          _loading = false;
          _priceUi = _PriceUiState.noInternet;
        });
      }
      return;
    }

    try {
      var products = PaywallPreloadService.getPreloadedProducts();
      // Only request prices when session preload is empty (splash already
      // fetched once). Do not re-query StoreKit on every paywall open.
      if (products.isEmpty) {
        await PaywallPreloadService.preloadPaywallData()
            .timeout(const Duration(seconds: 10));
        products = PaywallPreloadService.getPreloadedProducts();
      }
      assignFrom(products);

      // Display-only fallback: StoreKit only if a slot is still missing.
      if (six == null || year == null || life == null) {
        if (await InAppPurchase.instance.isAvailable()) {
          final ids = <String>{
            ...AppApiConstant.subscriptionProductIdQueryVariants(
                _resolvedSixMonth),
            ...AppApiConstant.subscriptionProductIdQueryVariants(
                _resolvedOneYear),
            ...AppApiConstant.subscriptionProductIdQueryVariants(
                _resolvedLifetime),
          };
          final response = await InAppPurchase.instance
              .queryProductDetails(ids)
              .timeout(const Duration(seconds: 10));
          assignFrom(response.productDetails);
        }
      }
    } catch (e) {
      debugPrint('MultiSelectPaywall: store price load failed: $e');
    }

    if (!mounted) return;

    setState(() {
      _sixMonth = six ?? _sixMonth;
      _oneYear = year ?? _oneYear;
      _lifetime = life ?? _lifetime;
      if (_oneYear == null && _sixMonth != null) {
        _dur = _AiDur.sixMonth;
      }
    });

    await _persistLivePrices();
    if (!mounted) return;

    final ready = _hasLiveOrCachedPrices;
    setState(() {
      _loading = false;
      _priceUi = ready ? _PriceUiState.ready : _PriceUiState.unavailable;
    });
  }

  ProductDetails? get _selectedAiProduct =>
      _dur == _AiDur.oneYear ? _oneYear : _sixMonth;

  String get _selectedProductId {
    if (_sel == _PwCard.lifetime) return _resolvedLifetime;

    return _dur == _AiDur.oneYear ? _resolvedOneYear : _resolvedSixMonth;
  }

  void _trackPlanSelected(String planId) {
    final intent = widget.onboardingIntent ?? '';
    final paywallType = (intent == MixpanelEnums.intentChat ||
            intent == MixpanelEnums.intentPray)
        ? MixpanelEnums.autorenew
        : MixpanelEnums.onetime;
    unawaited(MixpanelAnalyticsService.trackPaywallPlanSelected(
      paywallId: 'autorenew_paywall',
      paywallType: paywallType,
      planId: planId,
      isTrial: paywallType == MixpanelEnums.autorenew &&
          planId != _resolvedLifetime,
      trigger: MixpanelAnalyticsService.triggerFromCheckad(widget.checkad),
    ));
  }

  /// Slot for SubscriptionScreen: 0=6mo, 1=1yr, 2=lifetime.

  int get _selectedPlanSlot {
    if (_sel == _PwCard.lifetime) return 2;

    return _dur == _AiDur.oneYear ? 1 : 0;
  }

  /// (1 - yearly / (monthly × 12)) × 100 from store prices. Null if unknown.
  int? get _yearSavePercent {
    final monthly = _sixMonth?.rawPrice ?? 0;
    final yearly = _oneYear?.rawPrice ?? 0;
    if (monthly <= 0 || yearly <= 0) return null;
    final percent = (1 - yearly / (monthly * 12)) * 100;
    if (percent <= 0 || percent >= 100) return null;
    return percent.round();
  }

  String get _aiPrice {
    final p = _selectedAiProduct;
    if (p != null && p.price.isNotEmpty) return p.price;
    if (_dur == _AiDur.oneYear) {
      return _cachedYearPrice ?? '';
    }
    return _cachedMonthPrice ?? '';
  }

  String get _lifetimePrice {
    final p = _lifetime;
    if (p != null && p.price.isNotEmpty) return p.price;
    return _cachedLifetimePrice ?? '';
  }

  bool get _canTapPurchase {
    if (_loading || _priceUi != _PriceUiState.ready) return false;
    if (_sel == _PwCard.lifetime) return _lifetimePrice.isNotEmpty;
    return _dur == _AiDur.oneYear
        ? _yearPrice.isNotEmpty
        : _monthPrice.isNotEmpty;
  }

  String get _ctaLabel => _sel == _PwCard.lifetime
      ? 'Unlock Lifetime Access'
      : 'Start My 3-Day Free Trial';

  String get _trustLine => _sel == _PwCard.lifetime
      ? 'One-time payment · Secure checkout'
      : 'No charge today · Cancel anytime';

  String get _monthPrice {
    final p = _sixMonth;
    if (p != null && p.price.isNotEmpty) return p.price;
    return _cachedMonthPrice ?? '';
  }

  String get _yearPrice {
    final p = _oneYear;
    if (p != null && p.price.isNotEmpty) return p.price;
    return _cachedYearPrice ?? '';
  }

  String get _yearAnchor {
    final monthly = _sixMonth?.rawPrice ?? 0;
    if (monthly > 0) {
      final anchor = monthly * 12;
      final symbol = (_sixMonth?.currencySymbol.isNotEmpty == true)
          ? _sixMonth!.currencySymbol
          : '\$';
      return '$symbol${anchor.toStringAsFixed(2)}';
    }
    return '\$71.88';
  }

  bool get _intentCopy {
    if (_sel == _PwCard.lifetime) return false;
    final intent = widget.onboardingIntent;
    return intent == 'chat' || intent == 'pray';
  }

  String get _headline {
    if (_sel == _PwCard.lifetime) return 'Pay Once. Read Ad-Free.';
    if (widget.onboardingIntent == 'chat') {
      return "Ask Anything.\nGet Scripture's Answer.";
    }
    if (widget.onboardingIntent == 'pray') {
      return 'Make Time to Pray\nEvery Day.';
    }
    if (_dur == _AiDur.oneYear) return 'A Year of Deeper Faith';
    return 'Go Deeper. Every Day.';
  }

  String get _subhead {
    if (_sel == _PwCard.lifetime) {
      return 'Your reading & study tools, for life.';
    }
    if (widget.onboardingIntent == 'chat') {
      return 'Unlimited AI. Ad-free reading.';
    }
    if (widget.onboardingIntent == 'pray') {
      return 'Bring what is on your heart to God.';
    }
    if (_dur == _AiDur.oneYear) {
      return 'Unlimited Bible AI + ad-free reading.';
    }
    return 'One plan. Unlimited Bible AI. No ads.';
  }

  String get _belowCta {
    if (_sel == _PwCard.lifetime) {
      return 'No subscription · Yours on every device you sign in to.';
    }

    if (_dur == _AiDur.oneYear) {
      return 'Then $_aiPrice/year · Auto-renews · Cancel anytime.';
    }

    return 'Then $_aiPrice/month · Auto-renews · Cancel anytime.';
  }

  Future<void> _openLegal(String url) async {
    final uri = Uri.parse(url);
    // Do not gate on canLaunchUrl — on some iPads / iPhone 12 builds it
    // returns false for https and silently no-ops (SE still worked).
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
      if (opened) return;
    } catch (_) {}
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Future<void> _continueLimited() async {
    if (await _shouldShowExitOffer()) {
      await _presentExitOffer();
      return;
    }
    await _navigateAwayFromPaywall();
  }

  Future<void> _onClose() async {
    // Exit offer is once per onboarding. Closing it leaves; it does not
    // return to the main paywall.
    if (_exitOfferVisible) {
      await _navigateAwayFromPaywall();
      return;
    }
    if (await _shouldShowExitOffer()) {
      await _presentExitOffer();
      return;
    }
    await _navigateAwayFromPaywall();
  }

  /// Exit sheet CTA — buys oneyearautoexit only (never regular 1Y plan).
  Future<void> _claimExitGift() async {
    if (!mounted) return;
    // Second tap while buy/handoff is live must not abort success with pop(false).
    if (_exitInvisibleHostActive || _purchaseSuccessHandoffDone) {
      final buyOk =
          await SharPreferences.getBoolean(_exitOfferBuySuccessPref) ?? false;
      if (buyOk || _purchaseSuccessHandoffDone) {
        await _onInvisibleHostFinished(true, wasPurchase: true);
      }
      return;
    }
    await _ensureExitOfferProductLoaded();
    if (!mounted) return;
    // Keep Exit offer visible under Processing / Apple sheet (don't flash Main Paywall).
    try {
      await SharPreferences.setBoolean(_exitOfferBuySuccessPref, false);
    } catch (_) {}

    final productId = BibleInfo.exitOfferPlanid;
    _exitOfferProductId = productId;
    await _startExitOfferPurchase(productId);
  }

  Future<void> _startExitOfferPurchase(String productId) async {
    if (!await SubscriptionScreen.isDashboardIapEnabled()) return;
    if (!mounted) return;

    // Do not pop(false) a live host — that aborted Apple success and left Exit
    // idle until a second CTA. Ignore re-entry while host is active.
    if (_exitInvisibleHostActive) {
      final buyOk =
          await SharPreferences.getBoolean(_exitOfferBuySuccessPref) ?? false;
      if (buyOk) {
        await _onInvisibleHostFinished(true, wasPurchase: true);
      }
      return;
    }

    final expiryBefore = await _ownedExpiry();
    _exitInvisibleHostActive = true;
    try {
      EasyLoading.show(status: 'Processing......');
    } catch (_) {}
    bool? ok;
    try {
      // Passthrough route: no modal barrier, so cancel-without-event cannot freeze Exit.
      ok = await Navigator.of(context).push<bool>(
        _ExitInvisiblePurchaseRoute(
          child: SubscriptionScreen(
            sixMonthPlan: _resolvedSixMonth,
            oneYearPlan: _resolvedOneYear,
            lifeTimePlan: _resolvedLifetime,
            checkad: widget.checkad,
            invisiblePurchaseHost: true,
            autoStartProductId: productId,
          ),
        ),
      );
    } finally {
      _exitInvisibleHostActive = false;
    }

    // Success → Home + Premium Unlocked. Cancel / no success flag → stay on Exit.
    if (!mounted) return;
    if (ok == true) {
      await _onInvisibleHostFinished(true, wasPurchase: true);
      return;
    }
    // Retry flag / entitlement — host may pop null/false before prefs write.
    for (var attempt = 0; attempt < 5; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(Duration(milliseconds: 200 * attempt));
      }
      if (!mounted) return;
      final buyOk =
          await SharPreferences.getBoolean(_exitOfferBuySuccessPref) ?? false;
      if (buyOk) {
        try {
          await SharPreferences.setBoolean(_exitOfferBuySuccessPref, false);
        } catch (_) {}
        await _onInvisibleHostFinished(true, wasPurchase: true);
        return;
      }
      if (await _localEntitlementLooksActiveAfterBuy(expiryBefore)) {
        await _onInvisibleHostFinished(true, wasPurchase: true);
        return;
      }
    }
  }

  /// Host sometimes pops null/false after a successful local entitlement write.
  /// Retry briefly so You're in / trial drawer prefs can still run via Home.
  Future<bool> _localEntitlementLooksActiveAfterBuy(
    DateTime? expiryBefore,
  ) async {
    for (var attempt = 0; attempt < 4; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(Duration(milliseconds: 250 * attempt));
      }
      if (!mounted) return false;
      final expiry = await _ownedExpiry();
      if (expiry != null &&
          expiry.isAfter(DateTime.now()) &&
          (expiryBefore == null || expiry.isAfter(expiryBefore))) {
        return true;
      }
    }
    return false;
  }

  Future<void> _finishPurchaseHostIfSucceeded(
    bool? ok, {
    required DateTime? expiryBefore,
  }) async {
    if (!mounted) return;
    if (ok == true) {
      try {
        await SharPreferences.setBoolean('ms_main_paywall_buy_success_v1', false);
      } catch (_) {}
      await _onInvisibleHostFinished(true, wasPurchase: true);
      return;
    }
    // Host success path may Get.offAll Home itself — retry flag/entitlement
    // so a null/false pop after a real buy still leaves Main for Home.
    for (var attempt = 0; attempt < 5; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(Duration(milliseconds: 200 * attempt));
      }
      if (!mounted) return;
      final buyOk =
          await SharPreferences.getBoolean('ms_main_paywall_buy_success_v1') ??
              false;
      if (buyOk) {
        try {
          await SharPreferences.setBoolean(
              'ms_main_paywall_buy_success_v1', false);
        } catch (_) {}
        await _onInvisibleHostFinished(true, wasPurchase: true);
        return;
      }
      if (await _localEntitlementLooksActiveAfterBuy(expiryBefore)) {
        await _onInvisibleHostFinished(true, wasPurchase: true);
        return;
      }
    }
  }

  String _formatPlanExpiry(DateTime date) {
    const months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  String? _kindFromStoreProductId(String productId) {
    final id = productId.toLowerCase();
    if (id.contains('lifetime')) return 'lifetime';
    if (BibleInfo.isArOneYearProductId(productId) || id.contains('oneyear')) {
      return 'year';
    }
    if (BibleInfo.isOneMonthProductId(productId) ||
        BibleInfo.isArSixMonthProductId(productId) ||
        id.contains('sixmonth')) {
      return 'month';
    }
    return null;
  }

  DateTime? _parseStoreTransactionDate(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final iso = DateTime.tryParse(trimmed);
    if (iso != null) return iso;
    final numeric = int.tryParse(trimmed);
    if (numeric == null) return null;
    if (numeric > 1000000000000) {
      return DateTime.fromMillisecondsSinceEpoch(numeric);
    }
    if (numeric > 1000000000) {
      return DateTime.fromMillisecondsSinceEpoch(numeric * 1000);
    }
    return null;
  }

  DateTime? _expiryFromLastPurchase(String kind, DateTime? purchasedAt) {
    if (purchasedAt == null) return null;
    if (kind == 'year') {
      return purchasedAt.add(const Duration(days: 366));
    }
    if (kind == 'month') {
      return purchasedAt.add(const Duration(days: 30));
    }
    return null;
  }

  Future<({String kind, DateTime? purchasedAt})?> _ownedKindFromStore() async {
    StreamSubscription<List<PurchaseDetails>>? sub;
    try {
      final dated = <String, DateTime>{};
      final undated = <String>{};
      sub = InAppPurchase.instance.purchaseStream.listen((purchases) {
        for (final p in purchases) {
          if (p.status == PurchaseStatus.restored ||
              p.status == PurchaseStatus.purchased) {
            final at = _parseStoreTransactionDate(p.transactionDate);
            if (at != null) {
              final prev = dated[p.productID];
              if (prev == null || at.isAfter(prev)) {
                dated[p.productID] = at;
              }
            } else {
              undated.add(p.productID);
            }
          }
          if (p.pendingCompletePurchase) {
            InAppPurchase.instance.completePurchase(p);
          }
        }
      });
      await InAppPurchase.instance.restorePurchases();
      await Future<void>.delayed(const Duration(milliseconds: 2500));

      if (dated.isNotEmpty) {
        String? lastId;
        DateTime? lastAt;
        dated.forEach((id, at) {
          if (lastAt == null || at.isAfter(lastAt!)) {
            lastAt = at;
            lastId = id;
          }
        });
        if (lastId != null) {
          final kind = _kindFromStoreProductId(lastId!);
          if (kind != null) {
            return (kind: kind, purchasedAt: lastAt);
          }
        }
      }

      String? kind;
      for (final id in undated) {
        final next = _kindFromStoreProductId(id);
        if (next == 'year') kind = 'year';
        if (next == 'month' && kind != 'year') kind = 'month';
        if (next == 'lifetime' && kind == null) kind = 'lifetime';
      }
      if (kind == null) return null;
      return (kind: kind, purchasedAt: null);
    } catch (_) {
      return null;
    } finally {
      await sub?.cancel();
    }
  }

  Future<String?> _ownedKindFromLastBuy() async {
    try {
      final id = await PremiumEntitlementLabelSync.readLastProductId();
      if (id == null || id.isEmpty) return null;
      final plan = PremiumEntitlementLabelSync.planKeyForProductId(id);
      if (plan == 'platinum') return 'lifetime';
      if (plan == 'gold' || plan == 'twoyear') return 'year';
      if (plan == 'silver') return 'month';
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _ownedActiveKind() async {
    try {
      final download = Provider.of<DownloadProvider>(context, listen: false);
      final plan = (await download.getSubscriptionPlan())?.toLowerCase().trim();
      final raw = await SharPreferences.getString(
        SharPreferences.isRewardAdViewTime,
      );
      DateTime? expiry;
      if (raw != null && raw.isNotEmpty) {
        expiry = DateTime.tryParse(raw);
      }
      final active = expiry != null && !expiry.isBefore(DateTime.now());
      if (plan == 'platinum') return 'lifetime';
      if (plan == 'gold') return 'year';
      if (plan == 'silver') return 'month';
      if (active) return 'month';
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<DateTime?> _ownedExpiry() async {
    try {
      final raw = await SharPreferences.getString(
        SharPreferences.isRewardAdViewTime,
      );
      if (raw == null || raw.isEmpty) return null;
      return DateTime.tryParse(raw);
    } catch (_) {
      return null;
    }
  }

  String get _tryingKind {
    if (_sel == _PwCard.lifetime) return 'lifetime';
    return _dur == _AiDur.oneYear ? 'year' : 'month';
  }

  Future<void> _onPrimaryCta() async {
    // QA/sandbox builds: ignore local plan + Keychain memory; trust Apple only.
    final qaBuild = await PremiumEntitlementLabelSync.isQaBuild();
    var owned = qaBuild ? null : await _ownedActiveKind();
    DateTime? storePurchasedAt;
    if (!mounted) return;
    if (owned == null && !qaBuild) {
      owned = await _ownedKindFromLastBuy();
    }
    if (!mounted) return;
    if (owned == null) {
      EasyLoading.show(status: 'Please wait...');
      final store = await _ownedKindFromStore();
      owned = store?.kind;
      storePurchasedAt = store?.purchasedAt;
      await EasyLoading.dismiss();
      if (!mounted) return;
    }
    if (owned == null) {
      await _startPurchase();
      return;
    }
    var expiry = await _ownedExpiry();
    if (expiry == null && owned != 'lifetime') {
      expiry = _expiryFromLastPurchase(owned, storePurchasedAt);
    }
    if (!mounted) return;
    final action = await _showAlreadyHavePlanBox(
      ownedKind: owned,
      tryingKind: _tryingKind,
      expiry: expiry,
    );
    if (!mounted) return;
    if (action == 'buy') {
      await _startPurchase();
    } else if (action == 'restore') {
      await _restorePurchases();
    }
  }

  Future<String?> _showAlreadyHavePlanBox({
    required String ownedKind,
    required String tryingKind,
    DateTime? expiry,
  }) {
    final ownedLifetime = ownedKind == 'lifetime';
    final tryingLifetime = tryingKind == 'lifetime';
    final tryingYear = tryingKind == 'year';
    final lastPlanLabel = ownedKind == 'year' ? '1 Year' : '1 Month';
    final expired = expiry != null && expiry.isBefore(DateTime.now());
    final expiryLabel = expiry != null ? _formatPlanExpiry(expiry) : null;

    final title = ownedLifetime
        ? 'You Already Own\nLifetime'
        : 'You Already Have\nan Active Plan';
    final String body;
    if (ownedLifetime) {
      body = tryingLifetime
          ? 'You already have Lifetime Ad-Free Study access.'
          : 'You have Lifetime Ad-Free Study access. The AI Premium plan adds Unlimited AI without using credits and will renew automatically ${tryingYear ? 'each year' : 'each month'}.';
    } else if (expired && expiryLabel != null) {
      body =
          'Your last plan was $lastPlanLabel. It expired on $expiryLabel. Purchasing another plan will create an additional charge.';
    } else if (expiryLabel != null) {
      body =
          'Your last $lastPlanLabel plan is currently active until $expiryLabel. Purchasing another plan will create an additional charge.';
    } else {
      body =
          'Your last plan is $lastPlanLabel. Purchasing another plan will create an additional charge.';
    }
    final addLabel = tryingLifetime
        ? 'Add Lifetime Access'
        : (ownedLifetime
            ? 'Add Unlimited AI'
            : (tryingYear ? 'Add 1 Year Plan' : 'Add 1 Month Plan'));
    final showPrice = ownedLifetime && !tryingLifetime;
    final hideAdd = !ownedLifetime || tryingLifetime;

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final mq = MediaQuery.of(ctx).size;
        final isTablet = mq.width > 600;
        final addIsLifetime = tryingLifetime;
        return Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: isTablet ? mq.width * 0.45 : mq.width * 0.85,
              padding: EdgeInsets.fromLTRB(
                isTablet ? 24 : 20,
                isTablet ? 18 : 14,
                isTablet ? 24 : 20,
                isTablet ? 22 : 18,
              ),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFF6EBDD), Color(0xFFEBDDC9)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFFD2C1A8), width: 1.1),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.10),
                    blurRadius: 10,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: GestureDetector(
                      onTap: () => Navigator.of(ctx).pop(),
                      child: Icon(
                        Icons.close,
                        size: isTablet ? 22 : 20,
                        color: const Color(0xFF7B5536),
                      ),
                    ),
                  ),
                  Container(
                    width: isTablet ? 56 : 48,
                    height: isTablet ? 56 : 48,
                    decoration: BoxDecoration(
                      color: ownedLifetime
                          ? const Color(0xFFF6E8C8)
                          : const Color(0xFFE7DEFA),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      ownedLifetime
                          ? Icons.diamond_outlined
                          : Icons.calendar_today_outlined,
                      size: isTablet ? 26 : 22,
                      color: ownedLifetime
                          ? const Color(0xFFB07A1E)
                          : const Color(0xFF5B3FBF),
                    ),
                  ),
                  SizedBox(height: isTablet ? 16 : 14),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: isTablet ? 24 : 20,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                      color: const Color(0xFF101B2B),
                    ),
                  ),
                  SizedBox(height: isTablet ? 12 : 10),
                  Text(
                    body,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: isTablet ? 16 : 14,
                      height: 1.45,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF5C534C),
                    ),
                  ),
                  if (!ownedLifetime && expiryLabel != null) ...[
                    SizedBox(height: isTablet ? 10 : 8),
                    Text(
                      expired
                          ? 'Expired on $expiryLabel'
                          : 'Expires on $expiryLabel',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: isTablet ? 16 : 14,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF101B2B),
                      ),
                    ),
                  ],
                  SizedBox(height: isTablet ? 22 : 18),
                  if (!hideAdd) ...[
                    SizedBox(
                      width: double.infinity,
                      height: isTablet ? 52 : 48,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: addIsLifetime
                                ? const [Color(0xFF2E9457), Color(0xFF166438)]
                                : const [Color(0xFFC08D22), Color(0xFF8E5F10)],
                          ),
                          borderRadius: BorderRadius.circular(28),
                        ),
                        child: ElevatedButton(
                          onPressed: () => Navigator.of(ctx).pop('buy'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(28),
                            ),
                          ),
                          child: Text(
                            addLabel,
                            style: TextStyle(
                              fontSize: isTablet ? 17 : 15,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: isTablet ? 10 : 8),
                  ],
                  SizedBox(
                    width: double.infinity,
                    height: isTablet ? 52 : 48,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(ctx).pop('restore'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFF7F2EA),
                        foregroundColor: const Color(0xFF5B3FBF),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(28),
                        ),
                      ),
                      child: Text(
                        'Restore My Current Plan',
                        style: TextStyle(
                          fontSize: isTablet ? 17 : 15,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF5B3FBF),
                        ),
                      ),
                    ),
                  ),
                  if (showPrice) ...[
                    SizedBox(height: isTablet ? 12 : 10),
                    Text(
                      _belowCta,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: isTablet ? 12 : 11,
                        color: const Color(0xFF5B3FBF),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Purchase via existing invisible SubscriptionScreen (unchanged IAP logic).

  Future<void> _startPurchase() async {
    if (!await SubscriptionScreen.isDashboardIapEnabled()) return;

    if (!mounted) return;

    final expiryBefore = await _ownedExpiry();
    if (!mounted) return;

    final ok = await Navigator.of(context).push<bool>(
      PageRouteBuilder<bool>(
        opaque: false,
        barrierDismissible: false,
        barrierColor: Colors.transparent,
        pageBuilder: (ctx, _, __) => SubscriptionScreen(
          sixMonthPlan: _resolvedSixMonth,
          oneYearPlan: _resolvedOneYear,
          lifeTimePlan: _resolvedLifetime,
          checkad: widget.checkad,
          initialSelectedPlanIndex: _selectedPlanSlot,
          autoStartSelectedPlanPurchase: true,
          invisiblePurchaseHost: true,
        ),
      ),
    );

    await _finishPurchaseHostIfSucceeded(ok, expiryBefore: expiryBefore);
  }

  Future<void> _restorePurchases() async {
    if (!await SubscriptionScreen.isDashboardIapEnabled()) return;

    if (!mounted) return;

    EasyLoading.show(status: "Restoring...");

    final ok = await Navigator.of(context).push<bool>(
      PageRouteBuilder<bool>(
        opaque: false,
        barrierDismissible: false,
        barrierColor: Colors.transparent,
        pageBuilder: (ctx, _, __) => SubscriptionScreen(
          sixMonthPlan: _resolvedSixMonth,
          oneYearPlan: _resolvedOneYear,
          lifeTimePlan: _resolvedLifetime,
          checkad: widget.checkad,
          invisiblePurchaseHost: true,
          autoStartRestore: true,
        ),
      ),
    );

    if (ok == true && mounted) {
      await _onInvisibleHostFinished(true, wasPurchase: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isTablet = w > 600;
    // Keep tablet content wider so plan cards / benefits aren't sparse.
    final hPad = isTablet ? (w * 0.05).clamp(24.0, 40.0) : 22.0;

    final header = <Widget>[
      // Top inset only — close is a SafeArea overlay (clears iPad status bar).
      SizedBox(height: MediaQuery.paddingOf(context).top + (isTablet ? 16 : 8)),
      const SizedBox(height: 28),
      _buildAppIconHeader(isTablet),
      SizedBox(height: isTablet ? 14 : 8),
      // Fixed slots so Month / Year / Lifetime text swaps don't shift layout.
      SizedBox(
        height: _intentCopy ? (isTablet ? 88 : 72) : (isTablet ? 72 : 56),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: Text(
            _headline,
            key: ValueKey<String>(_headline),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: _serif,
              fontWeight: FontWeight.w700,
              fontSize: isTablet ? 32 : 24,
              height: 1.08,
              letterSpacing: -0.3,
              color: const Color(0xFF241A0F),
            ),
          ),
        ),
      ),
      SizedBox(height: isTablet ? 8 : 4),
      SizedBox(
        height: isTablet ? 44 : 36,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          child: Text(
            _subhead,
            key: ValueKey<String>(_subhead),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: isTablet ? 17 : 13.5,
              fontWeight: FontWeight.w600,
              color: _soft,
            ),
          ),
        ),
      ),
      SizedBox(height: isTablet ? 18 : 11),
      _buildBenefits(isTablet),
      SizedBox(height: isTablet ? 16 : 11),
      Container(
        height: 1,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Colors.transparent,
              Color(0xFFE2D2B2),
              Colors.transparent,
            ],
          ),
        ),
      ),
      SizedBox(height: isTablet ? 14 : 9),
      _buildConfidence(isTablet),
      // Always reserve reassure space so Lifetime doesn't collapse the column.
      SizedBox(height: isTablet ? 16 : 14),
      AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: _sel == _PwCard.lifetime ? 0 : 1,
        child: IgnorePointer(
          ignoring: _sel == _PwCard.lifetime,
          child: _buildReassure(isTablet),
        ),
      ),
      SizedBox(height: isTablet ? 20 : 16),
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        await _onClose();
      },
      child: Scaffold(
        backgroundColor: _cream,
        body: Stack(
          children: [
            // Paper texture feel (UI only).
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _cream,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      _cream.withValues(alpha: 0.95),
                      _cream,
                    ],
                  ),
                ),
              ),
            ),
            // Phone + iPad: pin plan cards / CTA at bottom so Month↔Year↔
            // Lifetime switches only reflow the scrollable top copy (no jump).
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isTablet ? 720 : double.infinity,
                ),
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 8),
                        child: Column(children: header),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: isTablet ? hPad : 0,
                      ),
                      child: _buildFooter(isTablet, w),
                    ),
                  ],
                ),
              ),
            ),
            if (_exitOfferVisible) _buildExitOffer(isTablet),
            if (_priceUi != _PriceUiState.ready)
              _buildPriceStatusOverlay(isTablet),
            // True top-right of screen; SafeArea clears Wi‑Fi / battery on iPad.
            // Small ✕ only (no circle); appear after a short delay.
            if (!_exitOfferVisible && _closeIconVisible)
              Positioned(
                top: 0,
                right: 0,
                child: SafeArea(
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: isTablet ? 6 : 4,
                      right: isTablet ? 20 : 12,
                    ),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _onClose,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Opacity(
                          opacity: 0.55,
                          child: Icon(
                            Icons.close,
                            size: isTablet ? 20 : 16,
                            color: const Color(0xFF6B5A44),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPriceStatusOverlay(bool isTablet) {
    final loading =
        _priceUi == _PriceUiState.loading || _priceUi == _PriceUiState.retrying;
    final noNet = _priceUi == _PriceUiState.noInternet;
    final title = loading
        ? (_priceUi == _PriceUiState.retrying
            ? 'Retrying...'
            : 'Getting your price...')
        : (noNet ? 'No Internet Connection' : 'Price unavailable');
    final body = loading
        ? (_priceUi == _PriceUiState.retrying
            ? 'Getting your price again...'
            : 'Please wait a moment')
        : (noNet
            ? 'Please check your internet connection and try again.'
            : "We couldn't load the purchase price. This may be a temporary issue. Please try again.");

    return Positioned.fill(
      child: ColoredBox(
        color: _cream.withValues(alpha: 0.97),
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: isTablet ? 48 : 28),
            child: Column(
              children: [
                Align(
                  alignment: Alignment.topRight,
                  child: IconButton(
                    onPressed: _onClose,
                    icon: const Icon(Icons.close, color: Color(0xFF6B5A44)),
                  ),
                ),
                const Spacer(),
                Container(
                  width: isTablet ? 72 : 64,
                  height: isTablet ? 72 : 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: loading
                        ? const Color(0xFFEFE3C8)
                        : const Color(0xFFF6E6DF),
                  ),
                  child: loading
                      ? const Padding(
                          padding: EdgeInsets.all(16),
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: Color(0xFF9A5323),
                          ),
                        )
                      : Icon(
                          noNet ? Icons.wifi_off_rounded : Icons.error_outline,
                          size: 32,
                          color: const Color(0xFFA8502F),
                        ),
                ),
                const SizedBox(height: 18),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: _serif,
                    fontWeight: FontWeight.w700,
                    fontSize: isTablet ? 24 : 22,
                    color: const Color(0xFF241A0F),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  body,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: isTablet ? 15 : 14,
                    fontWeight: FontWeight.w600,
                    fontStyle: loading ? FontStyle.italic : FontStyle.normal,
                    color: _soft,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 28),
                if (loading)
                  SizedBox(
                    width: double.infinity,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFFD9C7A8),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        child: Text(
                          'Loading price...',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: _serif,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                            color: const Color(0xFF6B5A44),
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  SizedBox(
                    width: double.infinity,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [_ctaTop, _ctaBot],
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: ElevatedButton.icon(
                        onPressed: () => _loadProducts(isRetry: true),
                        icon: const Icon(Icons.refresh_rounded,
                            color: Color(0xFFFFF6EA)),
                        label: Text(
                          'Try Again',
                          style: TextStyle(
                            fontFamily: _serif,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                            color: const Color(0xFFFFF6EA),
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                    ),
                  ),
                const Spacer(flex: 2),
                Text(
                  'Terms  ·  Restore  ·  Privacy',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _soft.withValues(alpha: 0.75),
                  ),
                ),
                const SizedBox(height: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAppIconHeader(bool isTablet) {
    return Column(
      children: [
        Container(
          width: isTablet ? 88 : 78,
          height: isTablet ? 88 : 78,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(17),
            boxShadow: [
              BoxShadow(
                color: const Color(0x8050320F),
                blurRadius: 26,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Image.asset(
            'assets/Icon-1024.png',
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => ColoredBox(
              color: const Color(0xFFE8D5C4),
              child: Icon(Icons.menu_book, size: 36, color: _goldDeep),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 34,
              height: 1,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.transparent, Color(0xFFB6945A)],
                ),
              ),
            ),
            const SizedBox(width: 9),
            Text(
              'PREMIUM',
              style: TextStyle(
                fontFamily: _serif,
                fontWeight: FontWeight.w700,
                letterSpacing: 3.5,
                fontSize: isTablet ? 13.5 : 12.5,
                color: const Color(0xFF9A7430),
              ),
            ),
            const SizedBox(width: 9),
            Container(
              width: 34,
              height: 1,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFFB6945A), Colors.transparent],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  List<(IconData, String)> get _benefitRows {
    if (_sel == _PwCard.lifetime) {
      return const [
        (Icons.block, 'Remove ads permanently'),
        (Icons.bookmark_border, 'Keep highlights, notes & bookmarks'),
        (Icons.layers_outlined, 'Explore Connection Paths'),
        (Icons.payments_outlined, '5,000 AI credits (~250 AI chats)'),
      ];
    }
    return const [
      (Icons.chat_bubble_outline, 'Ask unlimited Bible questions'),
      (Icons.menu_book_outlined, 'Understand any verse or chapter'),
      (Icons.favorite_border, 'Create personal prayers with AI'),
      (Icons.layers_outlined, 'Read ad-free & follow Connection Paths'),
    ];
  }

  Widget _buildBenefits(bool isTablet) {
    return Column(
      children: [
        for (final row in _benefitRows) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4.5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(row.$1,
                    size: isTablet ? 28 : 25, color: const Color(0xFF6B5A44)),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      row.$2,
                      style: TextStyle(
                        fontSize: isTablet ? 17 : 14,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                        color: const Color(0xFF2E2214),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildConfidence(bool isTablet) {
    if (_sel == _PwCard.lifetime) {
      return _confidenceLine(
        icon: Icons.all_inclusive,
        text: 'One payment, yours forever. No subscription, no recurring fees.',
        isTablet: isTablet,
      );
    }
    if (_dur == _AiDur.oneYear) {
      final save = _yearSavePercent;
      final saveText = save != null
          ? 'That\'s $save% off paying monthly — our most popular plan'
          : 'That\'s 44% off paying monthly — our most popular plan';
      final monthly = _sixMonth?.rawPrice ?? 0;
      final yearly = _oneYear?.rawPrice ?? 0;
      String saveAmount = '\$31.89';
      if (monthly > 0 && yearly > 0) {
        final diff = (monthly * 12) - yearly;
        if (diff > 0) {
          final symbol = (_oneYear?.currencySymbol.isNotEmpty == true)
              ? _oneYear!.currencySymbol
              : '\$';
          saveAmount = '$symbol${diff.toStringAsFixed(2)}';
        }
      }
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _gold, width: 1.5),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFBF1D8), Color(0xFFF6E9C9)],
          ),
          boxShadow: [
            BoxShadow(
              color: _goldDeep.withValues(alpha: 0.2),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          children: [
            Text(
              'You save $saveAmount a year',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: _serif,
                fontWeight: FontWeight.w700,
                fontSize: isTablet ? 17 : 15.5,
                color: const Color(0xFF7A5A1E),
              ),
            ),
            const SizedBox(height: 1),
            Text(
              saveText,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: isTablet ? 12.5 : 11.5,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF5A4A2E),
              ),
            ),
          ],
        ),
      );
    }
    return _confidenceLine(
      icon: Icons.spa_outlined,
      text: 'All AI features included. Flexible — month to month.',
      isTablet: isTablet,
    );
  }

  Widget _confidenceLine({
    required IconData icon,
    required String text,
    required bool isTablet,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 16, color: const Color(0xFF7A9B6A)),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: isTablet ? 13.5 : 12.5,
              fontWeight: FontWeight.w600,
              height: 1.3,
              color: _soft,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildReassure(bool isTablet) {
    final lifetime = _sel == _PwCard.lifetime;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: _paper,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _line),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            lifetime ? Icons.all_inclusive : Icons.notifications_none_rounded,
            size: 16,
            color: _goldDeep,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              lifetime
                  ? 'Instant lifetime access — pay once, keep it forever.'
                  : "We'll remind you before your free trial ends.",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: isTablet ? 13 : 12,
                fontWeight: FontWeight.w700,
                height: 1.25,
                color: const Color(0xFF4F4026),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlanCard({
    required bool selected,
    required bool recommended,
    required String name,
    required String price,
    String? anchor,
    String? badge,
    required VoidCallback onTap,
    required bool isTablet,
  }) {
    // Fixed equal size for all three cards (match 1 Year footprint).
    final cardH = isTablet ? 148.0 : 120.0;

    Widget badgeChip(String label) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          gradient: LinearGradient(
            colors: label.contains('BEST')
                ? const [Color(0xFFEAC877), Color(0xFFA9792B)]
                : const [Color(0xFF9676CF), Color(0xFF6C50A6)],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.32)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: isTablet ? 10 : 9,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.4,
            color: Colors.white,
          ),
        ),
      );
    }

    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          height: cardH,
          width: double.infinity,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              Positioned.fill(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: selected
                          ? _selBorder
                          : (recommended ? const Color(0xFFD9B56A) : _line),
                      width: 1.7,
                    ),
                    gradient: recommended
                        ? LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: selected
                                ? const [Color(0xFFFFFDF6), Color(0xFFFBF2DC)]
                                : const [Color(0xFFFCF4DD), Color(0xFFF7EBCB)],
                          )
                        : null,
                    color:
                        recommended ? null : (selected ? Colors.white : _paper),
                    boxShadow: selected
                        ? [
                            BoxShadow(
                              color: _selBorder.withValues(alpha: 0.35),
                              blurRadius: 22,
                              offset: const Offset(0, 10),
                            ),
                          ]
                        : null,
                  ),
                  child: Column(
                    children: [
                      Text(
                        name,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: _serif,
                          fontWeight: FontWeight.w700,
                          fontSize: isTablet ? 18 : 17,
                          color: _ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 15,
                        child: anchor == null
                            ? const SizedBox.shrink()
                            : Text(
                                anchor,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  height: 1.1,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFA9966F),
                                  decoration: TextDecoration.lineThrough,
                                ),
                              ),
                      ),
                      Text(
                        price,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isTablet ? 13.5 : 12.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF6B5A44),
                        ),
                      ),
                      const Spacer(),
                      Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color:
                                selected ? _selBorder : const Color(0xFFC4B084),
                            width: 2,
                          ),
                        ),
                        child: selected
                            ? Center(
                                child: Container(
                                  width: 10,
                                  height: 10,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF9A5A2A),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
              if (badge != null)
                Positioned(
                  top: -10,
                  child: badgeChip(badge),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(bool isTablet, double w) {
    // When embedded in the tablet scroll, outer padding already applied.
    final hPad = isTablet ? 0.0 : 22.0;
    final save = _yearSavePercent;
    final saveBadge = save != null ? 'SAVE $save%' : 'SAVE 44%';

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.only(top: isTablet ? 4 : 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildPlanCard(
                    selected: _sel == _PwCard.ai && _dur == _AiDur.sixMonth,
                    recommended: false,
                    name: '1 Month',
                    price: '$_monthPrice / mo',
                    onTap: () {
                      setState(() {
                        _sel = _PwCard.ai;
                        _dur = _AiDur.sixMonth;
                      });
                      _trackPlanSelected(_resolvedSixMonth);
                    },
                    isTablet: isTablet,
                  ),
                  const SizedBox(width: 9),
                  _buildPlanCard(
                    selected: _sel == _PwCard.ai && _dur == _AiDur.oneYear,
                    recommended: true,
                    name: '1 Year',
                    price: '$_yearPrice / yr',
                    anchor: _yearAnchor,
                    badge: saveBadge,
                    onTap: () {
                      setState(() {
                        _sel = _PwCard.ai;
                        _dur = _AiDur.oneYear;
                      });
                      _trackPlanSelected(_resolvedOneYear);
                    },
                    isTablet: isTablet,
                  ),
                  const SizedBox(width: 9),
                  _buildPlanCard(
                    selected: _sel == _PwCard.lifetime,
                    recommended: false,
                    name: 'Lifetime',
                    price: '$_lifetimePrice once',
                    badge: 'BEST VALUE',
                    onTap: () {
                      setState(() => _sel = _PwCard.lifetime);
                      _trackPlanSelected(_resolvedLifetime);
                    },
                    isTablet: isTablet,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [_ctaTop, _ctaBot],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: _ctaBot.withValues(alpha: 0.45),
                      blurRadius: 26,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                child: ElevatedButton(
                  onPressed: _canTapPurchase ? _onPrimaryCta : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    elevation: 0,
                    padding: EdgeInsets.symmetric(vertical: isTablet ? 17 : 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    _ctaLabel,
                    style: TextStyle(
                      fontFamily: _serif,
                      fontSize: isTablet ? 19 : 18,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFFFF6EA),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 11),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.lock_outline,
                    size: 15, color: Color(0xFF6B5A44)),
                const SizedBox(width: 7),
                Text(
                  _trustLine,
                  style: TextStyle(
                    fontSize: isTablet ? 12.5 : 11.5,
                    fontWeight: FontWeight.w700,
                    color: _soft,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            GestureDetector(
              onTap: _continueLimited,
              child: Text(
                'Continue Free Version',
                style: TextStyle(
                  fontSize: isTablet ? 14 : 13,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF2E2214),
                  decoration: TextDecoration.underline,
                  decorationColor: const Color(0xFF2E2214),
                ),
              ),
            ),
            const SizedBox(height: 8),
            _buildLegalRow(isTablet: isTablet),
          ],
        ),
      ),
    );
  }

  Widget _buildLegalRow({bool isTablet = false, bool exitOfferCopy = false}) {
    Widget link(String label, VoidCallback onTap) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: isTablet ? 6 : 4,
            vertical: isTablet ? 8 : 6,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: isTablet ? 12 : 11,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF6B5A44),
              decoration: TextDecoration.underline,
              decorationColor: const Color(0xFF6B5A44),
            ),
          ),
        ),
      );
    }

    final restore = exitOfferCopy ? 'Restore' : 'Restore Purchases';
    final terms = exitOfferCopy ? 'Terms of Use' : 'Terms';
    final privacy = exitOfferCopy ? 'Privacy Policy' : 'Privacy';

    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        link(restore, _restorePurchases),
        Text(' · ',
            style: TextStyle(
                fontSize: isTablet ? 12 : 11, color: const Color(0xFF6B5A44))),
        link(
          terms,
          () => _openLegal('https://bibleoffice.com/terms_conditions.html'),
        ),
        Text(' · ',
            style: TextStyle(
                fontSize: isTablet ? 12 : 11, color: const Color(0xFF6B5A44))),
        link(
          privacy,
          () => _openLegal('https://bibleoffice.com/privacy_policy.html'),
        ),
      ],
    );
  }

  Widget _buildExitOffer(bool isTablet) {
    return Positioned.fill(
      child: Material(
        color: _cream.withValues(alpha: 0.98),
        child: SafeArea(
          child: Column(
            children: [
              if (_closeIconVisible)
                Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 16, top: 8),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _onClose,
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Opacity(
                          opacity: 0.55,
                          child: Icon(
                            Icons.close,
                            size: 16,
                            color: Color(0xFF3A2B18),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: isTablet ? 40 : 24),
                  child: Column(
                    children: [
                      const SizedBox(height: 8),
                      Text(
                        '✦ EXCLUSIVE YEARLY OFFER',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                          color: _goldDeep,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text.rich(
                        TextSpan(
                          style: TextStyle(
                            fontFamily: _serif,
                            fontWeight: FontWeight.w700,
                            fontSize: isTablet ? 32 : 28,
                            height: 1.1,
                            color: const Color(0xFF241A0F),
                          ),
                          children: [
                            const TextSpan(text: 'Before you go, '),
                            TextSpan(
                              text: _resolvedExitOfferPercent() > 0
                                  ? 'save ${_resolvedExitOfferPercent()}%'
                                  : 'save',
                              style: const TextStyle(color: Color(0xFF9A5323)),
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 9),
                      Text(
                        'Continue growing in the Word with Premium at a special price.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: isTablet ? 15 : 14,
                          fontWeight: FontWeight.w600,
                          color: _soft,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(18, 22, 18, 16),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: _gold, width: 2),
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFFFFFBF2), Color(0xFFF8EFD6)],
                          ),
                        ),
                        child: Column(
                          children: [
                            Transform.translate(
                              // Sit on the card top border line (was too low).
                              offset: const Offset(0, -36),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 15, vertical: 6),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(20),
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFFB5712E),
                                      Color(0xFFC9A35A)
                                    ],
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Image.asset(
                                      'assets/offer/gift.png',
                                      width: 16,
                                      height: 16,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => const Icon(
                                        Icons.card_giftcard,
                                        size: 16,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      _exitOfferPercentLabel,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Text(
                              _exitOfferHeadline,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: _serif,
                                fontWeight: FontWeight.w700,
                                fontSize: isTablet ? 22 : 20,
                                color: const Color(0xFF241A0F),
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (_exitOfferOriginalPrice.isNotEmpty &&
                                _exitOfferOriginalPrice !=
                                    _exitOfferDisplayPrice)
                              Text.rich(
                                TextSpan(
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF8A7550),
                                  ),
                                  children: [
                                    const TextSpan(text: 'Regularly '),
                                    TextSpan(
                                      text: _exitOfferOriginalPrice,
                                      style: const TextStyle(
                                        color: Color(0xFF8A7550),
                                        decoration: TextDecoration.lineThrough,
                                        // Explicit color — dark theme otherwise
                                        // paints a near-invisible strike.
                                        decorationColor: Color(0xFF5C4033),
                                        decorationThickness: 2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (_exitOfferOriginalPrice.isNotEmpty &&
                                _exitOfferOriginalPrice !=
                                    _exitOfferDisplayPrice)
                              const SizedBox(height: 4),
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: _exitOfferDisplayPrice,
                                    style: TextStyle(
                                      fontFamily: _serif,
                                      fontSize: 30,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF9A5323),
                                    ),
                                  ),
                                  const TextSpan(
                                    text: ' / first year',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF6B5A44),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            Container(
                              height: 1,
                              margin: const EdgeInsets.symmetric(horizontal: 8),
                              color: const Color(0xFFE2D2B2),
                            ),
                            const SizedBox(height: 12),
                            // One centered block so all checkmarks share one left edge.
                            const Center(
                              child: IntrinsicWidth(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _ExitFeatureRow(
                                      'Unlimited AI conversations',
                                    ),
                                    SizedBox(height: 8),
                                    _ExitFeatureRow('Ad-free Bible reading'),
                                    SizedBox(height: 8),
                                    _ExitFeatureRow(
                                      'Premium features included',
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                    isTablet ? 40 : 24, 0, isTablet ? 40 : 24, 16),
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [_ctaTop, _ctaBot],
                          ),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: ElevatedButton(
                          onPressed: _claimExitGift,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: Text(
                            _exitOfferCtaLabel,
                            style: const TextStyle(
                              fontFamily: _serif,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFFFF6EA),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 9),
                    Text(
                      _exitOfferOriginalPrice.isNotEmpty
                          ? 'Then $_exitOfferOriginalPrice/year. Auto-renews until canceled.'
                          : 'Auto-renews until canceled.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF7A6A4E),
                      ),
                    ),
                    const SizedBox(height: 11),
                    GestureDetector(
                      onTap: () async {
                        // Leave exit offer → Reading (Home), not back to main paywall.
                        await _navigateAwayFromPaywall();
                      },
                      child: const Text(
                        'Continue with Free Version',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF6B5A44),
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildLegalRow(isTablet: isTablet, exitOfferCopy: true),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExitFeatureRow extends StatelessWidget {
  const _ExitFeatureRow(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 20,
          height: 20,
          decoration: const BoxDecoration(
            color: Color(0xFF5F7A52),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.check, size: 13, color: Colors.white),
        ),
        const SizedBox(width: 10),
        Text(
          label,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Color(0xFF2E2214),
          ),
        ),
      ],
    );
  }
}

class _RadioDot extends StatelessWidget {
  const _RadioDot({required this.selected, required this.color});

  final bool selected;

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? color : Colors.transparent,
        border: Border.all(
          color: selected ? color : const Color(0xFFCDBF9F),
          width: 2,
        ),
      ),
      child: selected
          ? const Text(
              '✓',
              style: TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                height: 1,
              ),
            )
          : null,
    );
  }
}

class _SaveFiftyBadge extends StatefulWidget {
  const _SaveFiftyBadge({required this.isTablet, required this.percent});

  final bool isTablet;
  final int percent;

  @override
  State<_SaveFiftyBadge> createState() => _SaveFiftyBadgeState();
}

class _SaveFiftyBadgeState extends State<_SaveFiftyBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _scale = Tween<double>(begin: 1, end: 1.08).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = widget.isTablet;
    return ScaleTransition(
      scale: _scale,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: isTablet ? 12 : 10,
          vertical: isTablet ? 7 : 6,
        ),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFFFFB703), Color(0xFFFF5A1F)],
          ),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFFF6A00).withValues(alpha: 0.35),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          'Save ${widget.percent}%',
          style: TextStyle(
            fontSize: isTablet ? 13 : 12,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _DurChip extends StatelessWidget {
  const _DurChip({
    required this.selected,
    required this.label,
    required this.price,
    required this.caption,
    required this.onTap,
    required this.captionColor,
  });

  final bool selected;

  final String label;

  final String price;

  final String caption;

  final Color captionColor;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isTablet = MediaQuery.sizeOf(context).width > 600;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(
          isTablet ? 14 : 12,
          isTablet ? 18 : 16,
          isTablet ? 12 : 10,
          isTablet ? 18 : 16,
        ),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFF4F0FF) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? const Color(0xFF6D4AFF) : const Color(0xFFE6E1F2),
            width: selected ? 1.6 : 1.2,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: selected
                  ? Container(
                      width: isTablet ? 24 : 22,
                      height: isTablet ? 24 : 22,
                      decoration: const BoxDecoration(
                        color: Color(0xFF5B3FBF),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.check,
                        color: Colors.white,
                        size: isTablet ? 16 : 14,
                      ),
                    )
                  : Container(
                      width: isTablet ? 24 : 22,
                      height: isTablet ? 24 : 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFFD5D3DE),
                          width: 1.6,
                        ),
                      ),
                    ),
            ),
            SizedBox(width: isTablet ? 10 : 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: isTablet ? 16 : 15,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF1B1440),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    price,
                    style: TextStyle(
                      fontSize: isTablet ? 22 : 20,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                      color: const Color(0xFF1B1440),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    caption,
                    style: TextStyle(
                      fontSize: isTablet ? 12 : 11,
                      fontWeight: FontWeight.w500,
                      color: captionColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BestValueCardShine extends StatefulWidget {
  const _BestValueCardShine();

  @override
  State<_BestValueCardShine> createState() => _BestValueCardShineState();
}

class _BestValueCardShineState extends State<_BestValueCardShine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(
          ((_controller.value - 0.12) / 0.38).clamp(0.0, 1.0),
        );
        return Align(
          alignment: Alignment(-1.4 + (t * 2.8), 0),
          child: Transform.rotate(
            angle: -0.55,
            child: Container(
              width: 56,
              height: 220,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    Colors.white.withValues(alpha: 0),
                    Colors.white.withValues(alpha: 0.34),
                    Colors.white.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Exit Claim invisible host: no modal barrier so Apple cancel-without-event
/// cannot freeze the Exit sheet. Buy / apply logic stays in [SubscriptionScreen].
class _ExitInvisiblePurchaseRoute extends PageRouteBuilder<bool> {
  _ExitInvisiblePurchaseRoute({required Widget child})
      : super(
          opaque: false,
          barrierDismissible: false,
          barrierColor: Colors.transparent,
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (context, animation, secondaryAnimation) =>
              IgnorePointer(child: child),
        );

  @override
  Widget buildModalBarrier() => const SizedBox.shrink();
}
