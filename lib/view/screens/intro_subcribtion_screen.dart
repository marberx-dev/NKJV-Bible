import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:biblebookapp/services/trial_reminder_ux.dart';
import 'package:biblebookapp/Model/product_details_model.dart' as m;
import 'package:biblebookapp/constant/app_api_constant.dart';
import 'package:biblebookapp/controller/api_service.dart';
import 'package:biblebookapp/controller/dashboard_controller.dart';
import 'package:biblebookapp/utils/debugprint.dart';
import 'package:biblebookapp/view/constants/colors.dart';
import 'package:biblebookapp/view/constants/constant.dart';
import 'package:biblebookapp/view/constants/images.dart';
import 'package:biblebookapp/services/analytics/analytics_service.dart';
import 'package:biblebookapp/services/analytics/mixpanel_analytics_service.dart';
import 'package:biblebookapp/services/analytics/mixpanel_event_names.dart';
import 'package:biblebookapp/services/paywall_money.dart';
import 'package:biblebookapp/services/paywall_preload_service.dart';
import 'package:biblebookapp/services/wallet_service.dart';
import 'package:biblebookapp/view/screens/dashboard/constants.dart';
import 'package:biblebookapp/view/widget/exit_offer_popup.dart';
import 'package:biblebookapp/view/constants/share_preferences.dart';
import 'package:biblebookapp/streak_flow/streak_flow_screens.dart';
import 'package:biblebookapp/view/screens/dashboard/home_screen.dart';
import 'package:biblebookapp/view/screens/paywall_navigation.dart';
import 'package:biblebookapp/view/screens/dashboard/remove_add-screen.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:internet_connection_checker_plus/internet_connection_checker_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:get/get.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../Model/get_audio_model.dart';
import '../../core/notifiers/download.notifier.dart';

// final List<PurchaseDetails> _purchases = [];

/// Route for the invisible purchase host. While a buy is in progress it
/// blocks taps like a modal barrier. Once Apple's sheet has closed without a
/// purchase stream event it lets taps through, so the paywall underneath is
/// usable again while the host still waits for a late StoreKit reply.
class InvisiblePurchaseHostRoute extends PageRouteBuilder<bool> {
  InvisiblePurchaseHostRoute({required Widget child})
      : super(
          opaque: false,
          barrierDismissible: false,
          barrierColor: Colors.transparent,
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (context, animation, secondaryAnimation) =>
              ValueListenableBuilder<bool>(
            valueListenable: _SubscriptionScreenState._buyHostTapThrough,
            child: child,
            // Same widget tree in both modes, so the host's State (and its
            // running buy) is never recreated when the mode flips.
            builder: (context, tapThrough, host) => AbsorbPointer(
              absorbing: !tapThrough,
              child: IgnorePointer(
                ignoring: tapThrough,
                child: SizedBox.expand(child: host),
              ),
            ),
          ),
        );

  @override
  Widget buildModalBarrier() => const SizedBox.shrink();
}

class SubscriptionScreen extends StatefulWidget {
  final String sixMonthPlan;
  final String oneYearPlan;
  final String lifeTimePlan;
  final String checkad;
  final bool fromHomeExitOffer;

  /// When set after products load, selects 0=six month, 1=one year, 2=lifetime.
  /// Used by milestone Lifetime flows only; default keeps existing behavior.
  final int? initialSelectedPlanIndex;

  /// When true, triggers the same existing purchase flow automatically
  /// after products are ready (used by milestone screens).
  final bool autoStartSelectedPlanPurchase;

  /// When true, runs the existing Restore path (loader + toast) on open.
  final bool autoStartRestore;

  /// Transparent host: runs IAP (e.g. milestone Unlock) without showing paywall UI.
  final bool invisiblePurchaseHost;

  /// Invisible-host only: buy this exact StoreKit product id once (e.g. exit offer).
  /// Null keeps all existing auto-start / plan-slot purchase paths unchanged.
  final String? autoStartProductId;

  /// One-time plan layout (6 Months, 1 Year, Lifetime).
  /// Used on onboarding and on the matching in-app paywall.
  /// Does not show the exit offer by itself.
  final bool showOnboardingLifetimeExit;

  /// Onboarding only. First close shows the Lifetime exit once.
  /// In-app paywall leaves this false.
  final bool showExitOnClose;

  /// `study` or `all` — exit subtitle only.
  final String? onboardingIntent;

  const SubscriptionScreen({
    super.key,
    required this.sixMonthPlan,
    required this.oneYearPlan,
    required this.lifeTimePlan,
    required this.checkad,
    this.fromHomeExitOffer = false,
    this.initialSelectedPlanIndex,
    this.autoStartSelectedPlanPurchase = false,
    this.autoStartRestore = false,
    this.invisiblePurchaseHost = false,
    this.autoStartProductId,
    this.showOnboardingLifetimeExit = false,
    this.showExitOnClose = false,
    this.onboardingIntent,
  });

  /// iOS-style slide used for paywall push/pop so back matches forward.
  static const Transition paywallRouteTransition = Transition.cupertino;
  static const Duration paywallRouteDuration = Duration(milliseconds: 350);

  /// Additive: dashboard IAP flag (`is_subscription_enabled` → prefs/controller).
  /// Defaults to enabled when unset so first-launch before API is unchanged.
  static Future<bool> isDashboardIapEnabled() async {
    bool? fromController;
    if (Get.isRegistered<DashBoardController>()) {
      fromController = Get.find<DashBoardController>().isSubscriptionEnabled;
    }
    final fromPrefs =
        await SharPreferences.getBoolean('isSubscriptionEnabled');
    if (fromController == false || fromPrefs == false) return false;
    return true;
  }

  /// Opens paywall on top of the current screen with a smooth slide transition.
  static Future<T?> openPaywallStacked<T>({
    required String sixMonthPlan,
    required String oneYearPlan,
    required String lifeTimePlan,
    required String checkad,
    bool fromHomeExitOffer = false,
  }) async {
    if (!await isDashboardIapEnabled()) {
      debugPrint(
          'SubscriptionScreen: dashboard IAP disabled — skip openPaywallStacked');
      return null;
    }
    if (BibleInfo.isProPaywall && await BibleInfo.hasActivePremiumPlan()) {
      return null;
    }
    return PaywallNavigation.openStacked<T>(
      sixMonthPlan: sixMonthPlan,
      oneYearPlan: oneYearPlan,
      lifeTimePlan: lifeTimePlan,
      checkad: checkad,
      fromHomeExitOffer: fromHomeExitOffer,
    );
  }

  /// Analytics + first-seen prefs for visible paywall (single or multi UI).
  static Future<void> trackAndMarkVisiblePaywallOpen() async {
    AnalyticsService.trackPaywallScreen();
    final hasShownPaywall =
        await SharPreferences.getBoolean('has_shown_paywall_first_time') ??
            false;
    if (!hasShownPaywall) {
      await SharPreferences.setBoolean('has_shown_paywall_first_time', true);
      await SharPreferences.setBoolean('is_first_time_paywall_cancel', true);
    }
    final firstSeen =
        await SharPreferences.getString('paywall_first_seen_date');
    if (firstSeen == null || firstSeen.isEmpty) {
      await SharPreferences.setString(
          'paywall_first_seen_date', DateTime.now().toIso8601String());
    }
  }

  /// Navigate to paywall from home (direct, no exit offer).
  static Future<void> navigateToPaywallFromHome(BuildContext context) async {
    if (!await isDashboardIapEnabled()) {
      debugPrint(
          'SubscriptionScreen: dashboard IAP disabled — skip navigateToPaywallFromHome');
      return;
    }
    final sixMonthPlan = AppApiConstant.resolveSubscriptionProductId(
      await SharPreferences.getString('sixMonthPlan'),
      BibleInfo.sixMonthPlanid,
    );
    final oneYearPlan = AppApiConstant.resolveSubscriptionProductId(
      await SharPreferences.getString('oneYearPlan'),
      BibleInfo.oneYearPlanid,
    );
    final lifeTimePlan = AppApiConstant.resolveSubscriptionProductId(
      await SharPreferences.getString('lifeTimePlan'),
      BibleInfo.lifeTimePlanid,
    );
    await openPaywallStacked(
      sixMonthPlan: sixMonthPlan,
      oneYearPlan: oneYearPlan,
      lifeTimePlan: lifeTimePlan,
      checkad: 'home',
    );
  }

  /// Public entry point to show the exit offer from Home.
  /// Forwards to the state helper while keeping existing logic intact.
  static Future<void> showExitOfferFromHomeScreen(
      BuildContext context, DashBoardController controller) {
    return _SubscriptionScreenState.showExitOfferFromHomeScreen(
        context, controller);
  }

  /// Push an invisible buy host on a tap-through route.
  /// Returns null without pushing when another buy is still in progress
  /// (double tap). A host whose Apple sheet was closed without a purchase is
  /// released first, so the new plan can start.
  static Future<bool?> pushInvisibleBuyHost(
      BuildContext context, SubscriptionScreen host) {
    if (!_SubscriptionScreenState._makeRoomForNewBuyHost()) {
      return Future<bool?>.value(null);
    }
    // The new buy blocks taps again until its own sheet is closed.
    _SubscriptionScreenState._buyHostTapThrough.value = false;
    return Navigator.of(context)
        .push<bool>(InvisiblePurchaseHostRoute(child: host));
  }

  /// True while a buy host is only waiting after a closed Apple sheet, so the
  /// paywall under it is usable again. Paywalls with their own busy state
  /// listen to this to re-enable their buttons.
  static ValueListenable<bool> get buyHostWaitingAfterClosedSheet =>
      _SubscriptionScreenState._buyHostTapThrough;

  /// Close a buy host that is only waiting after a closed Apple sheet.
  /// Paywalls call this before they pop themselves, so the pop does not land
  /// on the invisible host. Does nothing while a buy is still in progress.
  /// Returns true when a host was released (the exit pop-up uses the result).
  static bool releaseAbandonedBuyHost() {
    return _SubscriptionScreenState._releaseAbandonedBuyHost();
  }

  /// Card 2245: goes up by one each time an exit-offer yearly buy has been
  /// granted. The paywall listens to it, so it can leave for the reading
  /// screen even when the buy host that would normally tell it has already
  /// closed (slow App Store answer).
  static final ValueNotifier<int> exitOfferBuyGranted = ValueNotifier<int>(0);

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen>
    with WidgetsBindingObserver {
  bool isPurchaseLoading = false;
//  bool isRestoreLoading = false;
  bool userTap = false;
  int selectedindex = 0;
  List<ProductDetails> _products = [];
  ProductDetails? _exitOfferProduct; // Store exit offer product for purchase
  bool _isExitOfferShowing =
      false; // Track if exit offer is currently being shown
  bool _lifetimeExitVisible = false;
  bool _lifetimeExitShown = false;
  bool _shouldShowRestoreDialog =
      false; // Track if restore dialog should be shown
  String? _pendingRestoreProductId; // Store product ID for pending restore
  /// Product the user just tapped to Buy. Used so a Buy-time StoreKit
  /// "restored" event applies only that plan — not leftover products.
  String? _pendingBuyProductId;
  bool _buyDaysApplied = false;
  bool _buySheetStarted = false;
  bool _purchaseSuccessTracked = false;
  Timer? _loadingTimeoutTimer; // Timer for 6-second loading timeout
  /// Hides Processing shortly after the app returns from a closed Apple sheet.
  Timer? _abandonLoaderTimer;
  /// Apple's sheet closed (or never showed) and no purchase event has arrived.
  bool _buyAbandoned = false;
  /// This host was closed to make room for another buy or a paywall close.
  bool _releasedAsAbandoned = false;
  /// This host's route has been popped. It may stay mounted for a moment.
  bool _hostPopped = false;
  /// Retries the host pop while another route sits above it.
  Timer? _deferredPopTimer;
  /// A buy was sent to the store from this screen.
  bool _buyRequested = false;
  /// The store answered that buy (bought, cancelled or failed).
  bool _buyResultSeen = false;
  /// Screens that closed while the store had not answered their buy yet.
  /// Their purchase listener stays on for a short time to catch a late reply.
  static final Set<_SubscriptionScreenState> _lingeringListeners =
      <_SubscriptionScreenState>{};
  Timer? _lingerTimer;

  void _stopPurchaseListener() {
    _lingerTimer?.cancel();
    _lingeringListeners.remove(this);
    _subscription?.cancel();
    _subscription = null;
  }

  /// A new buy for [productId] is starting. Any closed screen still waiting
  /// on the same product stops listening, so one purchase is handled once.
  static void _stopLingeringListenersFor(String productId) {
    for (final host in _lingeringListeners.toList()) {
      if (host._isPendingBuyProduct(productId)) host._stopPurchaseListener();
    }
  }
  /// The invisible host that is currently running a buy, if any.
  static _SubscriptionScreenState? _liveBuyHost;
  /// True while [_liveBuyHost] is only waiting after a closed Apple sheet.
  /// [InvisiblePurchaseHostRoute] lets taps reach the paywall while it is set.
  static final ValueNotifier<bool> _buyHostTapThrough =
      ValueNotifier<bool>(false);

  void _markBuyAbandoned() {
    _buyAbandoned = true;
    if (identical(_liveBuyHost, this)) _buyHostTapThrough.value = true;
  }

  /// A purchase is being applied: block taps until the hand-off to Home.
  void _markBuyApplying() {
    if (identical(_liveBuyHost, this)) _buyHostTapThrough.value = false;
  }

  bool get _isInvisibleBuyHost =>
      widget.invisiblePurchaseHost &&
      (widget.autoStartSelectedPlanPurchase ||
          (widget.autoStartProductId ?? '').trim().isNotEmpty);

  /// Pops [_liveBuyHost] if it is only waiting after a closed Apple sheet.
  /// Returns true when a host was released.
  static bool _releaseAbandonedBuyHost() {
    final live = _liveBuyHost;
    if (live == null || !live.mounted) {
      _liveBuyHost = null;
      return false;
    }
    if (live._buyDaysApplied || !live._buyAbandoned) return false;
    // Only when the host is the top route, so the pop cannot hit a dialog.
    final route = ModalRoute.of(live.context);
    if (route == null || !route.isCurrent) return false;
    live._releasedAsAbandoned = true;
    live._clearAbandonedBuyUi(forceReleaseHost: true);
    _liveBuyHost = null;
    _buyHostTapThrough.value = false;
    return true;
  }

  /// False when a buy is still in progress and a new one must not start.
  static bool _makeRoomForNewBuyHost() {
    final live = _liveBuyHost;
    if (live == null || !live.mounted) {
      _liveBuyHost = null;
      return true;
    }
    return _releaseAbandonedBuyHost();
  }
  bool _autoPurchaseTriggered = false;
  bool _autoRestoreTriggered = false;
  Set<String> _lastQueriedProductIds = {};
  Set<String> _lastStoreNotFoundIds = {};
  /// Additive: highest restore tier applied in the current Restore session
  /// (3=lifetime, 2=1Y/2Y, 1=6M). Prevents last-write-wins downgrades.
  int _highestRestoredTierApplied = 0;
  /// Additive: most recent restore transaction chosen in this Restore session.
  DateTime? _bestRestoreTransactionAt;
  String? _bestRestoreProductId;
  /// Additive: while true, StoreKit restored products are collected and applied once.
  bool _restoreCollecting = false;
  final List<Map<String, String>> _restoreCollectedProducts = [];
  /// Additive: when applying the one chosen Restore product, ignore prior stored
  /// plan tier (e.g. stale platinum) so the collected best can overwrite it.
  bool _forceApplyCollectedRestoreBest = false;

  /// Bundle prefix shared by 6M/1Y plans (e.g. com.balaklrapps.bibliasagradacatolica).
  String get _planBundlePrefix {
    for (final planId in [_resolvedSixMonthPlanId, _resolvedOneYearPlanId]) {
      final dotIndex = planId.lastIndexOf('.');
      if (dotIndex > 0) {
        return planId.substring(0, dotIndex);
      }
    }
    return BibleInfo.ios_Bundle_Id;
  }

  /// 2Y ID uses the same bundle prefix as 6M/1Y (not a hardcoded Geneva id).
  String get _twoYearPlanId => '$_planBundlePrefix.twoyearadsfree';

  String get _resolvedSixMonthPlanId => AppApiConstant.resolveSubscriptionProductId(
        widget.sixMonthPlan,
        BibleInfo.sixMonthPlanid,
      );

  String get _resolvedOneYearPlanId => AppApiConstant.resolveSubscriptionProductId(
        widget.oneYearPlan,
        BibleInfo.oneYearPlanid,
      );

  String get _resolvedLifeTimePlanId => AppApiConstant.resolveSubscriptionProductId(
        widget.lifeTimePlan,
        BibleInfo.lifeTimePlanid,
      );

  List<String> get _expectedPaywallPlanIds => [
        _resolvedSixMonthPlanId,
        _resolvedOneYearPlanId,
        _resolvedLifeTimePlanId,
      ];

  Set<String> get _paywallQueryProductIds =>
      AppApiConstant.paywallStoreQueryIds(
        sixMonthPlan: _resolvedSixMonthPlanId,
        oneYearPlan: _resolvedOneYearPlanId,
        twoYearPlan: _twoYearPlanId,
        lifeTimePlan: _resolvedLifeTimePlanId,
      );

  bool _isPaywallProductForThisApp(String productId) =>
      productId.startsWith('$_planBundlePrefix.');

  bool _cacheHasPaywallSlot(Iterable<String> productIds, String slot) =>
      productIds.any((id) => id.contains(slot));

  bool _isSixMonthProductId(String productId) {
    // AR 1 Month uses the 6M paywall slot ID (onemonthauto) — do not treat it as 6M.
    if (BibleInfo.isArOneMonthProductId(productId)) return false;
    if (BibleInfo.isArSixMonthProductId(productId)) return true;
    return productId == _resolvedSixMonthPlanId ||
        productId == widget.sixMonthPlan ||
        (productId.contains('sixmonth') &&
            _isPaywallProductForThisApp(productId));
  }

  bool _isOneYearProductId(String productId) {
    // Exit yearly contains "oneyear" but is not a free-trial 1Y SKU.
    if (BibleInfo.isExitOfferYearlyProductId(productId)) return false;
    return productId == _resolvedOneYearPlanId ||
        productId == widget.oneYearPlan ||
        (productId.contains('oneyear') &&
            _isPaywallProductForThisApp(productId));
  }

  bool _isTwoYearProductId(String productId) =>
      productId == _twoYearPlanId ||
      productId == '$_planBundlePrefix.twoyearadfree' ||
      (productId.contains('twoyear') && _isPaywallProductForThisApp(productId));

  bool _isLifetimeProductId(String productId) =>
      productId == _resolvedLifeTimePlanId ||
      productId == widget.lifeTimePlan ||
      (productId.contains('lifetime') && _isPaywallProductForThisApp(productId));

  /// Additive: restore plan rank so a later 6M restore cannot overwrite Lifetime/1Y.
  /// Higher = better. Unknown products = 0 (do not block existing branches).
  int _restoreProductTier(String productId) {
    final id = productId.toString();
    final isExitOfferLifetime =
        id.toLowerCase().contains('lifetime.exitoffer') ||
            id.toLowerCase().contains('exitoffer');
    if (_isLifetimeProductId(id) || isExitOfferLifetime) return 3;
    if (_isTwoYearProductId(id) ||
        _isOneYearProductId(id) ||
        BibleInfo.isExitOfferYearlyProductId(id)) {
      return 2;
    }
    if (BibleInfo.isArOneMonthProductId(id) || _isSixMonthProductId(id)) {
      return 1;
    }
    return 0;
  }

  int _storedSubscriptionPlanTier(String? plan) {
    switch ((plan ?? '').toLowerCase()) {
      case 'platinum':
        return 3;
      case 'gold':
        return 2;
      case 'silver':
        return 1;
      default:
        return 0;
    }
  }

  /// Additive: StoreKit `transactionDate` is often epoch ms/seconds, not ISO-8601.
  /// Without this, all dates look "missing" and Lifetime wins by tier alone.
  DateTime? _parseRestoreTransactionDate(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final iso = DateTime.tryParse(trimmed);
    if (iso != null) return iso;

    final numeric = int.tryParse(trimmed);
    if (numeric == null) return null;
    // Milliseconds since epoch (typical StoreKit / IAP plugin value).
    if (numeric > 1000000000000) {
      return DateTime.fromMillisecondsSinceEpoch(numeric);
    }
    // Seconds since epoch.
    if (numeric > 1000000000) {
      return DateTime.fromMillisecondsSinceEpoch(numeric * 1000);
    }
    return null;
  }

  /// Additive: true when applying [productId] would downgrade an already-restored higher plan.
  /// Also prefers a newer transaction over an older higher-tier one (e.g. old Lifetime
  /// must not replace a newer 6M/1Y purchase after reinstall Restore).
  Future<bool> _shouldSkipRestoreDowngrade(
    String productId,
    DownloadProvider? downloadProvider, {
    String? transactionDate,
  }) async {
    // Additive: single best product from Restore collection must apply even if
    // prefs still hold a stale higher plan from a previous bad restore.
    if (_forceApplyCollectedRestoreBest) return false;

    final incomingTier = _restoreProductTier(productId);
    if (incomingTier <= 0) return false;

    final incomingDate = _parseRestoreTransactionDate(transactionDate);
    // Additive: a dated restore always beats an undated prior claim (epoch dates
    // used to fail ISO parse, so Lifetime claimed with null date first).
    if (incomingDate != null && _bestRestoreTransactionAt == null) {
      return false;
    }
    if (incomingDate != null && _bestRestoreTransactionAt != null) {
      if (incomingDate.isBefore(_bestRestoreTransactionAt!)) {
        debugPrint(
          'Restore: skip older transaction $productId '
          '($incomingDate < $_bestRestoreTransactionAt)',
        );
        return true;
      }
      if (incomingDate.isAfter(_bestRestoreTransactionAt!)) {
        // Newer purchase/restore wins even if tier is lower.
        return false;
      }
    }

    // Additive: undated Lifetime/exit-offer must not overwrite a dated 6M/1Y.
    if (incomingDate == null &&
        _bestRestoreTransactionAt != null &&
        incomingTier >= 3 &&
        _highestRestoredTierApplied > 0 &&
        _highestRestoredTierApplied < 3) {
      debugPrint(
        'Restore: skip undated lifetime/exit over dated lower plan $productId',
      );
      return true;
    }

    int currentTier = _highestRestoredTierApplied;
    if (downloadProvider != null) {
      final currentPlan = await downloadProvider.getSubscriptionPlan();
      final storedTier = _storedSubscriptionPlanTier(currentPlan);
      if (storedTier > currentTier) currentTier = storedTier;
    }
    if (incomingTier < currentTier) {
      debugPrint(
        'Restore: skip downgrade $productId (tier $incomingTier) '
        '< existing tier $currentTier',
      );
      return true;
    }
    return false;
  }

  void _claimRestoreCandidate(String productId, {String? transactionDate}) {
    final tier = _restoreProductTier(productId);
    if (tier <= 0) return;
    final incomingDate = _parseRestoreTransactionDate(transactionDate);

    if (_bestRestoreProductId == null) {
      _bestRestoreProductId = productId;
      _highestRestoredTierApplied = tier;
      _bestRestoreTransactionAt = incomingDate;
      return;
    }

    // Dated candidate replaces an undated prior claim.
    if (incomingDate != null && _bestRestoreTransactionAt == null) {
      _bestRestoreProductId = productId;
      _highestRestoredTierApplied = tier;
      _bestRestoreTransactionAt = incomingDate;
      return;
    }

    if (incomingDate != null && _bestRestoreTransactionAt != null) {
      if (incomingDate.isAfter(_bestRestoreTransactionAt!)) {
        _bestRestoreProductId = productId;
        _highestRestoredTierApplied = tier;
        _bestRestoreTransactionAt = incomingDate;
        return;
      }
      if (incomingDate.isBefore(_bestRestoreTransactionAt!)) {
        return;
      }
    }

    // Do not let undated higher tier replace a dated lower-tier claim.
    if (incomingDate == null &&
        _bestRestoreTransactionAt != null &&
        tier > _highestRestoredTierApplied) {
      return;
    }

    if (tier > _highestRestoredTierApplied) {
      _bestRestoreProductId = productId;
      _highestRestoredTierApplied = tier;
      _bestRestoreTransactionAt = incomingDate ?? _bestRestoreTransactionAt;
    }
  }

  void _resetRestoreSessionSelection() {
    _highestRestoredTierApplied = 0;
    _bestRestoreTransactionAt = null;
    _bestRestoreProductId = null;
  }

  void _beginRestoreCollection() {
    _resetRestoreSessionSelection();
    _restoreCollectedProducts.clear();
    _restoreCollecting = true;
  }

  void _queueRestoreProduct(String productId, String date) {
    if (_restoreProductTier(productId) <= 0) return;
    _restoreCollectedProducts.add({
      'id': productId,
      'date': date,
    });
    debugPrint(
      'Restore collect: $productId date=$date '
      'parsed=${_parseRestoreTransactionDate(date)}',
    );
  }

  static const MethodChannel _iapMemoryChannel =
      MethodChannel('com.biblebookapp/iap_memory');
  static const String _lastIapProductPrefKey = 'last_iap_product_id';
  static const String _lastIapExpiryPrefKey = 'last_iap_expires_at';

  /// Additive: remember the plan the user last bought/applied. Keychain keeps
  /// it across delete+reinstall so Restore matches that plan (not highest tier).
  DateTime? _expiryForRememberedProduct(
    String productId, {
    DateTime? purchasedAt,
  }) {
    if (_restoreProductTier(productId) >= 3) return null;
    final start = purchasedAt ?? DateTime.now();
    if (_isTwoYearProductId(productId)) {
      return DateTime(start.year + 2, start.month, start.day);
    }
    if (_isOneYearProductId(productId)) {
      return DateTime(start.year + 1, start.month, start.day);
    }
    if (BibleInfo.isArOneMonthProductId(productId)) {
      return start.add(const Duration(days: 30));
    }
    if (_isSixMonthProductId(productId)) {
      return DateTime(start.year, start.month + 6, start.day);
    }
    return DateTime(start.year + 1, start.month, start.day);
  }

  Future<bool> _isRememberedPlanExpired(String productId) async {
    if (_restoreProductTier(productId) >= 3) return false;
    final raw = await SharPreferences.getString(_lastIapExpiryPrefKey);
    if (raw != null && raw.trim().isNotEmpty) {
      if (raw.trim().toLowerCase() == 'lifetime') return false;
      final at = DateTime.tryParse(raw.trim());
      if (at != null) return !at.isAfter(DateTime.now());
    }
    DateTime? purchasedAt;
    for (final item in _restoreCollectedProducts) {
      final id = item['id'] ?? '';
      if (!_isSameLastBuyPlan(productId, id) && id != productId) continue;
      purchasedAt = _parseRestoreTransactionDate(item['date'] ?? '');
      if (purchasedAt != null) break;
    }
    final expiry = _expiryForRememberedProduct(
      productId,
      purchasedAt: purchasedAt,
    );
    if (expiry == null) return false;
    if (purchasedAt == null && raw == null) return false;
    return !expiry.isAfter(DateTime.now());
  }

  Future<void> _rememberLastIapProduct(String productId) async {
    if (productId.isEmpty || _restoreProductTier(productId) <= 0) return;
    await SharPreferences.setString(_lastIapProductPrefKey, productId);
    final expiry = _expiryForRememberedProduct(productId);
    if (_restoreProductTier(productId) >= 3) {
      await SharPreferences.setString(_lastIapExpiryPrefKey, 'lifetime');
    } else if (expiry != null) {
      await SharPreferences.setString(
        _lastIapExpiryPrefKey,
        expiry.toIso8601String(),
      );
    }
    if (!Platform.isIOS) return;
    try {
      await _iapMemoryChannel.invokeMethod('setLastIapProduct', {
        'productId': productId,
      });
    } catch (e) {
      debugPrint('iap_memory set failed: $e');
    }
  }

  Future<String?> _readLastIapProduct() async {
    final local = await SharPreferences.getString(_lastIapProductPrefKey);
    if (local != null && local.trim().isNotEmpty) return local.trim();
    if (!Platform.isIOS) return null;
    try {
      final remote =
          await _iapMemoryChannel.invokeMethod<String>('getLastIapProduct');
      if (remote != null && remote.trim().isNotEmpty) {
        await SharPreferences.setString(_lastIapProductPrefKey, remote.trim());
        return remote.trim();
      }
    } catch (e) {
      debugPrint('iap_memory get failed: $e');
    }
    return null;
  }

  /// Additive: among a pool, newest transaction wins; same date → higher tier.
  Map<String, String>? _pickNewestThenHighestTier(
    List<Map<String, String>> items,
  ) {
    Map<String, String>? best;
    DateTime? bestDate;
    var bestTier = -1;

    for (final item in items) {
      final productId = item['id'] ?? '';
      final dateRaw = item['date'] ?? '';
      final tier = _restoreProductTier(productId);
      if (tier <= 0) continue;
      final date = _parseRestoreTransactionDate(dateRaw);

      if (best == null) {
        best = item;
        bestDate = date;
        bestTier = tier;
        continue;
      }

      if (date != null && bestDate == null) {
        best = item;
        bestDate = date;
        bestTier = tier;
        continue;
      }
      if (date == null && bestDate != null) continue;
      if (date != null && bestDate != null) {
        if (date.isAfter(bestDate)) {
          best = item;
          bestDate = date;
          bestTier = tier;
          continue;
        }
        if (date.isBefore(bestDate)) continue;
      }

      if (tier > bestTier) {
        best = item;
        bestDate = date ?? bestDate;
        bestTier = tier;
      }
    }
    return best;
  }

  /// Additive: prefer last bought product (Keychain/prefs); else newest timed;
  /// Lifetime only when no timed plan was restored. Purchase apply unchanged.
  Future<Map<String, String>?> _pickBestCollectedRestoreProduct() async {
    final timed = <Map<String, String>>[];
    final lifetimeOnly = <Map<String, String>>[];
    final byId = <String, Map<String, String>>{};

    for (final item in _restoreCollectedProducts) {
      final productId = item['id'] ?? '';
      final tier = _restoreProductTier(productId);
      if (tier <= 0) continue;
      byId[productId] = item;
      if (tier >= 3) {
        lifetimeOnly.add(item);
      } else {
        timed.add(item);
      }
    }

    // Keep 6-month receipts (old sixmonthadsfree and arsixm) so Restore
    // can apply them. Newest dated purchase still wins.
    final timedForPick = timed;

    final remembered = await _readLastIapProduct();
    final rememberedTier =
        remembered != null ? _restoreProductTier(remembered) : 0;
    // Additive: Restore applies last purchase only. A later 1M/1Y must
    // replace remembered Lifetime (Lifetime then 1 Month → Restore 1 Month).
    if (remembered != null &&
        rememberedTier > 0 &&
        !await _isRememberedPlanExpired(remembered)) {
      DateTime? rememberedAt;
      for (final item in _restoreCollectedProducts) {
        final id = item['id'] ?? '';
        if (id != remembered && !_isSameLastBuyPlan(remembered, id)) {
          continue;
        }
        rememberedAt = _parseRestoreTransactionDate(item['date'] ?? '');
        if (rememberedAt != null) break;
      }
      if (rememberedTier >= 3 && timedForPick.isNotEmpty) {
        final laterTimed = _pickNewestThenHighestTier(timedForPick);
        final laterAt = laterTimed == null
            ? null
            : _parseRestoreTransactionDate(laterTimed['date'] ?? '');
        if (laterTimed != null &&
            laterAt != null &&
            (rememberedAt == null || laterAt.isAfter(rememberedAt))) {
          debugPrint(
            'Restore pick: later purchase ${laterTimed['id']} '
            'after remembered Lifetime',
          );
          return laterTimed;
        }
      }
      if (byId.containsKey(remembered)) {
        debugPrint(
          'Restore pick: last purchased $remembered '
          '(ignored other StoreKit product(s))',
        );
        return byId[remembered];
      }
      for (final item in _restoreCollectedProducts) {
        final id = item['id'] ?? '';
        if (_isSameLastBuyPlan(remembered, id)) {
          debugPrint(
            'Restore pick: last purchased $remembered via $id',
          );
          return {'id': remembered, 'date': item['date'] ?? ''};
        }
      }
      debugPrint(
        'Restore pick: last purchased $remembered (not in StoreKit list)',
      );
      return {'id': remembered, 'date': ''};
    }

    // No last-buy memory (e.g. Android reinstall): newest dated = last buy.
    final allForPick = <Map<String, String>>[...timedForPick, ...lifetimeOnly];
    if (allForPick.isNotEmpty) {
      final picked = _pickNewestThenHighestTier(allForPick);
      debugPrint(
        'Restore pick: newest store ${picked?['id']} (no remembered last buy)',
      );
      return picked;
    }
    return null;
  }

  bool _isSameLastBuyPlan(String remembered, String productId) {
    if (remembered == productId) return true;
    if (BibleInfo.isArOneMonthProductId(remembered) &&
        BibleInfo.isArOneMonthProductId(productId)) {
      return true;
    }
    if (_isOneYearProductId(remembered) && _isOneYearProductId(productId)) {
      return true;
    }
    if (_isLifetimeProductId(remembered) && _isLifetimeProductId(productId)) {
      return true;
    }
    if (_isSixMonthProductId(remembered) && _isSixMonthProductId(productId)) {
      return true;
    }
    return false;
  }

  Future<void> _applyBestCollectedRestore(
    DashBoardController controller,
  ) async {
    final best = await _pickBestCollectedRestoreProduct();
    _restoreCollecting = false;
    if (best == null) {
      EasyLoading.dismiss();
      Constants.showToast('No active subscription available');
      // Same as offline/catch: close invisible restore host or taps stay blocked.
      _popInvisiblePurchaseHost(false);
      return;
    }
    debugPrint(
      'Restore apply best: ${best['id']} date=${best['date']} '
      'parsed=${_parseRestoreTransactionDate(best['date'])}',
    );
    _resetRestoreSessionSelection();
    _forceApplyCollectedRestoreBest = true;
    try {
      await restorePurchaseHandle(
        best['id'] ?? '',
        best['date'] ?? '',
        controller,
        context: context,
      );
    } finally {
      _forceApplyCollectedRestoreBest = false;
    }
  }

  void _sanitizeStalePaywallProducts() {
    final removed = <String>[];
    _products.removeWhere((product) {
      final isStale = !_isPaywallProductForThisApp(product.id);
      if (isStale) {
        removed.add(product.id);
      }
      return isStale;
    });
    if (removed.isNotEmpty) {
      debugPrint(
        '⚠️ Removed stale paywall products from another app bundle: '
        '${removed.join(', ')}',
      );
      debugPrint('   Current app bundle prefix: $_planBundlePrefix');
      debugPrint('   ios_Bundle_Id constant: ${BibleInfo.ios_Bundle_Id}');
    }
  }

  String _productPlanSlotLabel(String productId) {
    final id = productId.toLowerCase();
    if (id.contains('sixmonth')) return '6M';
    if (id.contains('oneyear')) return '1Y';
    if (id.contains('twoyear')) return '2Y';
    if (id.contains('lifetime')) return 'LT';
    return 'unknown';
  }

  int _planSlotForProductId(String productId) {
    if (BibleInfo.isArOneMonthProductId(productId)) return 0;
    // AR 1 Month card is slot 0. Do not let a 6M SKU take that slot.
    if (_isSixMonthProductId(productId)) {
      return BibleInfo.isAutoRenewablePaywallMode ? 4 : 0;
    }
    if (_isOneYearProductId(productId)) return 1;
    // Slot 2 is Lifetime on main paywall (matches initialSelectedPlanIndex docs).
    if (_isLifetimeProductId(productId)) return 2;
    if (_isTwoYearProductId(productId)) return 3;
    return 4;
  }

  String _productIdForPlanSlot(int slot) {
    if (slot == 0) return _resolvedSixMonthPlanId;
    if (slot == 2) return _resolvedLifeTimePlanId;
    return _resolvedOneYearPlanId;
  }

  bool _isPendingBuyProduct(String productId) {
    final pending = _pendingBuyProductId;
    if (pending == null || pending.isEmpty) return false;
    if (productId == pending) return true;
    if (_isOneYearProductId(pending) && _isOneYearProductId(productId)) {
      return true;
    }
    if (BibleInfo.isArOneMonthProductId(pending) &&
        BibleInfo.isArOneMonthProductId(productId)) {
      return true;
    }
    if (_isSixMonthProductId(pending) && _isSixMonthProductId(productId)) {
      return true;
    }
    if (_isLifetimeProductId(pending) && _isLifetimeProductId(productId)) {
      return true;
    }
    return false;
  }

  int _indexForPlanSlot(int slot) {
    if (slot == 0 && BibleInfo.isAutoRenewablePaywallMode) {
      for (var i = 0; i < _products.length; i++) {
        if (BibleInfo.isArOneMonthProductId(_products[i].id)) return i;
      }
    }
    // AR paywall 1 Year card: use the auto-renew 1-year product it displays,
    // not the classic non-renewing one-year SKU.
    if (slot == 1 && BibleInfo.isArOneYearProductId(widget.oneYearPlan)) {
      for (var i = 0; i < _products.length; i++) {
        if (BibleInfo.isArOneYearProductId(_products[i].id)) return i;
      }
    }
    for (var i = 0; i < _products.length; i++) {
      if (_planSlotForProductId(_products[i].id) == slot) {
        return i;
      }
    }
    return selectedindex.clamp(0, _products.length - 1);
  }

  void _keepOnboardingOneTimePlans() {
    // Options 3 and 4 only. Show the one-time cards: 6 Months, 1 Year, Lifetime.
    // Leave the auto-renew paywall's 1 Month and 1 Year products off this screen.
    if (!widget.showOnboardingLifetimeExit) return;

    bool classicSix(ProductDetails product) {
      final id = product.id;
      if (BibleInfo.isArOneMonthProductId(id) ||
          BibleInfo.isArSixMonthProductId(id)) {
        return false;
      }
      return id == widget.sixMonthPlan ||
          id == _resolvedSixMonthPlanId ||
          _isSixMonthProductId(id);
    }

    bool classicYear(ProductDetails product) {
      final id = product.id;
      if (BibleInfo.isArOneYearProductId(id) ||
          BibleInfo.isExitOfferYearlyProductId(id)) {
        return false;
      }
      return id == widget.oneYearPlan ||
          id == _resolvedOneYearPlanId ||
          (_isOneYearProductId(id) && !id.toLowerCase().contains('auto'));
    }

    bool classicLife(ProductDetails product) {
      if (product.id.toLowerCase().contains('exit')) return false;
      return _isLifetimeProductId(product.id);
    }

    ProductDetails? firstWhere(bool Function(ProductDetails) test) {
      for (final product in _products) {
        if (test(product)) return product;
      }
      return null;
    }

    final fallbacks = _buildAllFallbackProducts();
    final six = firstWhere(classicSix) ?? fallbacks[0];
    final year = firstWhere(classicYear) ?? fallbacks[1];
    final life = firstWhere(classicLife) ?? fallbacks[2];
    _products = [six, year, life];
    final preferred = widget.initialSelectedPlanIndex;
    selectedindex = (preferred ?? 1).clamp(0, 2);
  }

  void _applyInitialPlanSelectionIfAny() {
    final idx = widget.initialSelectedPlanIndex;
    if (_products.isEmpty) return;
    if (idx != null) {
      selectedindex = _indexForPlanSlot(idx);
      return;
    }

    // Main paywall default selection: prefer 1-year plan when available.
    // Keep milestone / invisible hosts and exit-offer flows unchanged.
    if (!widget.invisiblePurchaseHost && !widget.fromHomeExitOffer) {
      if (_products.length >= 2) {
        selectedindex = 1;
      } else if (_products.isNotEmpty) {
        selectedindex = 0;
      }
    }
  }

  void _sortProducts() {
    _products.sort((a, b) {
      // Define order: 6 months (0), 1 year (1), lifetime (2), 2 years (3)
      int getOrder(String id) {
        if (BibleInfo.isArOneMonthProductId(id)) return 0;
        if (_isSixMonthProductId(id)) {
          return BibleInfo.isAutoRenewablePaywallMode ? 4 : 0;
        }
        if (_isOneYearProductId(id)) return 1;
        if (_isLifetimeProductId(id)) return 2;
        if (_isTwoYearProductId(id)) return 3;
        return 4;
      }

      return getOrder(a.id).compareTo(getOrder(b.id));
    });
  }

  Future<void> _autoStartPurchaseIfNeeded() async {
    if (!widget.autoStartSelectedPlanPurchase || _autoPurchaseTriggered) return;
    if (_products.isEmpty) return;
    var idx = selectedindex.clamp(0, _products.length - 1);
    if (widget.initialSelectedPlanIndex == 0 &&
        BibleInfo.isAutoRenewablePaywallMode) {
      final oneMonthIdx = _products.indexWhere(
        (p) => BibleInfo.isArOneMonthProductId(p.id),
      );
      if (oneMonthIdx >= 0) idx = oneMonthIdx;
      _pendingBuyProductId = BibleInfo.arOneMonthPlanid;
    }
    _autoPurchaseTriggered = true;
    _pendingBuyProductId ??= _products[idx].id;
    await SharPreferences.setString('OpenAd', '1');
    await SharPreferences.setBoolean('startpurches', true);
    _buyProduct(_products[idx]);
  }

  /// Additive: invisible host buys [autoStartProductId] only (exit-offer path).
  Future<void> _autoStartProductIdPurchaseIfNeeded() async {
    final id = (widget.autoStartProductId ?? '').trim();
    if (id.isEmpty || _autoPurchaseTriggered) return;
    if (!widget.invisiblePurchaseHost) return;
    _autoPurchaseTriggered = true;

    ProductDetails? prod;
    for (final p in _products) {
      if (p.id == id) {
        prod = p;
        break;
      }
    }
    if (prod == null) {
      try {
        final response = await PaywallPreloadService
            .queryProductsOncePerSession(<String>{id});
        if (response.productDetails.isNotEmpty) {
          prod = response.productDetails.first;
        }
      } catch (e) {
        debugPrint('autoStartProductId query failed: $e');
      }
    }
    if (prod == null) {
      debugPrint('autoStartProductId: product not found ($id)');
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop(false);
      }
      return;
    }

    _exitOfferProduct = prod;
    _pendingBuyProductId = prod.id;
    await SharPreferences.setString('OpenAd', '1');
    await SharPreferences.setBoolean('startpurches', true);
    await _buyProduct(prod);
  }

  Future<void> _autoStartRestoreIfNeeded() async {
    if (!widget.autoStartRestore || _autoRestoreTriggered) return;
    _autoRestoreTriggered = true;
    await SharPreferences.setBoolean('restorepurches', true);
    await _restorePurchases(controller);
  }

  Future<void> _addLifetimeWalletBonus() async {
    // MultiSelect / visible Lifetime: 5,000. Milestone invisible host: 1,000.
    final isMilestoneHost = widget.checkad.startsWith('milestone_');
    final amount =
        (widget.invisiblePurchaseHost && isMilestoneHost) ? 1000 : 5000;
    final balance = await WalletService.addCredits(amount);
    unawaited(MixpanelAnalyticsService.trackAiCreditsGranted(
      creditsAdded: amount,
      reason: MixpanelEnums.creditsPurchase,
      planId: _pendingBuyProductId ?? widget.lifeTimePlan,
      creditsBalanceAfter: balance,
    ));
  }

  String get _mpTrigger => MixpanelAnalyticsService.triggerFromCheckad(
        widget.fromHomeExitOffer ? 'exit_offer' : widget.checkad,
      );

  String get _mpPaywallType {
    final intent = widget.onboardingIntent;
    if (intent == MixpanelEnums.intentChat ||
        intent == MixpanelEnums.intentPray) {
      return MixpanelEnums.autorenew;
    }
    if (intent == MixpanelEnums.intentStudy ||
        intent == MixpanelEnums.intentAll) {
      return MixpanelEnums.onetime;
    }
    return BibleInfo.isAutoRenewablePaywallMode
        ? MixpanelEnums.autorenew
        : MixpanelEnums.onetime;
  }

  String get _mpPaywallId {
    if (widget.fromHomeExitOffer) return 'exit_offer';
    final autoId = widget.autoStartProductId ?? '';
    if (widget.invisiblePurchaseHost &&
        BibleInfo.isExitOfferYearlyProductId(autoId)) {
      return 'exit_offer_host';
    }
    if (widget.invisiblePurchaseHost) return 'purchase_host';
    return _mpPaywallType == MixpanelEnums.autorenew
        ? 'autorenew_paywall'
        : 'onetime_paywall';
  }

  ProductDetails? _mpProductById(String productId) {
    for (final p in _products) {
      if (p.id == productId) return p;
    }
    final exit = _exitOfferProduct;
    if (exit != null && exit.id == productId) return exit;
    return null;
  }

  ({num price, String currency, bool isTrial}) _mpPriceMeta(String productId) {
    final p = _mpProductById(productId);
    if (p == null) return (price: 0, currency: 'USD', isTrial: false);
    var isTrial = false;
    if (p is AppStoreProductDetails) {
      isTrial = p.skProduct.introductoryPrice != null;
    } else if (p is AppStoreProduct2Details) {
      final offers =
          p.sk2Product.subscription?.promotionalOffers ?? const [];
      isTrial = offers.any(
        (o) => o.type == SK2SubscriptionOfferType.introductory,
      );
    }
    return (
      price: p.rawPrice,
      currency: p.currencyCode.isNotEmpty ? p.currencyCode : 'USD',
      isTrial: isTrial,
    );
  }

  Future<void> _trackMixpanelPurchaseSuccess({
    required String productId,
    required bool isRestored,
    String offerId = '',
  }) async {
    if (_purchaseSuccessTracked) return;
    _purchaseSuccessTracked = true;
    final meta = _mpPriceMeta(productId);
    final isExit = BibleInfo.isExitOfferYearlyProductId(productId);
    unawaited(MixpanelAnalyticsService.trackPurchaseSuccess(
      planId: productId,
      price: meta.price,
      currency: meta.currency,
      isTrial: meta.isTrial && !isRestored,
      isRestored: isRestored,
      paywallId: _mpPaywallId,
      paywallType: _mpPaywallType,
      trigger: isExit ? MixpanelEnums.triggerExitOffer : _mpTrigger,
      offerId: offerId.isNotEmpty
          ? offerId
          : (isExit ? 'exit_yearly' : ''),
    ));
    if (meta.isTrial && !isRestored) {
      unawaited(MixpanelAnalyticsService.trackTrialStarted(
        planId: productId,
        trialDurationDays: 3,
        priceAfterTrial: meta.price,
        currency: meta.currency,
        paywallId: _mpPaywallId,
        trigger: _mpTrigger,
      ));
    }
  }

  Future<bool> _tryMarkLifetimeWalletBonusGrantedOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Stable once-key (not per checkad) so Lifetime 5k is granted once app-wide.
      const key = 'lifetime_wallet_bonus_granted_v1';
      if (prefs.getBool(key) == true) return false;
      // Honor legacy per-checkad marks so existing users are not granted again.
      for (final existing in prefs.getKeys()) {
        if (existing.startsWith('lifetime_wallet_bonus_granted_v1_') &&
            prefs.getBool(existing) == true) {
          await prefs.setBool(key, true);
          return false;
        }
      }
      await prefs.setBool(key, true);
      return true;
    } catch (_) {
      // If we can't persist, prefer granting rather than missing user credits.
      return true;
    }
  }

  Future<void> _addLifetimeWalletBonusOnce() async {
    final shouldGrant = await _tryMarkLifetimeWalletBonusGrantedOnce();
    if (!shouldGrant) return;
    await _addLifetimeWalletBonus();
  }

  /// Receipt upload and StoreKit finish must not hold the reading screen.
  Future<void> _awaitPurchaseStep(Future<void> step) async {
    try {
      await step.timeout(const Duration(seconds: 8));
    } catch (e) {
      debugPrint('Purchase step continued: $e');
    }
  }

  /// Exit Claim only: after Apple success, grant + leave without the shared
  /// multi-second Processing delays used by Main Month/Year/Lifetime.
  Future<void> _finishExitOfferYearlyBuyUiFast({
    required PurchaseDetails purchaseDetails,
    required DashBoardController controller,
    required String productId,
  }) async {
    _loadingTimeoutTimer?.cancel();
    // Keep Processing visible from Apple success through Home handoff.
    // Do not leave Exit blank between the receipt and the reading screen.
    try {
      EasyLoading.show(status: 'Processing......');
    } catch (_) {}
    // Local grant only — do not await StoreKit finish / receipt (blocks Processing).
    await SharPreferences.setBoolean('downloadreward', true);
    await _rememberLastIapProduct(productId);
    await controller.disableAd(const Duration(days: 366));
    DownloadProvider? downloadProvider = _myProvider;
    if (downloadProvider == null) {
      final getContext = Get.context;
      if (getContext != null) {
        downloadProvider =
            Provider.of<DownloadProvider>(getContext, listen: false);
      }
    }
    if (downloadProvider != null) {
      await downloadProvider.setSubscriptionPlan('gold');
    }
    if (Get.isRegistered<DashBoardController>()) {
      await Get.find<DashBoardController>().refreshPremiumStatusFromPrefs();
    }
    unawaited(_awaitPurchaseStep(purchaseSubmit(
      receiptData:
          '${purchaseDetails.purchaseID}-productId:${purchaseDetails.productID}-date:${DateTime.now()}',
    )));
    if (Platform.isIOS && purchaseDetails.pendingCompletePurchase) {
      unawaited(_awaitPurchaseStep(
          _inAppPurchase.completePurchase(purchaseDetails)));
    }
    unawaited(_addLifetimeWalletBonusOnce());
    // Exit pop-up success message, with the store prices the pop-up showed.
    var exitNow = '';
    var exitRenew = '';
    try {
      exitNow =
          (await SharPreferences.getString('ms_exit_offer_now_price') ?? '')
              .trim();
      exitRenew =
          (await SharPreferences.getString('ms_exit_offer_renew_price') ?? '')
              .trim();
    } catch (_) {}
    if (exitNow.isNotEmpty && exitRenew.isNotEmpty) {
      Constants.showToast(
        'Your first year of Premium has started at $exitNow. '
        'It renews at $exitRenew/year. Cancel anytime in Settings.',
        4500,
      );
    } else {
      Constants.showToast('Purchase Successful');
    }
    await SharPreferences.setBoolean('closead', true);
    // Signal MultiSelect: real Exit buy success (Cancel must not use entitlement alone).
    try {
      await SharPreferences.setBoolean('ms_exit_offer_buy_success_v1', true);
    } catch (_) {}
    final exitMeta = _mpPriceMeta(productId);
    unawaited(MixpanelAnalyticsService.trackExitOfferConverted(
      offerId: 'exit_yearly',
      planId: productId,
      price: exitMeta.price,
      currency: exitMeta.currency,
      trigger: MixpanelEnums.triggerExitOffer,
      paywallType: _mpPaywallType,
    ));
    await _trackMixpanelPurchaseSuccess(
      productId: productId,
      isRestored: false,
      offerId: 'exit_yearly',
    );
    // Keep Processing up. MultiSelect dismisses it when Home opens.
    try {
      await SharPreferences.setBoolean('startpurches', false);
    } catch (_) {}
    // Pop only — MultiSelect `_onInvisibleHostFinished` does one Get.offAll Home.
    // Navigating Home here as well raced that handoff → blank screen / crash.
    // Card 2245: tell the paywall directly as well. If this host was already
    // closed, the pop below does nothing and the paywall used to wait for a
    // second tap on the button.
    SubscriptionScreen.exitOfferBuyGranted.value++;
    _popInvisiblePurchaseHost(true);
  }

  /// Invisible purchase hosts (main paywall, milestone paywall, out-of-credits
  /// sheet): after Apple success, grant and close straight away. The receipt
  /// upload and the StoreKit finish run in the background, so Processing does
  /// not stay up while they wait on the network. Grants are the same as the
  /// shared path below. Returns false for a product it does not know, so the
  /// shared path handles it.
  /// Card 2314: a 1 Month / 1 Year plan bought with a free trial is first
  /// charged when the trial ends, so the first "Renews On" date is
  /// today + trial days + one period (9 Dec + 3 days + 1 year = 12 Dec next
  /// year), not today + one period. The trial length is the one the paywall
  /// read from the store product. Returns null when no trial applies.
  /// NOTE: this is still worked out on the device. Apple's own expiry date
  /// (StoreKit transaction / server receipt) is the exact value and should
  /// replace this when it is available to the app.
  Future<Duration?> _firstPeriodWithTrial(String productId) async {
    if (BibleInfo.isExitOfferYearlyProductId(productId)) return null;
    final yearly = BibleInfo.isArOneYearProductId(productId);
    final monthly = BibleInfo.isArOneMonthProductId(productId);
    if (!yearly && !monthly) return null;
    try {
      final trial = await TrialReminderUx.trialDays();
      if (trial <= 0) return null;
      final now = DateTime.now();
      final end = yearly
          ? DateTime(now.year + 1, now.month, now.day + trial, now.hour,
              now.minute)
          : now.add(Duration(days: 30 + trial));
      return end.difference(now);
    } catch (_) {
      return null;
    }
  }

  Future<bool> _finishHostBuyUiFast({
    required PurchaseDetails purchaseDetails,
    required DashBoardController controller,
    required String productId,
  }) async {
    final pending = _pendingBuyProductId ?? '';
    final isArMonth = BibleInfo.isArOneMonthProductId(productId) ||
        BibleInfo.isArOneMonthProductId(pending);
    final isSixMonth = !isArMonth && _isSixMonthProductId(productId);
    final isOneYear =
        !isArMonth && !isSixMonth && _isOneYearProductId(productId);
    final isTwoYear = !isArMonth &&
        !isSixMonth &&
        !isOneYear &&
        _isTwoYearProductId(productId);
    final isLifetime = !isArMonth &&
        !isSixMonth &&
        !isOneYear &&
        !isTwoYear &&
        (_isLifetimeProductId(productId) || productId == widget.lifeTimePlan);
    if (!isArMonth && !isSixMonth && !isOneYear && !isTwoYear && !isLifetime) {
      return false;
    }
    _loadingTimeoutTimer?.cancel();
    try {
      EasyLoading.show(status: 'Processing......');
    } catch (_) {}
    try {
      await SharPreferences.setBoolean('downloadreward', true);
      await _rememberLastIapProduct(
        BibleInfo.isArOneMonthProductId(pending) ? pending : productId,
      );
      String plan;
      if (isArMonth) {
        final withTrial = await _firstPeriodWithTrial(
          BibleInfo.isArOneMonthProductId(pending) ? pending : productId,
        );
        await controller.disableAd(withTrial ?? const Duration(days: 30));
        plan = 'silver';
      } else if (isSixMonth) {
        await _applySixMonthPremium(controller);
        plan = 'silver';
      } else if (isOneYear) {
        final withTrial = await _firstPeriodWithTrial(productId);
        await controller.disableAd(withTrial ?? const Duration(days: 366));
        plan = 'gold';
      } else if (isTwoYear) {
        await controller.disableAd(const Duration(days: 732));
        plan = 'gold';
      } else {
        await controller.disableAd(const Duration(days: 3650012345));
        plan = 'platinum';
      }
      DownloadProvider? downloadProvider = _myProvider;
      if (downloadProvider == null) {
        final getContext = Get.context;
        if (getContext != null) {
          downloadProvider =
              Provider.of<DownloadProvider>(getContext, listen: false);
        }
      }
      if (downloadProvider != null) {
        await downloadProvider.setSubscriptionPlan(plan);
      }
      unawaited(_awaitPurchaseStep(purchaseSubmit(
        receiptData:
            '${purchaseDetails.purchaseID}-productId:${purchaseDetails.productID}-date:${DateTime.now()}',
      )));
      if (Platform.isIOS) {
        unawaited(_awaitPurchaseStep(
            _inAppPurchase.completePurchase(purchaseDetails)));
      }
      EasyLoading.dismiss();
      if (isLifetime) {
        await _addLifetimeWalletBonusOnce();
      }
      Constants.showToast('Purchase Successful');
      await SharPreferences.setBoolean('closead', true);
    } catch (e) {
      debugPrint('Fast purchase finish step failed: $e');
    }
    // Always release the loader and leave, even if a step failed.
    if (isLifetime) {
      await _finishAfterLifetimePurchaseSuccess();
    } else {
      await _navigateAfterNonLifetimePurchaseSuccess();
    }
    return true;
  }

  /// UI only: drop Buy Processing/toast before Get.offAll so Home is not frozen.
  Future<void> _releasePurchaseUiLock() async {
    try {
      await EasyLoading.dismiss();
    } catch (_) {}
    try {
      await SharPreferences.setBoolean('startpurches', false);
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      await EasyLoading.dismiss();
    } catch (_) {}
  }

  Future<void> _navigateToHomeAfterPurchaseSuccess({
    required bool invisibleHostPopValue,
  }) async {
    // Do not require [mounted] before Home — host can be disposed after toast
    // while buy still succeeded; Get.offAll must still run for You're in.
    final boughtId = _pendingBuyProductId ??
        (_products.isNotEmpty
            ? _products[selectedindex.clamp(0, _products.length - 1)].id
            : '');
    if (boughtId.isNotEmpty) {
      await _trackMixpanelPurchaseSuccess(
        productId: boughtId,
        isRestored: false,
      );
    }
    await _releasePurchaseUiLock();
    if (Get.isRegistered<DashBoardController>()) {
      await Get.find<DashBoardController>().refreshPremiumStatusFromPrefs();
    }
    if (widget.invisiblePurchaseHost &&
        (widget.checkad.startsWith('milestone_') ||
            widget.checkad == 'credits_sheet')) {
      // Trigger paywall (milestone offer) / out-of-credits sheet: close it and
      // return to the screen that opened it — the caller pops on `true`.
      _popInvisiblePurchaseHost(true);
      return;
    }
    if (widget.invisiblePurchaseHost) {
      // Leave the visible AR paywall too. Pop-only left MultiSelectPaywall
      // on screen after a successful 1 Month / 1 Year buy.
      await SharPreferences.setBoolean(SharPreferences.deferUpgradeAlert, true);
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('premiumalrt', '1');
      } catch (_) {}
      // Signal MultiSelect if Get.offAll races / host dispose returns null.
      try {
        await SharPreferences.setBoolean('ms_main_paywall_buy_success_v1', true);
      } catch (_) {}
      try {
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
      } catch (e) {
        debugPrint('Get.offAll after purchase failed: $e');
      }
      // Backup: close host with success so MultiSelect can hand off to Home.
      _popInvisiblePurchaseHost(true);
      return;
    }
    if (!mounted) return;
    try {
      final provider = Provider.of<DownloadProvider>(context, listen: false);
      await provider.warmDataBeforeHomeScreen();
    } catch (e) {
      debugPrint('warmDataBeforeHomeScreen error: $e');
    }
    if (!mounted) return;
    await SharPreferences.setBoolean(SharPreferences.deferUpgradeAlert, true);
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

  Future<void> _finishAfterLifetimePurchaseSuccess() async {
    await _navigateToHomeAfterPurchaseSuccess(invisibleHostPopValue: true);
  }

  Future<void> _navigateAfterNonLifetimePurchaseSuccess() async {
    // Lifetime 5k bonus must never run for 1M/1Y/2Y (incl. AR invisible host).
    await _navigateToHomeAfterPurchaseSuccess(invisibleHostPopValue: true);
  }

  /// After any paywall subscription succeeds, route to Home (purchase) or streak/home (restore-only).
  Future<void> _completePaywallSubscriptionNavigation({
    required bool startFlag,
    bool lifetimeWalletBonus = false,
    bool invisiblePopSuccess = false,
  }) async {
    if (lifetimeWalletBonus) {
      await _addLifetimeWalletBonusOnce();
    }
    if (widget.invisiblePurchaseHost) {
      // Buy success: go Home directly (You're in). Pop-only left Main Paywall up.
      if (startFlag && invisiblePopSuccess) {
        await _navigateToHomeAfterPurchaseSuccess(
          invisibleHostPopValue: true,
        );
        return;
      }
      // Restore / cancel: close invisible host only; MultiSelect handles leave.
      if (Get.isRegistered<DashBoardController>()) {
        await Get.find<DashBoardController>().refreshPremiumStatusFromPrefs();
      }
      if (invisiblePopSuccess) {
        await _releasePurchaseUiLock();
      }
      _popInvisiblePurchaseHost(invisiblePopSuccess);
      return;
    }
    if (startFlag) {
      await _navigateToHomeAfterPurchaseSuccess(
        invisibleHostPopValue: invisiblePopSuccess,
      );
      return;
    }
    final ctx = context ?? Get.context;
    if (ctx != null) {
      await StreakFlowNavigation.navigateToStreakFlowOrHome(ctx);
    }
  }

  void _popInvisiblePurchaseHost([bool success = false]) {
    if (!mounted || !widget.invisiblePurchaseHost) return;
    _deferredPopTimer?.cancel();
    // Navigator.pop closes the top route. If a sheet or dialog was opened
    // above this host, popping now would close that instead: try again later.
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      if (route.isActive) {
        _deferredPopTimer = Timer(const Duration(seconds: 2), () {
          _popInvisiblePurchaseHost(success);
        });
      }
      return;
    }
    if (identical(_liveBuyHost, this)) {
      _liveBuyHost = null;
      _buyHostTapThrough.value = false;
    }
    _abandonLoaderTimer?.cancel();
    if (Navigator.of(context).canPop()) {
      _hostPopped = true;
      Navigator.of(context).pop(success);
    }
  }

  DownloadProvider? _myProvider;
//// In App Purchase
  final InAppPurchase _inAppPurchase = InAppPurchase.instance;
// subscription that listens to a stream of updates to purchase details
  StreamSubscription<List<PurchaseDetails>>? _subscription;

  late Stream<List<PurchaseDetails>> _purchaseUpdatedStream;

  bool _isAvailable = false;

  // checks if a user has purchased a certain product
  PurchaseDetails? _hasUserPurchased(String productID) {
    return null;
  }

  /// Add six months to a given date (or current date if not provided)
  /// Handles month overflow and day adjustments for months with fewer days
  DateTime addSixMonths({DateTime? customDate}) {
    final date = customDate ?? DateTime.now();
    int year = date.year;
    int month = date.month + 6;

    if (month > 12) {
      year += 1;
      month -= 12;
    }

    int day = date.day;

    // Adjust the day if it exceeds the number of days in the target month
    int daysInNewMonth = DateTime(year, month + 1, 0).day;
    if (day > daysInNewMonth) {
      day = daysInNewMonth;
    }

    return DateTime(year, month, day);
  }

  /// Additive: 6-month ad-free duration (aligned with 1Y fixed-days style).
  /// Old restore transaction dates must not produce a past/near-zero duration.
  Duration _resolveSixMonthAdFreeDuration({DateTime? anchorDate}) {
    final computedExpiry = addSixMonths(customDate: anchorDate ?? DateTime.now());
    final diff = computedExpiry.difference(DateTime.now());
    // Keep existing calendar math when it still yields a real future window.
    if (!diff.isNegative && diff.inHours >= 24) {
      return diff;
    }
    debugPrint(
      'Six month: computed duration past/too short ($diff) — '
      'using fixed 183 days',
    );
    return const Duration(days: 183);
  }

  /// Additive: do not replace a longer existing premium expiry with a shorter one
  /// (e.g. fresh 6M purchase overwritten by an older restored 6M transaction).
  Future<bool> _shouldSkipShorterSixMonthExpiry(Duration incoming) async {
    final existing = await SharPreferences.getString(
      SharPreferences.isRewardAdViewTime,
    );
    if (existing == null || existing.isEmpty) return false;
    try {
      final existingExpiry = DateTime.parse(existing);
      final incomingExpiry = DateTime.now().add(incoming);
      if (incomingExpiry.isBefore(existingExpiry)) {
        debugPrint(
          'Six month: skip shorter expiry overwrite '
          '($incomingExpiry < $existingExpiry)',
        );
        return true;
      }
    } catch (e) {
      debugPrint('Six month: expiry compare parse error: $e');
    }
    return false;
  }

  /// Additive: apply 6-month premium unlock without clobbering a better expiry.
  Future<void> _applySixMonthPremium(
    DashBoardController controller, {
    DateTime? anchorDate,
  }) async {
    final pending = _pendingBuyProductId;
    if (pending != null && BibleInfo.isArOneMonthProductId(pending)) {
      debugPrint('Six month: skip overwrite during AR 1 Month buy');
      return;
    }
    final diff = _resolveSixMonthAdFreeDuration(anchorDate: anchorDate);
    if (await _shouldSkipShorterSixMonthExpiry(diff)) {
      await controller.refreshPremiumStatusFromPrefs();
      return;
    }
    await controller.disableAd(diff);
  }

  /// Check if user has an active subscription for the given product ID
  Future<bool> _hasActiveSubscriptionForPlan(String productId) async {
    try {
      // Get current subscription plan
      final downloadProvider =
          Provider.of<DownloadProvider>(context, listen: false);
      final subscriptionPlan = await downloadProvider.getSubscriptionPlan();

      // Map product IDs to subscription plans
      String? expectedPlan;
      if (productId == widget.lifeTimePlan) {
        expectedPlan = 'platinum';
      } else if (_isOneYearProductId(productId)) {
        expectedPlan = 'gold';
      } else if (_isSixMonthProductId(productId)) {
        expectedPlan = 'silver';
      }

      // Check if subscription plan matches
      if (subscriptionPlan == null || expectedPlan == null) {
        return false;
      }

      if (subscriptionPlan.toLowerCase() != expectedPlan.toLowerCase()) {
        return false;
      }

      // Check if subscription is still valid (expiry date)
      final expiryDateString =
          await SharPreferences.getString(SharPreferences.isRewardAdViewTime);
      if (expiryDateString == null || expiryDateString.isEmpty) {
        return false;
      }

      try {
        final expiryDate = DateTime.parse(expiryDateString);
        final currentTime = DateTime.now();
        final diffDays = expiryDate.difference(currentTime).inDays;
        // Subscription is valid if expiry date is today or in the future (>= 0)
        return diffDays >= 0;
      } catch (e) {
        debugPrint("Error parsing expiry date: $e");
        return false;
      }
    } catch (e) {
      debugPrint("Error checking active subscription: $e");
      return false;
    }
  }

  /// Show restore dialog if user already has active subscription for the plan
  Future<void> _showRestoreDialog(
      ProductDetails prod, DashBoardController controller) async {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        return PopScope(
          canPop: false,
          child: AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: const Text(
              "You're Already on this Plan",
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            content: const Text(
              "Would You like to Restore it ?",
              style: TextStyle(
                fontSize: 16,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  EasyLoading.dismiss();
                  _popInvisiblePurchaseHost(false);
                },
                child: const Text(
                  "Cancel",
                  style: TextStyle(
                    fontSize: 16,
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  // Process restore
                  await _restorePurchases(controller);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: CommanColor.lightModePrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text(
                  "Yes, Restore",
                  style: TextStyle(
                    fontSize: 16,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _buyProduct(ProductDetails prod) async {
    if (BibleInfo.isAutoRenewablePaywallMode &&
        widget.initialSelectedPlanIndex == 0) {
      _pendingBuyProductId = BibleInfo.arOneMonthPlanid;
      final oneMonth = _products.cast<ProductDetails?>().firstWhere(
            (p) => p != null && BibleInfo.isArOneMonthProductId(p.id),
            orElse: () => null,
          );
      if (oneMonth != null) prod = oneMonth;
    } else if (widget.initialSelectedPlanIndex == 1 &&
        BibleInfo.isArOneYearProductId(widget.oneYearPlan)) {
      // AR paywall 1 Year card: buy the auto-renew 1-year product it displays.
      // If the store didn't return it, keep the existing product (no change).
      final arOneYear = _products.cast<ProductDetails?>().firstWhere(
            (p) => p != null && BibleInfo.isArOneYearProductId(p.id),
            orElse: () => null,
          );
      if (arOneYear != null) prod = arOneYear;
      _pendingBuyProductId = prod.id;
    } else {
      _pendingBuyProductId = prod.id;
    }
    // Additive: block purchase when dashboard IAP is disabled.
    if (!await SubscriptionScreen.isDashboardIapEnabled()) {
      debugPrint(
          'SubscriptionScreen: dashboard IAP disabled — skip _buyProduct');
      EasyLoading.dismiss();
      _popInvisiblePurchaseHost(false);
      return;
    }

    // Check connectivity FIRST before showing loader
    final hasInternet = await InternetConnection().hasInternetAccess;
    if (!hasInternet) {
      Constants.showToast("No Internet connection");
      EasyLoading.dismiss();
      _popInvisiblePurchaseHost(false);
      return; // Return early - don't show loader or proceed
    }

    // Check if user already has active subscription for this plan
    final hasActiveSubscription = await _hasActiveSubscriptionForPlan(prod.id);
    if (hasActiveSubscription) {
      // Set flag to show restore dialog when purchase stream detects restored status
      _shouldShowRestoreDialog = true;
      _pendingRestoreProductId = prod.id;
      // Show restore dialog immediately
      final controller = Get.find<DashBoardController>();
      await _showRestoreDialog(prod, controller);
      // Reset flags if user cancels
      _shouldShowRestoreDialog = false;
      _pendingRestoreProductId = null;
      return; // Don't proceed with purchase
    }

    if (!userTap) {
      debugPrint("Buy Product");
      try {
        if (mounted) {
          setState(() {
            userTap = true;
          });
        }
        // Exit Claim: do not cover Exit UI with Processing before Apple's sheet.
        // Main Month/Year/Lifetime keep the existing pre-sheet loader.
        final isExitBuy = BibleInfo.isExitOfferYearlyProductId(prod.id) ||
            BibleInfo.isExitOfferYearlyProductId(
                widget.autoStartProductId ?? '');
        if (!isExitBuy) {
          // UI only: keep Processing...... until purchase stream finishes
          // (success / error / cancel) — do not leave a blank gap.
          EasyLoading.show(status: 'Processing......');
        }

        // Start 6-second timeout timer for loading
        _loadingTimeoutTimer?.cancel(); // Cancel any existing timer
        _loadingTimeoutTimer = Timer(const Duration(seconds: 6), () {
          if (!mounted || _buyDaysApplied) return;
          // Invisible host (main + exit): do not pop / clear `_buySheetStarted`.
          // Keep Processing so Exit/Main never sit idle under Apple sheet.
          if (widget.invisiblePurchaseHost) {
            if (mounted) {
              setState(() {
                userTap = false;
              });
            }
            if (WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
              // App still in front after 6s: Apple's sheet never showed.
              // Stop the loader, tell the user, and let the paywall be used
              // again. The host keeps waiting in case the sheet is only slow,
              // and closes itself after 45s.
              _markBuyAbandoned();
              // The toast replaces the Processing loader and closes itself.
              Constants.showToast(
                  'The App Store is not responding. Please try again.', 2500);
              _loadingTimeoutTimer = Timer(const Duration(seconds: 45), () {
                if (!mounted || _buyDaysApplied) return;
                _clearAbandonedBuyUi(forceReleaseHost: true);
              });
            } else {
              // Apple's sheet is up: keep Processing under it.
              try {
                EasyLoading.show(status: 'Processing......');
              } catch (_) {}
            }
            return;
          }
          // Cards 2244 / 2245: Apple's sheet is still up (the app is not in
          // front). Keep the loader and keep the buy alive; clearing it here
          // made a later success be ignored until the button was tapped again.
          if (WidgetsBinding.instance.lifecycleState !=
              AppLifecycleState.resumed) {
            try {
              EasyLoading.show(status: 'Processing......');
            } catch (_) {}
            return;
          }
          // UI only: iOS cancel often sends no stream event.
          _clearAbandonedBuyUi();
        });

        await SharPreferences.setString('OpenAd', '1');
        await SharPreferences.setBoolean('startpurches', true);
        _pendingBuyProductId = prod.id;

        // Check again before purchase (in case subscription status changed)
        final hasActiveSubscriptionCheck =
            await _hasActiveSubscriptionForPlan(prod.id);
        if (hasActiveSubscriptionCheck) {
          // Set flag to show restore dialog when purchase stream detects restored status
          _shouldShowRestoreDialog = true;
          _pendingRestoreProductId = prod.id;
          _loadingTimeoutTimer?.cancel(); // Cancel timeout timer
          EasyLoading.dismiss();
          if (mounted) {
            setState(() {
              userTap = false;
            });
          }
          final controller = Get.find<DashBoardController>();
          await _showRestoreDialog(prod, controller);
          // Reset flags if user cancels
          _shouldShowRestoreDialog = false;
          _pendingRestoreProductId = null;
          return;
        }

        final PurchaseParam purchaseParam = PurchaseParam(productDetails: prod);
        _buySheetStarted = true;
        _buyRequested = true;
        _buyResultSeen = false;
        _stopLingeringListenersFor(prod.id);
        final buyMeta = _mpPriceMeta(prod.id);
        unawaited(MixpanelAnalyticsService.trackPaywallPlanSelected(
          paywallId: _mpPaywallId,
          paywallType: _mpPaywallType,
          planId: prod.id,
          isTrial: buyMeta.isTrial,
          trigger: _mpTrigger,
        ));
        unawaited(MixpanelAnalyticsService.trackCheckoutStarted(
          paywallId: _mpPaywallId,
          paywallType: _mpPaywallType,
          planId: prod.id,
          isTrial: buyMeta.isTrial,
          price: buyMeta.price,
          currency: buyMeta.currency,
          trigger: _mpTrigger,
        ));
        _inAppPurchase.buyNonConsumable(purchaseParam: purchaseParam);
        // setState(() {
        //   userTap = false;
        // });
      } catch (e) {
        debugPrint('Error: $e');
        _loadingTimeoutTimer?.cancel(); // Cancel timeout timer on error
        EasyLoading.dismiss();
        _popInvisiblePurchaseHost(false);
      } finally {
        // Don't reset userTap here immediately - let timeout or purchase completion handle it
        // This prevents premature reset if user closes system dialog
      }
    }
  }

  /// Mark that paywall has been shown (for first time tracking)
  Future<void> _markPaywallShown() async {
    final hasShownPaywall =
        await SharPreferences.getBoolean('has_shown_paywall_first_time') ??
            false;
    if (!hasShownPaywall) {
      await SharPreferences.setBoolean('has_shown_paywall_first_time', true);
      await SharPreferences.setBoolean('is_first_time_paywall_cancel', true);
    }
    // Store first time user sees paywall (for 3-day gate before exit offer / red dot)
    final firstSeen =
        await SharPreferences.getString('paywall_first_seen_date');
    if (firstSeen == null || firstSeen.isEmpty) {
      await SharPreferences.setString(
          'paywall_first_seen_date', DateTime.now().toIso8601String());
    }
  }

  /// Check if exit offer should be shown and display it (for purchase cancellation)
  Future<void> _checkAndShowExitOffer(DashBoardController controller) async {
    try {
      final hasInternet = await InternetConnection().hasInternetAccess;
      if (!hasInternet) {
        Constants.showToast("No internet connection", 5000);
        return;
      }
      // Show exit offer only after 3 days since first paywall view (matches red dot)
      final firstSeenStr =
          await SharPreferences.getString('paywall_first_seen_date');
      if (firstSeenStr != null && firstSeenStr.isNotEmpty) {
        try {
          final firstSeen = DateTime.parse(firstSeenStr);
          if (DateTime.now().difference(firstSeen).inDays < 3) {
            return;
          }
        } catch (_) {}
      }
      final isFirstTimeCancel =
          await SharPreferences.getBoolean('is_first_time_paywall_cancel') ??
              false;

      if (!isFirstTimeCancel) {
        // Not the first time, don't show exit offer
        return;
      }

      // Check if exit offer already shown and if 10 minutes have passed
      final hasShownExitOffer =
          await SharPreferences.getBoolean('has_shown_exit_offer') ?? false;
      final exitOfferFirstShownTime =
          await SharPreferences.getString('exit_offer_first_shown_time');

      if (hasShownExitOffer && exitOfferFirstShownTime != null) {
        // Check if 10 minutes have passed
        try {
          final firstShownDateTime = DateTime.parse(exitOfferFirstShownTime);
          final now = DateTime.now();
          final difference = now.difference(firstShownDateTime);

          if (difference.inMinutes >= 10) {
            // 10 minutes have passed, don't show forever
            return;
          }
        } catch (e) {
          debugPrint('Error parsing exit offer timestamp: $e');
        }
      }

      // Check API response for exit offer
      final exitOffer = await _getExitOfferFromApi(controller);

      if (exitOffer != null) {
        // Mark that exit offer has been shown and save timestamp
        if (!hasShownExitOffer) {
          await SharPreferences.setBoolean('has_shown_exit_offer', true);
          await SharPreferences.setString(
              'exit_offer_first_shown_time', DateTime.now().toIso8601String());
        }
        await SharPreferences.setBoolean('is_first_time_paywall_cancel', false);

        // Show exit offer bottom sheet
        if (mounted) {
          _showExitOfferBottomSheet(exitOffer);
        }
      } else {
        debugPrint('Exit offer not found in API response');
      }
    } catch (e) {
      debugPrint('Error checking exit offer: $e');
    }
  }

  /// Show exit offer from home screen (checking 10 minute limit).
  /// Exit offer only after 5 days since first paywall view; before that, just open paywall.
  /// When not expired: show exit offer in bottom sheet on Home; Unlock -> IAP, Maybe later -> close.
  /// When expired: show toast and navigate to IAP as usual.
  static Future<void> showExitOfferFromHomeScreen(
      BuildContext context, DashBoardController controller) async {
    try {
      final hasInternet = await InternetConnection().hasInternetAccess;
      if (!hasInternet) {
        Constants.showToast("No internet connection", 5000);
        return;
      }
      // Exit offer only after 3 days of app use (first paywall seen); matches red dot
      final paywallFirstSeenStr =
          await SharPreferences.getString('paywall_first_seen_date');
      if (paywallFirstSeenStr == null || paywallFirstSeenStr.isEmpty) {
        await SubscriptionScreen.navigateToPaywallFromHome(context);
        return;
      }
      try {
        final firstSeen = DateTime.parse(paywallFirstSeenStr);
        if (DateTime.now().difference(firstSeen).inDays < 3) {
          await SubscriptionScreen.navigateToPaywallFromHome(context);
          return;
        }
      } catch (_) {
        await SubscriptionScreen.navigateToPaywallFromHome(context);
        return;
      }

      final exitOfferFirstShownTime =
          await SharPreferences.getString('exit_offer_first_shown_time');
      final now = DateTime.now();
      bool isExpired = false;

      if (exitOfferFirstShownTime != null) {
        try {
          final firstShownDateTime = DateTime.parse(exitOfferFirstShownTime);
          final difference = now.difference(firstShownDateTime);

          if (difference.inMinutes >= 10) {
            isExpired = true;
            final alreadyNotified = await SharPreferences.getBoolean(
                    'exit_offer_expired_toast_shown') ??
                false;
            if (!alreadyNotified) {
              await SharPreferences.setBoolean(
                  'exit_offer_expired_toast_shown', true);
              Constants.showToast("Limited time offer has expired");
            }
          }
        } catch (e) {
          debugPrint('Error parsing exit offer timestamp: $e');
          isExpired = true;
          final alreadyNotified = await SharPreferences.getBoolean(
                  'exit_offer_expired_toast_shown') ??
              false;
          if (!alreadyNotified) {
            await SharPreferences.setBoolean(
                'exit_offer_expired_toast_shown', true);
            Constants.showToast("Limited time offer has expired");
          }
        }
      }

      final sixMonthPlan = await SharPreferences.getString('sixMonthPlan') ??
          BibleInfo.sixMonthPlanid;
      final oneYearPlan = await SharPreferences.getString('oneYearPlan') ??
          BibleInfo.oneYearPlanid;
      final lifeTimePlan = await SharPreferences.getString('lifeTimePlan') ??
          BibleInfo.lifeTimePlanid;

      if (isExpired) {
        SubscriptionScreen.openPaywallStacked(
          sixMonthPlan: sixMonthPlan,
          oneYearPlan: oneYearPlan,
          lifeTimePlan: lifeTimePlan,
          checkad: 'home',
        );
        return;
      }

      // Not expired: show exit offer in bottom sheet on Home
      if (exitOfferFirstShownTime == null) {
        await SharPreferences.setBoolean('has_shown_exit_offer', true);
        await SharPreferences.setString(
            'exit_offer_first_shown_time', now.toIso8601String());
      }

      final exitOffer = await getExitOfferFromApiStatic(controller);
      if (exitOffer == null || !context.mounted) {
        SubscriptionScreen.openPaywallStacked(
          sixMonthPlan: sixMonthPlan,
          oneYearPlan: oneYearPlan,
          lifeTimePlan: lifeTimePlan,
          checkad: 'home',
        );
        return;
      }

      String lifetimePrice = "\$24.99";
      String originalLifetimePrice = "\$24.99";
      final productId = exitOffer.identifier ?? lifeTimePlan;
      try {
        final response = await PaywallPreloadService
            .queryProductsOncePerSession(<String>{productId});
        if (response.productDetails.isNotEmpty) {
          lifetimePrice = response.productDetails.first.price;
          originalLifetimePrice = lifetimePrice;
        }
      } catch (_) {}

      final screenWidth = MediaQuery.sizeOf(context).width;
      int remainingSeconds = 600;
      try {
        final stored =
            await SharPreferences.getString('exit_offer_first_shown_time');
        if (stored != null && stored.isNotEmpty) {
          final firstShown = DateTime.parse(stored);
          final diffSeconds = DateTime.now().difference(firstShown).inSeconds;
          remainingSeconds = (600 - diffSeconds).clamp(0, 600);
        }
      } catch (_) {}
      final initialMinutes = remainingSeconds ~/ 60;
      final initialSeconds = remainingSeconds % 60;

      if (!context.mounted) return;
      final homeContext = context;
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        isDismissible: false,
        enableDrag: false,
        builder: (BuildContext sheetContext) {
          return _ExitOfferBottomSheetContent(
            exitOffer: exitOffer,
            lifetimePrice: lifetimePrice,
            originalLifetimePrice: originalLifetimePrice,
            screenWidth: screenWidth,
            initialMinutes: initialMinutes,
            initialSeconds: initialSeconds,
            onUnlockPremium: () {
              // Close bottom sheet first, then open classic exit-offer IAP
              // (do not fold this into the AR two-card UI).
              Navigator.of(sheetContext).pop();
              if (homeContext.mounted) {
                Get.to(
                  () => SubscriptionScreen(
                    sixMonthPlan: sixMonthPlan,
                    oneYearPlan: oneYearPlan,
                    lifeTimePlan: lifeTimePlan,
                    checkad: 'home',
                    fromHomeExitOffer: true,
                  ),
                  transition: SubscriptionScreen.paywallRouteTransition,
                  duration: SubscriptionScreen.paywallRouteDuration,
                );
              }
            },
            onMaybeLater: () {
              SharPreferences.setBoolean('exit_offer_cooldown_active', true);
              Navigator.of(sheetContext).pop();
            },
          );
        },
      );
    } catch (e) {
      debugPrint('Error showing exit offer from home: $e');
      Constants.showToast("Unable to load offer");
    }
  }

  /// Check if exit offer should be shown before closing/navigating away from paywall
  Future<void> _checkAndShowExitOfferBeforeClose(
      DashBoardController controller) async {
    try {
      debugPrint('🚪 User is closing/navigating away from paywall');
      final hasInternet = await InternetConnection().hasInternetAccess;
      if (!hasInternet) {
        Constants.showToast("No internet connection", 5000);
        _navigateAwayFromPaywall();
        return;
      }
      // Show exit offer only after 3 days since first paywall view (matches red dot)
      final firstSeenStr =
          await SharPreferences.getString('paywall_first_seen_date');
      if (firstSeenStr != null && firstSeenStr.isNotEmpty) {
        try {
          final firstSeen = DateTime.parse(firstSeenStr);
          if (DateTime.now().difference(firstSeen).inDays < 3) {
            _navigateAwayFromPaywall();
            return;
          }
        } catch (_) {}
      }
      // First, check if exit offer timer has expired (10 minutes check)
      final hasShownExitOffer =
          await SharPreferences.getBoolean('has_shown_exit_offer') ?? false;
      final exitOfferFirstShownTime =
          await SharPreferences.getString('exit_offer_first_shown_time');

      if (hasShownExitOffer && exitOfferFirstShownTime != null) {
        // Check if 10 minutes have passed
        try {
          final firstShownDateTime = DateTime.parse(exitOfferFirstShownTime);
          final now = DateTime.now();
          final difference = now.difference(firstShownDateTime);

          if (difference.inMinutes >= 10) {
            // 10 minutes have passed, don't show forever
            debugPrint(
                '⏭️ Exit offer time expired (10 minutes passed), navigating away');
            _navigateAwayFromPaywall();
            return;
          } else {
            // 10 minutes haven't passed yet, show exit offer again
            debugPrint(
                '⏰ Exit offer timer still active (${10 - difference.inMinutes} minutes remaining), showing exit offer again');
          }
        } catch (e) {
          debugPrint('Error parsing exit offer timestamp: $e');
        }
      }

      // Check if this is first time (for initial setup only)
      final isFirstTimeCancel =
          await SharPreferences.getBoolean('is_first_time_paywall_cancel') ??
              false;
      debugPrint('🔑 Is first time cancel: $isFirstTimeCancel');

      // Check API response for exit offer
      final exitOffer = await _getExitOfferFromApi(controller);

      if (exitOffer != null) {
        debugPrint('✅ Exit offer found! Showing bottom sheet...');
        // Mark that exit offer has been shown and save timestamp (only on first show)
        if (!hasShownExitOffer) {
          await SharPreferences.setBoolean('has_shown_exit_offer', true);
          await SharPreferences.setString(
              'exit_offer_first_shown_time', DateTime.now().toIso8601String());
          debugPrint('📝 First time showing exit offer, timestamp saved');
        }
        // Only set first time flag to false on first show (keep existing logic)
        if (isFirstTimeCancel) {
          await SharPreferences.setBoolean(
              'is_first_time_paywall_cancel', false);
        }

        // Show exit offer bottom sheet (will show again if dismissed and clicked again within 10 minutes)
        if (mounted) {
          _showExitOfferBottomSheet(exitOffer);
        } else {
          debugPrint('⚠️ Widget not mounted, cannot show bottom sheet');
          _navigateAwayFromPaywall();
        }
      } else {
        debugPrint('❌ Exit offer not found in API response - navigating away');
        // No exit offer in API, navigate away normally
        _navigateAwayFromPaywall();
      }
    } catch (e) {
      debugPrint('❌ Error checking exit offer before close: $e');
      // On error, navigate away normally
      _navigateAwayFromPaywall();
    }
  }

  /// Navigate away from paywall screen
  Future<void> _navigateAwayFromPaywall() async {
    if (!widget.invisiblePurchaseHost) {
      unawaited(MixpanelAnalyticsService.trackPaywallDismissed(
        paywallId: _mpPaywallId,
        paywallType: _mpPaywallType,
        trigger: _mpTrigger,
        dismissMethod: MixpanelEnums.dismissCloseButton,
      ));
    }
    if (!mounted) return;
    if (_myProvider != null) {
      _myProvider?.enableAd();
    }
    SharPreferences.setBoolean('closead', true);

    if (!mounted) return;
    final nav = Navigator.of(context);

    // Paywall opened on top of an existing screen — pop with GetX so reverse
    // animation matches the forward cupertino slide.
    if (nav.canPop()) {
      Get.back();
      return;
    }

    // Onboarding paywall replaced the stack — continue to streak/home.
    await StreakFlowNavigation.navigateToStreakFlowOrHome(context);
  }

  /// Exit-offer Lifetime product (separate, lower-priced non-consumable used
  /// only by the exit pop-up). The main Lifetime product is never changed.
  ProductDetails? _exitLifetimeProduct;
  bool _exitDismissBusy = false;

  Future<void> _loadExitLifetimeProduct() async {
    if (_exitLifetimeProduct != null) return;
    try {
      final id = BibleInfo.exitOfferLifetimePlanid;
      final response = await PaywallPreloadService
          .queryProductsOncePerSession(<String>{id})
          .timeout(const Duration(seconds: 5));
      for (final p in response.productDetails) {
        if (BibleInfo.isExitOfferLifetimeProductId(p.id)) {
          _exitLifetimeProduct = p;
          break;
        }
      }
      if (_exitLifetimeProduct == null) {
        debugPrint('Lifetime exit offer: product not returned by the store '
            '(notFound=${response.notFoundIDs})');
      }
    } catch (e) {
      debugPrint('Lifetime exit offer: product load failed: $e');
    }
  }

  /// The pop-up may show only with real store prices: the exit product must
  /// be loaded and cheaper than the main Lifetime product.
  bool get _lifetimeExitReady {
    final offer = _exitLifetimeProduct;
    final main = _onboardingLifetimeProduct();
    return offer != null &&
        main != null &&
        offer.price.isNotEmpty &&
        main.price.isNotEmpty &&
        offer.rawPrice > 0 &&
        main.rawPrice > offer.rawPrice;
  }

  /// Close / Continue Limited.
  /// Lifetime exit is onboarding only, and only the first time.
  Future<void> _onVisiblePaywallDismiss() async {
    if (_exitDismissBusy) return;
    _exitDismissBusy = true;
    try {
      if (widget.showExitOnClose && !_lifetimeExitShown) {
        final alreadyShown = await SharPreferences.getBoolean(
                'onetime_onboarding_exit_shown') ??
            false;
        if (!alreadyShown) {
          await _loadExitLifetimeProduct();
          if (!mounted) return;
          if (_lifetimeExitReady) {
            await SharPreferences.setBoolean(
                'onetime_onboarding_exit_shown', true);
            if (!mounted) return;
            setState(() {
              _lifetimeExitShown = true;
              _lifetimeExitVisible = true;
            });
            unawaited(MixpanelAnalyticsService.trackExitOfferShown(
              type: 'lifetime',
              paywallType: _mpPaywallType,
              intentAnswer: widget.onboardingIntent ?? '',
            ));
            return;
          }
          debugPrint('Lifetime exit offer skipped (no store offer price)');
        }
      }
      await _navigateAwayFromPaywall();
    } finally {
      _exitDismissBusy = false;
    }
  }

  ProductDetails? _onboardingLifetimeProduct() {
    for (final product in _products) {
      if (BibleInfo.isExitOfferLifetimeProductId(product.id)) continue;
      if (product.id == widget.lifeTimePlan ||
          _isLifetimeProductId(product.id)) {
        return product;
      }
    }
    return null;
  }

  /// Pop-up CTA: buys the exit-offer Lifetime product (never the main one).
  Future<void> _claimOnboardingLifetimeExit() async {
    final product = _exitLifetimeProduct;
    if (product == null) return;
    unawaited(MixpanelAnalyticsService.trackExitOfferClaimed(
      type: 'lifetime',
      paywallType: _mpPaywallType,
      intentAnswer: widget.onboardingIntent ?? '',
    ));
    await _buyProduct(product);
  }

  /// Close "x" or "No thanks": free app. The offer is not shown again.
  Future<void> _declineOnboardingLifetimeExit() async {
    unawaited(MixpanelAnalyticsService.trackExitOfferDeclined(
      type: 'lifetime',
      paywallType: _mpPaywallType,
      intentAnswer: widget.onboardingIntent ?? '',
    ));
    await _navigateAwayFromPaywall();
  }

  String get _lifetimeExitSubtitle {
    final lead = widget.onboardingIntent == 'study'
        ? 'Keep studying, keep understanding.'
        : 'Keep growing in the Word.';
    return '$lead This price is shown only once.';
  }

  Widget _paywallCornerClose(VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.78),
            border: Border.all(
              color: const Color(0xFF6B5A44).withValues(alpha: 0.35),
            ),
          ),
          child: const Icon(
            Icons.close,
            size: 16,
            color: Color(0xB33A2B18),
          ),
        ),
      ),
    );
  }

  /// Exit offer pop-up for the one-time paywall (30% off Lifetime).
  Widget _buildOnboardingLifetimeExit() {
    final offer = _exitLifetimeProduct;
    final main = _onboardingLifetimeProduct();
    final now = offer?.price ?? '';
    final was = main?.price ?? '';
    var pct = 0;
    if (offer != null && main != null && main.rawPrice > 0) {
      pct = (((main.rawPrice - offer.rawPrice) / main.rawPrice) * 100).round();
    }
    return ExitOfferPopup(
      badge: '✦ One-time offer',
      headlineStart: 'Wait, take ',
      headlineAccent: '$pct% off',
      headlineEnd: '\nLifetime Access.',
      subLine: _lifetimeExitSubtitle,
      cardTitle: 'Lifetime Access',
      wasPrice: was,
      nowPrice: now,
      priceSuffix: 'one time',
      cardNote: 'Includes 5,000 AI credits',
      chips: const ['Understand verses', 'Connection Paths', 'Ad-free'],
      ctaLabel: 'Unlock Lifetime for $now',
      finePrint: 'One payment · No subscription · Yours forever',
      onClaim: offer == null ? null : _claimOnboardingLifetimeExit,
      onClose: _declineOnboardingLifetimeExit,
      onDecline: _declineOnboardingLifetimeExit,
    );
  }

  /// Green line under the CTA on the one-time paywall: (bold part, rest).
  /// The per-month figures and the saving are calculated from store prices;
  /// a figure that cannot be calculated is left out.
  (String, String) get _oneTimeValueParts {
    if (_products.isEmpty ||
        selectedindex < 0 ||
        selectedindex >= _products.length) {
      return ('', '');
    }
    final sel = _products[selectedindex];
    if (_isLifetimeProductId(sel.id)) {
      return (BibleInfo.paywallOfferLabel, ' · Pay once, yours forever');
    }
    if (_isSixMonthProductId(sel.id)) {
      final perMonth = paywallMoneyLike(sel, sel.rawPrice / 6);
      return perMonth == null
          ? ('', 'One payment, no renewal')
          : ('Just $perMonth a month', ' · One payment, no renewal');
    }
    final perMonth = paywallMoneyLike(sel, sel.rawPrice / 12);
    int? save;
    for (final p in _products) {
      if (_isSixMonthProductId(p.id) && p.rawPrice > 0 && sel.rawPrice > 0) {
        final pct = (1 - (sel.rawPrice / 12) / (p.rawPrice / 6)) * 100;
        if (pct >= 1 && pct < 100) save = pct.round();
        break;
      }
    }
    final saveText = save == null ? '' : 'Save $save% vs 6 Months';
    if (perMonth == null) return ('', saveText);
    return (
      'Just $perMonth a month',
      saveText.isEmpty ? '' : ' · $saveText',
    );
  }

  Widget _buildOneTimeValueLine() {
    final parts = _oneTimeValueParts;
    if (parts.$1.isEmpty && parts.$2.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFE8F1E3),
          borderRadius: BorderRadius.circular(10),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text.rich(
            TextSpan(
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: Color(0xFF3A3226),
              ),
              children: [
                TextSpan(
                  text: parts.$1,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF2F6B2A),
                  ),
                ),
                TextSpan(text: parts.$2),
              ],
            ),
            maxLines: 1,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }

  Future<void> _openLegalUrl(String url) async {
    final uri = Uri.parse(url);
    if (!await canLaunchUrl(uri)) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Get exit offer from API response with fallback to constant data
  Future<GetAudioModelDataSubFields?> _getExitOfferFromApi(
      DashBoardController controller) async {
    try {
      debugPrint('🔍 Checking exit offer in API response...');

      // First try to get from controller's audioData
      GetAudioModel? apiData = controller.audioData.value;
      List<GetAudioModelDataSubFields?>? subFields = apiData.data?.subFields;

      // If controller data is empty, try loading from cached SharedPreferences
      if (subFields == null || subFields.isEmpty) {
        debugPrint(
            '⚠️ Controller audioData is empty, trying to load from cache...');
        try {
          final prefs = await SharedPreferences.getInstance();
          final cachedJson = prefs.getString('cached_api_response');

          if (cachedJson != null && cachedJson.isNotEmpty) {
            debugPrint('📦 Found cached API response, parsing...');
            final jsonData = jsonDecode(cachedJson);
            apiData = GetAudioModel.fromJson(jsonData);
            subFields = apiData.data?.subFields;
            debugPrint('✅ Loaded API data from cache successfully');
          } else {
            debugPrint(
                '⚠️ No cached API response found, trying to load API directly...');
            // Try to load API directly if cache doesn't exist
            try {
              final loadedData = await getMusicDetails();
              if (loadedData != null && loadedData.data != null) {
                debugPrint('✅ Successfully loaded API data directly');
                // Cache it for future use
                final jsonString = jsonEncode(loadedData.toJson());
                await prefs.setString('cached_api_response', jsonString);
                // Update controller's data
                controller.audioData.value = loadedData;
                apiData = loadedData;
                subFields = loadedData.data?.subFields;
                debugPrint('✅ API data cached and controller updated');
              } else {
                debugPrint('⚠️ API returned null data');
              }
            } catch (apiError) {
              debugPrint('❌ Error loading API directly: $apiError');
            }
          }
        } catch (cacheError) {
          debugPrint('❌ Error loading from cache: $cacheError');
        }
      }

      debugPrint('📊 SubFields count: ${subFields?.length ?? 0}');

      // Prefer GetappInfo field_num 8 (Exit Offer Yearly), then prefs id.
      final byField = BibleInfo.findExitOfferSubField(subFields);
      if (byField != null) {
        debugPrint(
            '✅ Exit offer field_num 8 / match: ${byField.identifier}');
        return byField;
      }

      final exitOfferId = await SharPreferences.getString('exitOfferPlan') ??
          BibleInfo.exitOfferPlanid;

      if (subFields != null && subFields.isNotEmpty) {
        for (var field in subFields) {
          debugPrint('📋 Field identifier: ${field?.identifier}');
          if (field?.identifier == exitOfferId) {
            debugPrint('✅ Exit offer found!');
            return field;
          }
        }
        debugPrint('⚠️ Exit offer identifier not found in subFields');
      } else {
        debugPrint('⚠️ No subFields found in API response');
      }

      // Fallback to constant Exit Offer Yearly (field_num 8 id)
      debugPrint(
          '⚠️ Exit offer not found in API/cache, using constant data as fallback');
      try {
        final fallbackExitOffer = GetAudioModelDataSubFields(
          identifier: BibleInfo.exitOfferPlanid,
          item_1: "Exit Offer Yearly",
          item_2: "",
          value: "25",
        );
        debugPrint('✅ Created fallback exit offer with constant data');
        return fallbackExitOffer;
      } catch (e) {
        debugPrint('❌ Error creating fallback exit offer: $e');
      }

      debugPrint('❌ Exit offer not found and fallback failed');
      return null;
    } catch (e) {
      debugPrint('❌ Error getting exit offer from API: $e');
      try {
        final fallbackExitOffer = GetAudioModelDataSubFields(
          identifier: BibleInfo.exitOfferPlanid,
          item_1: "Exit Offer Yearly",
          item_2: "",
          value: "25",
        );
        debugPrint('✅ Created fallback exit offer after error');
        return fallbackExitOffer;
      } catch (fallbackError) {
        debugPrint(
            '❌ Error creating fallback exit offer after error: $fallbackError');
        return null;
      }
    }
  }

  /// Static helper to get exit offer (for showing on Home without SubscriptionScreen instance)
  static Future<GetAudioModelDataSubFields?> getExitOfferFromApiStatic(
      DashBoardController controller) async {
    try {
      GetAudioModel? apiData = controller.audioData.value;
      List<GetAudioModelDataSubFields?>? subFields = apiData.data?.subFields;

      if (subFields == null || subFields.isEmpty) {
        try {
          final prefs = await SharedPreferences.getInstance();
          final cachedJson = prefs.getString('cached_api_response');
          if (cachedJson != null && cachedJson.isNotEmpty) {
            final jsonData = jsonDecode(cachedJson);
            apiData = GetAudioModel.fromJson(jsonData);
            subFields = apiData.data?.subFields;
          } else {
            try {
              final loadedData = await getMusicDetails();
              if (loadedData != null && loadedData.data != null) {
                final jsonString = jsonEncode(loadedData.toJson());
                await prefs.setString('cached_api_response', jsonString);
                controller.audioData.value = loadedData;
                apiData = loadedData;
                subFields = loadedData.data?.subFields;
              }
            } catch (_) {}
          }
        } catch (_) {}
      }

      final byField = BibleInfo.findExitOfferSubField(subFields);
      if (byField != null) return byField;

      final exitOfferId = await SharPreferences.getString('exitOfferPlan') ??
          BibleInfo.exitOfferPlanid;

      if (subFields != null && subFields.isNotEmpty) {
        for (var field in subFields) {
          if (field?.identifier == exitOfferId) return field;
        }
      }

      return GetAudioModelDataSubFields(
        identifier: BibleInfo.exitOfferPlanid,
        item_1: "Exit Offer Yearly",
        item_2: "",
        value: "25",
      );
    } catch (e) {
      debugPrint('getExitOfferFromApiStatic error: $e');
      return GetAudioModelDataSubFields(
        identifier: BibleInfo.exitOfferPlanid,
        item_1: "Exit Offer Yearly",
        item_2: "",
        value: "25",
      );
    }
  }

  /// Show exit offer bottom sheet
  void _showExitOfferBottomSheet(GetAudioModelDataSubFields exitOffer) async {
    // Prevent showing exit offer multiple times
    if (_isExitOfferShowing) {
      debugPrint(
          '⚠️ Exit offer bottom sheet is already showing, skipping duplicate call');
      return;
    }

    // Mark that exit offer is showing immediately to prevent duplicate calls
    _isExitOfferShowing = true;
    unawaited(MixpanelAnalyticsService.trackExitOfferShown(
      type: 'gift',
      paywallType: _mpPaywallType,
      intentAnswer: widget.onboardingIntent ?? '',
    ));

    final screenWidth = MediaQuery.of(context).size.width;

    // Debug log for exit offer content
    debugPrint(
        'Exit offer full data -> identifier: ${exitOffer.identifier}, item1: ${exitOffer.item_1}, item2: ${exitOffer.item_2}, value: ${exitOffer.value}');

    // Debug log for all product prices
    try {
      final productSummaries = _products
          .map((p) => '${p.id}: ${p.price.isNotEmpty ? p.price : 'n/a'}')
          .join(' | ');
      debugPrint('Available products -> $productSummaries');
    } catch (e) {
      debugPrint('Error logging products: $e');
    }

    // Calculate remaining countdown based on first shown time
    int remainingSeconds = 600; // 10 minutes default
    try {
      final stored =
          await SharPreferences.getString('exit_offer_first_shown_time');
      if (stored != null && stored.isNotEmpty) {
        final firstShown = DateTime.parse(stored);
        final diffSeconds = DateTime.now().difference(firstShown).inSeconds;
        remainingSeconds = (600 - diffSeconds).clamp(0, 600);
      }
    } catch (_) {}

    final initialMinutes = remainingSeconds ~/ 60;
    final initialSeconds = remainingSeconds % 60;

    // Fetch exit offer product from store using the identifier BEFORE showing bottom sheet
    String exitOfferPrice = "\$24.99"; // Fallback
    String originalLifetimePrice = "\$24.99"; // Fallback

    try {
      // Get the exit offer product ID from the API response
      final exitOfferProductId = exitOffer.identifier;

      if (exitOfferProductId == null || exitOfferProductId.isEmpty) {
        debugPrint(
            '⚠️ Exit offer product ID is null or empty, using lifetime product');
        // Use lifetime product as fallback
        try {
          final lifetimeProduct = _products.firstWhere(
            (product) => product.id == widget.lifeTimePlan,
            orElse: () =>
                _products.isNotEmpty ? _products.first : null as ProductDetails,
          );
          if (lifetimeProduct != null && lifetimeProduct.price.isNotEmpty) {
            exitOfferPrice = lifetimeProduct.price;
            _exitOfferProduct = lifetimeProduct; // Store for purchase
          }
        } catch (e) {
          debugPrint('⚠️ Error getting lifetime product: $e');
        }
      } else {
        debugPrint('🔍 Fetching exit offer product: $exitOfferProductId');

        // Query the exit offer product from the store
        final Set<String> exitOfferIds = {exitOfferProductId};
        final ProductDetailsResponse exitOfferResponse =
            await PaywallPreloadService.queryProductsOncePerSession(
                exitOfferIds);

        if (exitOfferResponse.productDetails.isNotEmpty) {
          final exitOfferProduct = exitOfferResponse.productDetails.first;
          _exitOfferProduct = exitOfferProduct; // Store for purchase
          exitOfferPrice = exitOfferProduct.price;
          debugPrint('✅ Exit offer product loaded: ${exitOfferProduct.id}');
          debugPrint('💰 EXIT OFFER PRICE: $exitOfferPrice');
        } else {
          debugPrint(
              '⚠️ Exit offer product not found in store, using lifetime product');
          if (exitOfferResponse.error != null) {
            debugPrint('❌ Error: ${exitOfferResponse.error}');
          }
          // Fallback to lifetime product
          try {
            final lifetimeProduct = _products.firstWhere(
              (product) => product.id == widget.lifeTimePlan,
              orElse: () => _products.isNotEmpty
                  ? _products.first
                  : null as ProductDetails,
            );
            if (lifetimeProduct != null && lifetimeProduct.price.isNotEmpty) {
              exitOfferPrice = lifetimeProduct.price;
              _exitOfferProduct = lifetimeProduct; // Store for purchase
            }
          } catch (e) {
            debugPrint('⚠️ Error getting lifetime product as fallback: $e');
          }
        }
      }

      // Get original lifetime product price for comparison
      try {
        final lifetimeProduct = _products.firstWhere(
          (product) => product.id == widget.lifeTimePlan,
          orElse: () =>
              _products.isNotEmpty ? _products.first : null as ProductDetails,
        );
        if (lifetimeProduct != null && lifetimeProduct.price.isNotEmpty) {
          originalLifetimePrice = lifetimeProduct.price;
          debugPrint('📊 Original Lifetime Price: $originalLifetimePrice');
        }
      } catch (e) {
        debugPrint('⚠️ Error getting original lifetime product price: $e');
      }

      // Print exit offer details
      debugPrint(
          '📊 Exit Offer Data - identifier: ${exitOffer.identifier}, item_1: ${exitOffer.item_1}, item_2: ${exitOffer.item_2}, discount_value: ${exitOffer.value}');
      debugPrint('💰 Final Exit Offer Price: $exitOfferPrice');
      debugPrint('💰 Original Lifetime Price: $originalLifetimePrice');
    } catch (e) {
      debugPrint('❌ Error fetching exit offer product: $e');
      // Fallback to original lifetime product price
      try {
        final lifetimeProduct = _products.firstWhere(
          (product) => product.id == widget.lifeTimePlan,
          orElse: () =>
              _products.isNotEmpty ? _products.first : null as ProductDetails,
        );
        if (lifetimeProduct != null && lifetimeProduct.price.isNotEmpty) {
          exitOfferPrice = lifetimeProduct.price;
          _exitOfferProduct = lifetimeProduct; // Store for purchase
        }
      } catch (e2) {
        debugPrint('❌ Error in fallback: $e2');
      }
    }

    final lifetimePrice = exitOfferPrice;

    if (!mounted) {
      _isExitOfferShowing = false; // Reset flag if widget is not mounted
      return;
    }

    // Show bottom sheet after product is fetched
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible:
          false, // Prevent auto-dismiss on iPad - user must take action
      enableDrag: false,
      builder: (BuildContext context) {
        return _ExitOfferBottomSheetContent(
          exitOffer: exitOffer,
          lifetimePrice: lifetimePrice,
          originalLifetimePrice: originalLifetimePrice,
          screenWidth: screenWidth,
          initialMinutes: initialMinutes,
          initialSeconds: initialSeconds,
          onUnlockPremium: () {
            _isExitOfferShowing = false; // Reset flag when dismissed
            Navigator.of(context).pop();
            _handleExitOfferPurchase();
          },
          onMaybeLater: () {
            _isExitOfferShowing = false; // Reset flag when dismissed
            // Mark cooldown active so home icon can show dot for 10 minutes
            SharPreferences.setBoolean('exit_offer_cooldown_active', true);
            Navigator.of(context).pop();
            _navigateAwayFromPaywall();
          },
        );
      },
    ).whenComplete(() {
      // Reset flag when bottom sheet is dismissed (in case of swipe down or back button)
      _isExitOfferShowing = false;
    });
  }

  /// Handle exit offer purchase (lifetime plan)
  Future<void> _handleExitOfferPurchase() async {
    try {
      // Set startpurches flag to true so purchase can be processed
      await SharPreferences.setBoolean('startpurches', true);

      // Use exit offer product if available, otherwise fallback to regular lifetime product
      ProductDetails? productToPurchase = _exitOfferProduct;

      if (productToPurchase == null) {
        debugPrint(
            '⚠️ Exit offer product not available, using regular lifetime product');
        // Fallback to regular lifetime product
        productToPurchase = _products.firstWhere(
          (product) => product.id == widget.lifeTimePlan,
          orElse: () => _products.first,
        );
      } else {
        debugPrint('✅ Using exit offer product: ${productToPurchase.id}');
      }

      // Trigger purchase
      await _buyProduct(productToPurchase);
    } catch (e) {
      debugPrint('Error handling exit offer purchase: $e');
      Constants.showToast('Unable to process purchase. Please try again.');
    }
  }

  Future<void> _verifyPurchases() async {
    PurchaseDetails? purchase = _hasUserPurchased('');
    if (purchase != null && purchase.status == PurchaseStatus.purchased) {}
  }

  restorePurchaseHandle(
      String productId, String date, DashBoardController controller,
      {BuildContext? context}) async {
    await SharPreferences.setString('OpenAd', '1');
    final dataEarly = await SharPreferences.getBoolean('restorepurches');
    final startFlagEarly = await SharPreferences.getBoolean('startpurches');

    DownloadProvider? downloadProviderEarly;
    if (context != null) {
      downloadProviderEarly =
          Provider.of<DownloadProvider>(context, listen: false);
    } else {
      final getContext = Get.context;
      if (getContext != null) {
        downloadProviderEarly =
            Provider.of<DownloadProvider>(getContext, listen: false);
      }
    }

    // Additive: claim/skip before the existing delay so parallel restores
    // keep the newest transaction (and tier only as a same-date tiebreaker).
    if (dataEarly == true || startFlagEarly == true) {
      // UI only: cover the restore/buy delay before success toast.
      if (startFlagEarly == true && !_buyDaysApplied) {
        EasyLoading.show(status: 'Processing......');
      }
      if (await _shouldSkipRestoreDowngrade(
        productId,
        downloadProviderEarly,
        transactionDate: date,
      )) {
        EasyLoading.dismiss();
        return;
      }
      _claimRestoreCandidate(productId, transactionDate: date);
    }

    final dateTime = _parseRestoreTransactionDate(date) ?? DateTime.now();
    await Future.delayed(Duration(seconds: 2));
    final data = await SharPreferences.getBoolean('restorepurches');
    final startFlag = await SharPreferences.getBoolean('startpurches');
    final successToastMessage =
        (startFlag == true) ? 'Purchase Successful' : 'Restore Success';
    debugPrint(
      "restore data 1 is $data | startFlag=$startFlag | productId=$productId",
    );
    if (data == true || startFlag == true) {
      // Treat Exit Offer product as lifetime plan for premium unlock flow
      final bool isExitOfferLifetime =
          productId.toString().toLowerCase().contains('lifetime.exitoffer') ||
              productId.toString().toLowerCase().contains('exitoffer');

      // Get DownloadProvider to set subscription plan
      DownloadProvider? downloadProvider = downloadProviderEarly;
      if (downloadProvider == null) {
        if (context != null) {
          downloadProvider =
              Provider.of<DownloadProvider>(context, listen: false);
        } else {
          // Try to get from Get.context as fallback
          final getContext = Get.context;
          if (getContext != null) {
            downloadProvider =
                Provider.of<DownloadProvider>(getContext, listen: false);
          }
        }
      }

      // Additive: re-check after delay (newer/higher candidate may have claimed).
      if (await _shouldSkipRestoreDowngrade(
        productId,
        downloadProvider,
        transactionDate: date,
      )) {
        EasyLoading.dismiss();
        return;
      }
      _claimRestoreCandidate(productId, transactionDate: date);

      // Additive: stamp last Buy/Restore product until that plan expires
      // so reinstall Restore keeps 1Y and does not flip to old Lifetime.
      if (startFlag == true || data == true) {
        await _rememberLastIapProduct(productId);
      }

      // Additive: match Lifetime the same way as 1Y/6M helpers (not exact ID only).
      if (_isLifetimeProductId(productId) || isExitOfferLifetime) {
        if (await _shouldSkipRestoreDowngrade(
          productId,
          downloadProvider,
          transactionDate: date,
        )) {
          EasyLoading.dismiss();
          return;
        }
        await controller.disableAd(const Duration(days: 3650012345));
        // Set subscription plan to platinum for lifetime plan
        if (downloadProvider != null) {
          await downloadProvider.setSubscriptionPlan('platinum');
        }
        await Future.delayed(Duration(seconds: 1));
        EasyLoading.dismiss();
        // StoreKit may report "restored" for already-owned products even in a buy flow.
        // Ensure the milestone wallet bonus is applied once when a buy was initiated.
        if (startFlag == true) {
          await _addLifetimeWalletBonusOnce();
        }
        Constants.showToast(
          successToastMessage,
          startFlag == true ? 1000 : 2000,
        );
        if (startFlag != true) {
          await Future.delayed(const Duration(seconds: 2));
        }
        await SharPreferences.setBoolean('closead', true);
        await _completePaywallSubscriptionNavigation(
          startFlag: startFlag == true,
          lifetimeWalletBonus: startFlag == true,
          invisiblePopSuccess: true,
        );
        return;
      } else if (BibleInfo.isExitOfferYearlyProductId(productId) ||
          _isOneYearProductId(productId)) {
        // Exit yearly: same gold/1Y entitlement; not free-trial UX.
        // Additive: final guard before mutating expiry/plan.
        if (await _shouldSkipRestoreDowngrade(
          productId,
          downloadProvider,
          transactionDate: date,
        )) {
          EasyLoading.dismiss();
          return;
        }
        final dur = DateTime(dateTime.year + 1, dateTime.month, dateTime.day);
        var diff = dur.difference(DateTime.now());
        if (diff.isNegative || diff.inHours < 24) {
          diff = const Duration(days: 366);
        }
        await controller.disableAd(diff);
        // Set subscription plan to gold for one year plan
        if (downloadProvider != null) {
          await downloadProvider.setSubscriptionPlan('gold');
        }
        await Future.delayed(Duration(seconds: 1));
        EasyLoading.dismiss();
        Constants.showToast(
          successToastMessage,
          startFlag == true ? 1000 : 2000,
        );
        if (startFlag != true) {
          await Future.delayed(const Duration(seconds: 2));
        }
        await SharPreferences.setBoolean('closead', true);
        await _completePaywallSubscriptionNavigation(
          startFlag: startFlag == true,
          invisiblePopSuccess: true,
        );
        return;
      } else if (_isTwoYearProductId(productId)) {
        if (await _shouldSkipRestoreDowngrade(
          productId,
          downloadProvider,
          transactionDate: date,
        )) {
          EasyLoading.dismiss();
          return;
        }
        final dur = DateTime(dateTime.year + 2, dateTime.month, dateTime.day);
        var diff = dur.difference(DateTime.now());
        if (diff.isNegative || diff.inHours < 24) {
          diff = const Duration(days: 732);
        }
        await controller.disableAd(diff);
        if (downloadProvider != null) {
          await downloadProvider.setSubscriptionPlan('gold');
        }
        await Future.delayed(Duration(seconds: 1));
        EasyLoading.dismiss();
        Constants.showToast(
          successToastMessage,
          startFlag == true ? 1000 : 2000,
        );
        if (startFlag != true) {
          await Future.delayed(const Duration(seconds: 2));
        }
        await SharPreferences.setBoolean('closead', true);
        await _completePaywallSubscriptionNavigation(
          startFlag: startFlag == true,
          invisiblePopSuccess: true,
        );
        return;
      } else if (BibleInfo.isArOneMonthProductId(productId)) {
        if (await _shouldSkipRestoreDowngrade(
          productId,
          downloadProvider,
          transactionDate: date,
        )) {
          EasyLoading.dismiss();
          return;
        }
        var oneMonthDiff =
            dateTime.add(const Duration(days: 30)).difference(DateTime.now());
        if (oneMonthDiff.isNegative || oneMonthDiff.inHours < 24) {
          oneMonthDiff = const Duration(days: 30);
        }
        await controller.disableAd(oneMonthDiff);
        if (downloadProvider != null) {
          await downloadProvider.setSubscriptionPlan('silver');
        }
        await Future.delayed(Duration(seconds: 1));
        EasyLoading.dismiss();
        Constants.showToast(
          successToastMessage,
          startFlag == true ? 1000 : 2000,
        );
        if (startFlag != true) {
          await Future.delayed(const Duration(seconds: 2));
        }
        await SharPreferences.setBoolean('closead', true);
        await _completePaywallSubscriptionNavigation(
          startFlag: startFlag == true,
          invisiblePopSuccess: true,
        );
        return;
      } else if (_isSixMonthProductId(productId)) {
        if (await _shouldSkipRestoreDowngrade(
          productId,
          downloadProvider,
          transactionDate: date,
        )) {
          EasyLoading.dismiss();
          return;
        }
        await _applySixMonthPremium(controller, anchorDate: dateTime);
        // Set subscription plan to silver for six month plan
        if (downloadProvider != null) {
          await downloadProvider.setSubscriptionPlan('silver');
        }
        await Future.delayed(Duration(seconds: 1));
        EasyLoading.dismiss();
        Constants.showToast(
          successToastMessage,
          startFlag == true ? 1000 : 2000,
        );
        if (startFlag != true) {
          await Future.delayed(const Duration(seconds: 2));
        }
        await SharPreferences.setBoolean('closead', true);
        await _completePaywallSubscriptionNavigation(
          startFlag: startFlag == true,
          invisiblePopSuccess: true,
        );
        return;
      }
    }
    // final InAppPurchaseStoreKitPlatformAddition iosPlatformAddition =
    //     _inAppPurchase
    //         .getPlatformAddition<InAppPurchaseStoreKitPlatformAddition>();
    // await iosPlatformAddition.setDelegate(null);
    // await _subscription?.cancel();

    // await Future.delayed(Duration(seconds: 1));
    // EasyLoading.dismiss();
    // await SharPreferences.setBoolean('closead', true);
    // Get.back();
    // return Get.offAll(() => HomeScreen(
    //       From: "premium",
    //       selectedVerseNumForRead: "",
    //       selectedBookForRead: "",
    //       selectedChapterForRead: "",
    //       selectedBookNameForRead: "",
    //       selectedVerseForRead: "",
    //     ));
  }

  void _listenToPurchaseUpdated(List<PurchaseDetails> purchaseDetailsList,
      DashBoardController controller) {
    // ignore: avoid_function_literals_in_foreach_calls
    purchaseDetailsList.forEach((PurchaseDetails purchaseDetails) async {
      debugPrint("Purchase State: ${purchaseDetails.status}");
      await SharPreferences.setString('OpenAd', '1');
      if (purchaseDetails.status == PurchaseStatus.pending) {
        // UI only: keep Processing...... while store payment is pending.
        // A host that already left the screen must not raise a loader that
        // nothing will dismiss.
        if (!_buyDaysApplied && mounted && !_hostPopped) {
          EasyLoading.show(status: 'Processing......');
        }
      } else {
        // Cancel loading timeout timer when purchase completes (success or error)
        _loadingTimeoutTimer?.cancel();

        // The store answered this screen's buy. A screen that already closed
        // stops listening now; this event is still handled to the end below.
        if (_buyRequested &&
            (purchaseDetails.productID.isEmpty ||
                _isPendingBuyProduct(purchaseDetails.productID))) {
          _buyResultSeen = true;
          if (_lingeringListeners.contains(this)) _stopPurchaseListener();
        }

        if (purchaseDetails.status == PurchaseStatus.error) {
          debugPrint('Error: ${purchaseDetails.error}');
          DebugConsole.log(" purchases error - $purchaseDetails");
          final errCode =
              purchaseDetails.error?.code.toLowerCase() ?? '';
          final errMsg =
              (purchaseDetails.error?.message ?? '').toLowerCase();
          String reason = MixpanelEnums.failUnknown;
          if (errCode.contains('cancel') || errMsg.contains('cancel')) {
            reason = MixpanelEnums.failUserCancelled;
          } else if (errMsg.contains('network') ||
              errCode.contains('network')) {
            reason = MixpanelEnums.failNetwork;
          } else if (errMsg.contains('declin') ||
              errMsg.contains('payment')) {
            reason = MixpanelEnums.failPaymentDeclined;
          }
          unawaited(MixpanelAnalyticsService.trackPurchaseFailed(
            planId: purchaseDetails.productID,
            paywallId: _mpPaywallId,
            trigger: _mpTrigger,
            isTrial: _mpPriceMeta(purchaseDetails.productID).isTrial,
            failureReason: reason,
          ));
          // Reset userTap on error
          if (mounted) {
            EasyLoading.dismiss();
            setState(() {
              userTap = false;
            });
            _popInvisiblePurchaseHost(false);
          }
        } else if (purchaseDetails.status == PurchaseStatus.purchased ||
            purchaseDetails.status == PurchaseStatus.restored) {
          final restoreFlag =
              await SharPreferences.getBoolean('restorepurches');
          final startFlag = await SharPreferences.getBoolean('startpurches');
          // Buy only: apply the tapped plan. Restore only if user tapped Restore.
          final isBuyIntent = restoreFlag != true &&
              (startFlag == true || widget.autoStartSelectedPlanPurchase);
          final matchesBuy =
              _isPendingBuyProduct(purchaseDetails.productID);
          final applyProductId = matchesBuy
              ? purchaseDetails.productID
              : (_pendingBuyProductId ?? purchaseDetails.productID);
          final treatAsBuy = isBuyIntent && _pendingBuyProductId != null;
          // Leftover restored before the Buy sheet must not grant / navigate Home
          // (Exit Claim was showing Premium Unlocked under Apple's sheet).
          // Invisible host (main + exit): still apply if pending matches even
          // when resume/abandon cleared `_buySheetStarted` before StoreKit replied.
          final pendingInvisibleBuy = widget.invisiblePurchaseHost &&
              _pendingBuyProductId != null &&
              matchesBuy;
          // Card 2245: same for the visible paywall. A fresh "purchased" for
          // the plan this screen asked to buy is a real purchase, even when
          // the loader was already cleared while the App Store was slow.
          final lateVisibleBuy = !widget.invisiblePurchaseHost &&
              _buyRequested &&
              matchesBuy &&
              purchaseDetails.status == PurchaseStatus.purchased;
          final canApplyBuy = treatAsBuy &&
              matchesBuy &&
              (_buySheetStarted || pendingInvisibleBuy || lateVisibleBuy);
          if (canApplyBuy &&
              Platform.isIOS &&
              (purchaseDetails.status == PurchaseStatus.purchased ||
                  purchaseDetails.status == PurchaseStatus.restored)) {
            if (_buyDaysApplied) {
              if (purchaseDetails.pendingCompletePurchase) {
                await InAppPurchase.instance.completePurchase(purchaseDetails);
              }
              return;
            }
            _buyDaysApplied = true;
            _markBuyApplying();
            final data1 = true;
            debugPrint("purchase data 5 is $data1 apply=$applyProductId");
            if (data1 == true) {
              _loadingTimeoutTimer?.cancel();
              // Exit-only UI timing: skip multi-second Processing waits after Apple OK.
              // Main Month/Year/Lifetime paths below are unchanged.
              final exitProductId =
                  BibleInfo.isExitOfferYearlyProductId(_pendingBuyProductId ?? '')
                      ? _pendingBuyProductId!
                      : applyProductId;
              if (BibleInfo.isExitOfferYearlyProductId(exitProductId)) {
                await _finishExitOfferYearlyBuyUiFast(
                  purchaseDetails: purchaseDetails,
                  controller: controller,
                  productId: exitProductId,
                );
                return;
              }
              // Invisible hosts (main paywall, milestone, out-of-credits
              // sheet): no multi-second waits after Apple OK.
              // Card 2245: the Lifetime exit pop-up buys on the visible
              // paywall. It takes the same fast finish, so the reading screen
              // opens straight after Apple's success.
              if ((widget.invisiblePurchaseHost ||
                      BibleInfo.isExitOfferLifetimeProductId(applyProductId)) &&
                  await _finishHostBuyUiFast(
                    purchaseDetails: purchaseDetails,
                    controller: controller,
                    productId: applyProductId,
                  )) {
                return;
              }
              // Keep UI busy until "Purchase Successful" — payment sheet
              // can leave a gap after the buy-tap loader times out.
              EasyLoading.show(status: 'Processing......');
              if (Platform.isIOS) {
                //  var response =
                http.post(
                  Uri.parse(kDebugMode
                      ? 'https://sandbox.itunes.apple.com/verifyReceipt'
                      : 'https://buy.itunes.apple.com/verifyReceipt'),
                  headers: {
                    'Accept': 'application/json',
                    'Content-Type': 'application/json',
                  },
                  body: jsonEncode({
                    'receipt-data':
                        purchaseDetails.verificationData.localVerificationData,
                    'exclude-old-transactions': true,
                    'password': controller.sharedSecret
                  }),
                );

                // DebugConsole.log(
                //     "  purchases sucess frist : ${purchaseDetails.purchaseID}-productId:${purchaseDetails.productID}-date:${DateTime.now()} - ${response.body}");

                // final data = parseHtmlAndExtractJson(response.body);
                await Future.delayed(Duration(seconds: 1));
                // DebugConsole.log(" purchases sucess - $data");
                await _awaitPurchaseStep(purchaseSubmit(
                    receiptData:
                        '${purchaseDetails.purchaseID}-productId:${purchaseDetails.productID}-date:${DateTime.now()}'));
                await SharPreferences.setBoolean("downloadreward", true);
                // Additive: remember Buy product across reinstall Restore.
                await _rememberLastIapProduct(
                  BibleInfo.isArOneMonthProductId(_pendingBuyProductId ?? '')
                      ? _pendingBuyProductId!
                      : applyProductId,
                );
                await Future.delayed(Duration(seconds: 1));
                if (BibleInfo.isArOneMonthProductId(applyProductId) ||
                    BibleInfo.isArOneMonthProductId(
                        _pendingBuyProductId ?? '')) {
                  await controller.disableAd(const Duration(days: 30));
                  DownloadProvider? downloadProvider = _myProvider;
                  downloadProvider ??= context.mounted
                      ? Provider.of<DownloadProvider>(context, listen: false)
                      : null;
                  if (downloadProvider == null) {
                    final getContext = Get.context;
                    if (getContext != null) {
                      downloadProvider = Provider.of<DownloadProvider>(
                          getContext,
                          listen: false);
                    }
                  }
                  if (downloadProvider != null) {
                    await downloadProvider.setSubscriptionPlan('silver');
                  }
                  await Future.delayed(Duration(seconds: 2));
                  if (Platform.isIOS) {
                    await _awaitPurchaseStep(
                        _inAppPurchase.completePurchase(purchaseDetails));
                  }
                  EasyLoading.dismiss();
                  Constants.showToast('Purchase Successful');
                  await SharPreferences.setBoolean('closead', true);
                  debugPrint("restore data 2 (ar 1 month)");
                  await _navigateAfterNonLifetimePurchaseSuccess();
                  return;
                } else if (_isSixMonthProductId(applyProductId)) {
                  await _applySixMonthPremium(controller);
                  DownloadProvider? downloadProvider = _myProvider;
                  downloadProvider ??= context.mounted
                      ? Provider.of<DownloadProvider>(context, listen: false)
                      : null;
                  if (downloadProvider == null) {
                    final getContext = Get.context;
                    if (getContext != null) {
                      downloadProvider = Provider.of<DownloadProvider>(
                          getContext,
                          listen: false);
                    }
                  }
                  if (downloadProvider != null) {
                    await downloadProvider.setSubscriptionPlan('silver');
                  }
                  await Future.delayed(Duration(seconds: 2));
                  // Complete the purchase for iOS - critical to prevent infinite loading
                  if (Platform.isIOS) {
                    await _awaitPurchaseStep(
                        _inAppPurchase.completePurchase(purchaseDetails));
                  }
                  EasyLoading.dismiss();
                  Constants.showToast('Purchase Successful');
                  await SharPreferences.setBoolean('closead', true);
                  debugPrint("restore data 2");
                  await _navigateAfterNonLifetimePurchaseSuccess();
                  return;
                } else if (_isOneYearProductId(applyProductId)) {
                  await controller.disableAd(const Duration(days: 366));
                  DownloadProvider? downloadProvider = _myProvider;
                  downloadProvider ??= context.mounted
                      ? Provider.of<DownloadProvider>(context, listen: false)
                      : null;
                  if (downloadProvider == null) {
                    final getContext = Get.context;
                    if (getContext != null) {
                      downloadProvider = Provider.of<DownloadProvider>(
                          getContext,
                          listen: false);
                    }
                  }
                  if (downloadProvider != null) {
                    await downloadProvider.setSubscriptionPlan('gold');
                  }
                  await Future.delayed(Duration(seconds: 2));
                  // Complete the purchase for iOS - critical to prevent infinite loading
                  if (Platform.isIOS) {
                    await _awaitPurchaseStep(
                        _inAppPurchase.completePurchase(purchaseDetails));
                  }
                  EasyLoading.dismiss();
                  Constants.showToast('Purchase Successful');
                  await SharPreferences.setBoolean('closead', true);
                  debugPrint("restore data 3 ");
                  await _navigateAfterNonLifetimePurchaseSuccess();
                  return;
                } else if (_isTwoYearProductId(applyProductId)) {
                  await controller.disableAd(const Duration(days: 732));
                  DownloadProvider? downloadProvider = _myProvider;
                  downloadProvider ??= context.mounted
                      ? Provider.of<DownloadProvider>(context, listen: false)
                      : null;
                  if (downloadProvider == null) {
                    final getContext = Get.context;
                    if (getContext != null) {
                      downloadProvider = Provider.of<DownloadProvider>(
                          getContext,
                          listen: false);
                    }
                  }
                  if (downloadProvider != null) {
                    await downloadProvider.setSubscriptionPlan('gold');
                  }
                  await Future.delayed(Duration(seconds: 2));
                  if (Platform.isIOS) {
                    await _awaitPurchaseStep(
                        _inAppPurchase.completePurchase(purchaseDetails));
                  }
                  EasyLoading.dismiss();
                  Constants.showToast('Purchase Successful');
                  await SharPreferences.setBoolean('closead', true);
                  debugPrint("restore data 3b (2 year)");
                  await _navigateAfterNonLifetimePurchaseSuccess();
                  return;
                } else if (_isLifetimeProductId(applyProductId) ||
                    applyProductId == widget.lifeTimePlan) {
                  await controller.disableAd(const Duration(days: 3650012345));
                  // Set subscription plan to platinum for lifetime plan
                  DownloadProvider? downloadProvider = _myProvider;
                  if (downloadProvider == null) {
                    // Try to get from Get.context as fallback
                    final getContext = Get.context;
                    if (getContext != null) {
                      downloadProvider = Provider.of<DownloadProvider>(
                          getContext,
                          listen: false);
                    }
                  }
                  if (downloadProvider != null) {
                    await downloadProvider.setSubscriptionPlan('platinum');
                  }
                  await Future.delayed(Duration(seconds: 2));
                  // Complete the purchase for iOS - critical to prevent infinite loading
                  if (Platform.isIOS) {
                    await _awaitPurchaseStep(
                        _inAppPurchase.completePurchase(purchaseDetails));
                  }
                  EasyLoading.dismiss();
                  await _addLifetimeWalletBonusOnce();
                  Constants.showToast('Purchase Successful');
                  await SharPreferences.setBoolean('closead', true);
                  debugPrint("restore data 4 ");
                  await _finishAfterLifetimePurchaseSuccess();
                  return;
                } else {
                  // Check if this is exit offer purchase
                  final exitOfferId =
                      await SharPreferences.getString('exitOfferPlan') ??
                          BibleInfo.exitOfferPlanid;
                  if (purchaseDetails.productID == exitOfferId ||
                      (_exitOfferProduct != null &&
                          purchaseDetails.productID == _exitOfferProduct!.id)) {
                    // Exit Offer Yearly → gold/1Y; legacy lifetime exit → platinum.
                    final exitIdLower =
                        purchaseDetails.productID.toLowerCase();
                    final isYearlyExit = exitIdLower.contains('oneyear') ||
                        (exitIdLower.contains('year') &&
                            !exitIdLower.contains('lifetime'));
                    DownloadProvider? downloadProvider = _myProvider;
                    if (downloadProvider == null) {
                      final getContext = Get.context;
                      if (getContext != null) {
                        downloadProvider = Provider.of<DownloadProvider>(
                            getContext,
                            listen: false);
                      }
                    }
                    if (isYearlyExit) {
                      await controller.disableAd(const Duration(days: 366));
                      if (downloadProvider != null) {
                        await downloadProvider.setSubscriptionPlan('gold');
                      }
                    } else {
                      await controller
                          .disableAd(const Duration(days: 3650012345));
                      if (downloadProvider != null) {
                        await downloadProvider.setSubscriptionPlan('platinum');
                      }
                    }
                    await Future.delayed(Duration(seconds: 2));
                    if (Platform.isIOS) {
                      await _awaitPurchaseStep(
                          _inAppPurchase.completePurchase(purchaseDetails));
                    }
                    EasyLoading.dismiss();
                    await _addLifetimeWalletBonusOnce();
                    Constants.showToast('Purchase Successful');
                    await SharPreferences.setBoolean('closead', true);
                    debugPrint(
                        "exit offer purchase success - redirecting to home");
                    if (isYearlyExit) {
                      await _completePaywallSubscriptionNavigation(
                        startFlag: true,
                        invisiblePopSuccess: true,
                      );
                    } else {
                      await _finishAfterLifetimePurchaseSuccess();
                    }
                    return;
                  } else {
                    // Fallback: If product ID doesn't match any known plan, treat as lifetime purchase
                    // This ensures loader stops and redirects even for unexpected product IDs
                    debugPrint(
                        "Unknown product ID: ${purchaseDetails.productID}, treating as lifetime purchase");
                    await controller
                        .disableAd(const Duration(days: 3650012345));
                    await Future.delayed(Duration(seconds: 2));
                    // Complete the purchase for iOS - critical to prevent infinite loading
                    if (Platform.isIOS) {
                      await _awaitPurchaseStep(
                          _inAppPurchase.completePurchase(purchaseDetails));
                    }
                    EasyLoading.dismiss();
                    await _addLifetimeWalletBonusOnce();
                    Constants.showToast('Purchase Successful');
                    await SharPreferences.setBoolean('closead', true);
                    debugPrint(
                        "purchase success (fallback) - redirecting to home");
                    await _finishAfterLifetimePurchaseSuccess();
                    return;
                  }
                }
              }
            }
          } else if (purchaseDetails.status == PurchaseStatus.restored) {
            // UI only: Buy flow often returns "restored" on iOS — keep
            // Processing...... until Purchase Successful (don't clear gap).
            if (startFlag == true && !_buyDaysApplied) {
              _loadingTimeoutTimer?.cancel();
              EasyLoading.show(status: 'Processing......');
            } else if (!_restoreCollecting) {
              // Additive: keep Restoring… loader while collecting StoreKit products.
              EasyLoading.dismiss();
            }
            debugPrint("restore data 5 is $restoreFlag");

            if (restoreFlag == true) {
              // Restore only when the user tapped Restore.
              if (_shouldShowRestoreDialog &&
                  _pendingRestoreProductId == purchaseDetails.productID) {
                if (mounted) {
                  await _showRestoreDialogForRestoredPurchase(
                      purchaseDetails, controller);
                }
                _shouldShowRestoreDialog = false;
                _pendingRestoreProductId = null;
              } else if (mounted) {
                _handleRestore(purchaseDetails, controller);
              }
            } else if (canApplyBuy && matchesBuy) {
              // Android Buy delivered as restored: apply only the tapped plan.
              if (mounted) {
                _handleRestore(purchaseDetails, controller);
              }
            } else if (treatAsBuy) {
              // Exit Claim: restored after host abandon — apply, don't skip.
              if (pendingInvisibleBuy &&
                  !_buyDaysApplied &&
                  BibleInfo.isExitOfferYearlyProductId(
                      purchaseDetails.productID)) {
                _buyDaysApplied = true;
                _markBuyApplying();
                _loadingTimeoutTimer?.cancel();
                await _finishExitOfferYearlyBuyUiFast(
                  purchaseDetails: purchaseDetails,
                  controller: controller,
                  productId: purchaseDetails.productID,
                );
                return;
              }
              debugPrint(
                'Buy: skip leftover restore ${purchaseDetails.productID}',
              );
              if (purchaseDetails.pendingCompletePurchase) {
                await InAppPurchase.instance.completePurchase(purchaseDetails);
              }
              if (startFlag == true && !_buyDaysApplied) {
                EasyLoading.dismiss();
              }
            }
          }
        } else if (purchaseDetails.pendingCompletePurchase) {
          await InAppPurchase.instance.completePurchase(purchaseDetails);
          EasyLoading.dismiss();
          if (purchaseDetails.status == PurchaseStatus.canceled) {
            if (mounted) {
              setState(() {
                userTap = false;
              });
            }
            _popInvisiblePurchaseHost(false);
          }
        } else if (purchaseDetails.status == PurchaseStatus.canceled) {
          EasyLoading.dismiss();
          unawaited(MixpanelAnalyticsService.trackPurchaseFailed(
            planId: purchaseDetails.productID.isNotEmpty
                ? purchaseDetails.productID
                : (_pendingBuyProductId ?? ''),
            paywallId: _mpPaywallId,
            trigger: _mpTrigger,
            isTrial: _mpPriceMeta(
              purchaseDetails.productID.isNotEmpty
                  ? purchaseDetails.productID
                  : (_pendingBuyProductId ?? ''),
            ).isTrial,
            failureReason: MixpanelEnums.failUserCancelled,
          ));
          if (widget.invisiblePurchaseHost) {
            if (mounted) {
              setState(() {
                userTap = false;
              });
              _popInvisiblePurchaseHost(false);
            }
          } else {
            // User closed Apple's sheet: not an error. Release the tap lock
            // so another plan can be chosen straight away.
            if (mounted) {
              setState(() {
                userTap = false;
              });
            }

            // Check if this is the first time showing paywall and user canceled
            await _checkAndShowExitOffer(controller);
          }
        }
      }
    });
  }

  _initialize() async {
    await SharPreferences.setBoolean('closead', false);
    await SharPreferences.setString('OpenAd', '1');
    if (widget.autoStartSelectedPlanPurchase) {
      _pendingBuyProductId ??=
          _productIdForPlanSlot(widget.initialSelectedPlanIndex ?? 1);
      await SharPreferences.setBoolean('startpurches', true);
      await SharPreferences.setBoolean('restorepurches', false);
    } else if (widget.autoStartRestore) {
      await SharPreferences.setBoolean('restorepurches', true);
      await SharPreferences.setBoolean('startpurches', false);
    } else {
      await SharPreferences.setBoolean('restorepurches', false);
      await SharPreferences.setBoolean('startpurches', false);
    }

    // Provider.of<DownloadProvider>(context, listen: false).disableAd();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _myProvider = Provider.of<DownloadProvider>(context, listen: false);
      _myProvider?.disableAd();
    });
    if (mounted) {
      setState(() {
        isPurchaseLoading = true;
      });
    }

    // Check if preloaded data is available
    final preloadedAvailability =
        PaywallPreloadService.getPreloadedAvailability();
    final preloadedProducts = PaywallPreloadService.getPreloadedProducts();

    final preloadedHasAllSlots = preloadedProducts.isNotEmpty &&
        _cacheHasPaywallSlot(preloadedProducts.map((p) => p.id), 'sixmonth') &&
        _cacheHasPaywallSlot(preloadedProducts.map((p) => p.id), 'oneyear') &&
        (_cacheHasPaywallSlot(preloadedProducts.map((p) => p.id), 'lifetime') ||
            _cacheHasPaywallSlot(preloadedProducts.map((p) => p.id), 'twoyear'));

    if (preloadedAvailability != null &&
        preloadedProducts.isNotEmpty &&
        preloadedHasAllSlots) {
      // Use preloaded data - instant display
      debugPrint('Using preloaded paywall data');
      _isAvailable = preloadedAvailability;
      if (mounted) {
        setState(() {
          _products = List<ProductDetails>.from(preloadedProducts);
          _mergeMissingFallbackPlans();
          isPurchaseLoading = false;
        });
      }
      // Save preloaded products to cache
      final productprovider =
          Provider.of<DownloadProvider>(context, listen: false);
      await productprovider.saveProductList(preloadedProducts.map((iapProduct) {
        return m.ProductDetails(
          id: iapProduct.id,
          title: iapProduct.title,
          description: iapProduct.description,
          price: iapProduct.price,
          rawPrice: iapProduct.rawPrice,
          currencyCode: iapProduct.currencyCode,
          currencySymbol: iapProduct.currencySymbol,
        );
      }).toList());
    } else {
      if (preloadedProducts.isNotEmpty && !preloadedHasAllSlots) {
        debugPrint(
          '⚠️ Preload missing paywall slots — re-querying store for all plans',
        );
      }
      // Fallback to original loading logic if preload not available
      // Check availability of InApp Purchases
      _isAvailable = await _inAppPurchase.isAvailable();
      debugPrint('Is Available: $_isAvailable');
      // perform our async calls only when in-app purchase is available
      if (_isAvailable) {
        await _getUserProducts();
        // _verifyPurchases();

        // listen to new purchases and rebuild the widget whenever
        // there is a new purchase after adding the new purchase to our
        // purchase list

        // If products are still empty after loading, create fallback from constants
        if (_products.isEmpty && mounted) {
          debugPrint(
              '⚠️ Products still empty after load, creating fallback from constants');
          _createFallbackProductsFromConstants();
        }

        if (mounted) {
          setState(() {
            isPurchaseLoading = false;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            isPurchaseLoading = false;
          });
        }
      }
    }

    if (mounted) {
      setState(() {
        _applyInitialPlanSelectionIfAny();
        _keepOnboardingOneTimePlans();
      });
    }

    _logPaywallData(source: 'initialize');

    await _autoStartProductIdPurchaseIfNeeded();
    await _autoStartPurchaseIfNeeded();
    await _autoStartRestoreIfNeeded();

    if (widget.fromHomeExitOffer && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final ctrl = Get.find<DashBoardController>();
        final offer = await _getExitOfferFromApi(ctrl);
        if (offer != null && mounted) _showExitOfferBottomSheet(offer);
      });
    }
  }

  Future<void> _getUserProducts() async {
    // setState(() {});
    await SharPreferences.setBoolean('closead', false);
    final productprovider =
        Provider.of<DownloadProvider>(context, listen: false);

    if (Platform.isIOS) {
      final InAppPurchaseStoreKitPlatformAddition iosPlatformAddition =
          _inAppPurchase
              .getPlatformAddition<InAppPurchaseStoreKitPlatformAddition>();
      // Set delegate to null - delegate is optional for querying products
      // Purchase transactions will handle delegate setup separately if needed
      await iosPlatformAddition.setDelegate(null);

      Set<String> ids = _paywallQueryProductIds;
      _lastQueriedProductIds = ids;

      debugPrint("🔍 Querying products - IDs: $ids");
      debugPrint("   App bundle prefix: $_planBundlePrefix");
      debugPrint("📦 Current products empty: ${_products.isEmpty}");

      final datafn = await productprovider.loadProductList();
      debugPrint("💾 Loaded from cache: ${datafn.length} products");

      final datacheck = datafn.map((data) {
        return ProductDetails(
          id: data.id,
          title: data.title,
          description: data.description,
          price: data.price,
          rawPrice: data.rawPrice,
          currencyCode: data.currencyCode,
          currencySymbol: data.currencySymbol,
        );
      }).toList();

      if (_products.isEmpty && datacheck.isEmpty) {
        debugPrint("🔄 Cache is empty, querying from App Store...");
        ProductDetailsResponse response =
            await PaywallPreloadService.queryProductsOncePerSession(ids);
        _lastStoreNotFoundIds = response.notFoundIDs.toSet();

        debugPrint("📊 Product Details Response:");
        debugPrint("   - Error: ${response.error}");
        debugPrint("   - Not Found IDs: ${response.notFoundIDs}");
        debugPrint(
            "   - Product Details Count: ${response.productDetails.length}");
        debugPrint(
            "   - Products: ${response.productDetails.map((p) => '${p.id}: ${p.price}').join(', ')}");

        if (response.error != null) {
          debugPrint("❌ Error querying products: ${response.error}");
        }

        if (response.notFoundIDs.isNotEmpty) {
          debugPrint(
              "⚠️ Products not found in App Store: ${response.notFoundIDs.join(', ')}");
        }

        if (response.productDetails.isEmpty) {
          debugPrint("⚠️ No products returned. This might mean:");
          debugPrint("   1. Products not configured in App Store Connect");
          debugPrint("   2. Products not approved yet");
          debugPrint("   3. Network/Store connectivity issue");
        }

        await Future.delayed(Duration(seconds: 2));

        if (response.productDetails.isNotEmpty) {
          await productprovider
              .saveProductList(response.productDetails.map((iapProduct) {
            return m.ProductDetails(
              id: iapProduct.id,
              title: iapProduct.title,
              description: iapProduct.description,
              price: iapProduct.price,
              rawPrice: iapProduct.rawPrice,
              currencyCode: iapProduct.currencyCode,
              currencySymbol: iapProduct.currencySymbol,
            );
          }).toList());
          setState(() {
            _products = List<ProductDetails>.from(response.productDetails);
            _mergeMissingFallbackPlans();
            debugPrint("✅ Products loaded successfully: ${_products.length}");
          });
        } else {
          debugPrint(
              "⚠️ No products from store, creating fallback products from constants");
          // Create fallback products using constant plan IDs
          _createFallbackProductsFromConstants();
        }
      } else {
        final cachedIds = datafn.map((product) => product.id).toList();
        final missingExpectedPlans =
            !_cacheHasPaywallSlot(cachedIds, 'sixmonth') ||
            !_cacheHasPaywallSlot(cachedIds, 'oneyear') ||
            (!_cacheHasPaywallSlot(cachedIds, 'lifetime') &&
                !_cacheHasPaywallSlot(cachedIds, 'twoyear'));

        if (missingExpectedPlans) {
          debugPrint(
              '🔄 Cache missing expected plans, re-querying from App Store...');
          final response =
              await PaywallPreloadService.queryProductsOncePerSession(ids);
          _lastQueriedProductIds = ids;
          _lastStoreNotFoundIds = response.notFoundIDs.toSet();
          if (response.notFoundIDs.isNotEmpty) {
            debugPrint(
                '⚠️ Products not found in App Store: ${response.notFoundIDs.join(', ')}');
          }

          final merged = <String, ProductDetails>{
            for (final product in datacheck) product.id: product,
            for (final product in response.productDetails) product.id: product,
          };

          if (merged.isNotEmpty) {
            await productprovider.saveProductList(merged.values.map((iapProduct) {
              return m.ProductDetails(
                id: iapProduct.id,
                title: iapProduct.title,
                description: iapProduct.description,
                price: iapProduct.price,
                rawPrice: iapProduct.rawPrice,
                currencyCode: iapProduct.currencyCode,
                currencySymbol: iapProduct.currencySymbol,
              );
            }).toList());
            if (mounted) {
              setState(() {
                _products = merged.values.toList();
                _mergeMissingFallbackPlans();
                debugPrint(
                    '✅ Merged cache + store products: ${_products.length}');
              });
            }
          } else {
            _createFallbackProductsFromConstants();
          }
        } else {
          debugPrint("💾 Loading products from cache");
          if (mounted) {
            setState(() {
              _products = List<ProductDetails>.from(datacheck);
              _mergeMissingFallbackPlans();
              debugPrint("✅ Loaded ${_products.length} products from cache");
            });
          }
        }
      }
    }
  }

  List<ProductDetails> _buildAllFallbackProducts() {
    final List<ProductDetails> fallbackProducts = [];

    fallbackProducts.add(ProductDetails(
      id: _resolvedSixMonthPlanId,
      title: '6 Months Premium',
      description: 'Get 6 months of premium access',
      price: '\$9.99',
      rawPrice: 9.99,
      currencyCode: 'USD',
      currencySymbol: '\$',
    ));

    fallbackProducts.add(ProductDetails(
      id: _resolvedOneYearPlanId,
      title: '1 Year Premium',
      description: 'Get 1 year of premium access',
      price: '\$19.99',
      rawPrice: 19.99,
      currencyCode: 'USD',
      currencySymbol: '\$',
    ));

    fallbackProducts.add(ProductDetails(
      id: _resolvedLifeTimePlanId,
      title: 'Lifetime Premium',
      description: 'Get lifetime premium access',
      price: '\$24.99',
      rawPrice: 24.99,
      currencyCode: 'USD',
      currencySymbol: '\$',
    ));

    return fallbackProducts;
  }

  void _applyPaywallProductDisplayFilter() {
    final hasLifetime = _products.any((product) => _isLifetimeProductId(product.id));
    if (hasLifetime) {
      // Show Lifetime instead of 2-Year when Lifetime is available.
      _products.removeWhere((product) => _isTwoYearProductId(product.id));
    }
    // If Lifetime is unavailable, keep 2-Year as the existing third-slot fallback.
    if (selectedindex >= _products.length) {
      selectedindex = _products.length >= 2 ? 1 : 0;
    }
    _sortProducts();
  }

  void _mergeMissingFallbackPlans() {
    _sanitizeStalePaywallProducts();
    final hasSixMonth =
        _products.any((product) => _isSixMonthProductId(product.id));
    final hasOneYear =
        _products.any((product) => _isOneYearProductId(product.id));
    final hasLifetime =
        _products.any((product) => _isLifetimeProductId(product.id));
    final hasTwoYear =
        _products.any((product) => _isTwoYearProductId(product.id));
    for (final fallback in _buildAllFallbackProducts()) {
      if (fallback.id.contains('sixmonth')) {
        if (!hasSixMonth) {
          _products.add(fallback);
        }
        continue;
      }
      if (fallback.id.contains('oneyear')) {
        if (!hasOneYear) {
          _products.add(fallback);
        }
        continue;
      }
      if (fallback.id.contains('lifetime')) {
        if (!hasLifetime && !hasTwoYear) {
          _products.add(fallback);
        }
        continue;
      }
    }
    _sortProducts();
    _applyPaywallProductDisplayFilter();
  }

  void _logPaywallData({required String source}) {
    debugPrint('════════ PAYWALL DATA ($source) ════════');
    debugPrint('IAP available: $_isAvailable');
    debugPrint('checkad: ${widget.checkad}');
    debugPrint('App: ${BibleInfo.bible_shortName}');
    debugPrint('ios_Bundle_Id: ${BibleInfo.ios_Bundle_Id}');
    debugPrint('Plan bundle prefix: $_planBundlePrefix');
    debugPrint('Expected plan IDs: $_expectedPaywallPlanIds');
    debugPrint('Queried store IDs: $_lastQueriedProductIds');
    if (_lastStoreNotFoundIds.isNotEmpty) {
      debugPrint('Store not found IDs: $_lastStoreNotFoundIds');
    }
    debugPrint(
      'Resolved IDs -> 6M: $_resolvedSixMonthPlanId | '
      '1Y: $_resolvedOneYearPlanId | 2Y: $_twoYearPlanId | '
      'LT: $_resolvedLifeTimePlanId',
    );
    debugPrint(
      'Widget plan IDs -> 6M: ${widget.sixMonthPlan} | '
      '1Y: ${widget.oneYearPlan} | LT: ${widget.lifeTimePlan}',
    );
    debugPrint(
      'Constants -> 6M: ${BibleInfo.sixMonthPlanid} | '
      '1Y: ${BibleInfo.oneYearPlanid} | 2Y: ${BibleInfo.twoYearPlanid}',
    );
    debugPrint(
      'Products loaded: ${_products.length} | selectedIndex: $selectedindex',
    );
    if (_products.isEmpty) {
      debugPrint('  (no products)');
    } else {
      for (var i = 0; i < _products.length; i++) {
        final product = _products[i];
        final planLabel = _getPlanTitle(i);
        final slot = _productPlanSlotLabel(product.id);
        final appMatch = _isPaywallProductForThisApp(product.id);
        final expected = _expectedPaywallPlanIds.contains(product.id);
        debugPrint(
          '  [$i] $planLabel | slot=$slot | id=${product.id} | '
          'appMatch=$appMatch | expectedId=$expected | '
          'price=${product.price} | rawPrice=${product.rawPrice} | '
          'currency=${product.currencyCode}',
        );
        if (!appMatch) {
          debugPrint(
            '      ⚠️ STALE: product belongs to another app bundle '
            '(e.g. genevabible cache from a previous install)',
          );
        }
      }
      if (selectedindex >= 0 && selectedindex < _products.length) {
        final selected = _products[selectedindex];
        debugPrint(
          'Selected plan -> ${_getPlanTitle(selectedindex)} | '
          'slot=${_productPlanSlotLabel(selected.id)} | '
          'id=${selected.id} | price=${selected.price}',
        );
      }
    }
    debugPrint('════════════════════════════════════════');
  }

  /// Create fallback products using constant plan IDs when store query fails
  void _createFallbackProductsFromConstants() {
    debugPrint('📦 Creating fallback products from constants...');
    final fallbackProducts = _buildAllFallbackProducts();

    if (fallbackProducts.isNotEmpty && mounted) {
      setState(() {
        _products = fallbackProducts;
        _sortProducts();
        debugPrint(
            '✅ Created ${_products.length} fallback products from constants');
      });
    } else {
      debugPrint('⚠️ Could not create fallback products');
    }
  }

  final controller = Get.isRegistered<DashBoardController>()
      ? Get.find<DashBoardController>()
      : Get.put(DashBoardController());
  @override
  void initState() {
    super.initState();
    // Additive: if opened via a path that skipped openPaywallStacked,
    // leave immediately when dashboard IAP is disabled.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_leaveIfDashboardIapDisabled());
    });
    if (widget.showExitOnClose && !widget.invisiblePurchaseHost) {
      // Ask the store for the exit-offer Lifetime price early, so the pop-up
      // can open at once when the paywall is closed.
      unawaited(_loadExitLifetimeProduct());
    }
    if (!widget.invisiblePurchaseHost) {
      // Track Paywall Screen event
      AnalyticsService.trackPaywallScreen();

      // Mark that paywall is being shown for the first time tracking
      _markPaywallShown();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(MixpanelAnalyticsService.trackPaywallShown(
          trigger: _mpTrigger,
          paywallId: _mpPaywallId,
          paywallType: _mpPaywallType,
          planIdsShown: _products.map((p) => p.id).toList(),
          hasTrialOffer: _mpPaywallType == MixpanelEnums.autorenew,
        ));
      });
    }

    if (widget.autoStartSelectedPlanPurchase) {
      _pendingBuyProductId =
          _productIdForPlanSlot(widget.initialSelectedPlanIndex ?? 1);
    }
    if (_isInvisibleBuyHost) {
      _liveBuyHost = this;
    }
    _initialize();
    WidgetsBinding.instance.addObserver(this);
    debugPrint("iap ad - WidgetsBinding");

    _purchaseUpdatedStream = InAppPurchase.instance.purchaseStream;
    _subscription = _purchaseUpdatedStream.listen(
      (purchases) => _listenToPurchaseUpdated(purchases, controller),
      onDone: () {
        // _subscription?.cancel();
      },
      onError: (error) {
        debugPrint("Purchase Stream Error: $error");
      },
    );

    // Removed auto-show exit offer when coming from home screen
    // Exit offer will now only show when user taps Close icon or "Continue with free version"
    // if (widget.checkad == 'home') {
    //   WidgetsBinding.instance.addPostFrameCallback((_) async {
    //     await Future.delayed(const Duration(milliseconds: 1000));
    //     if (mounted) {
    //       await _checkAndShowExitOfferFromHome();
    //     }
    //   });
    // }
    // _loadRewardedAd();
  }

  /// Additive: close / skip paywall when dashboard IAP flag is off.
  Future<void> _leaveIfDashboardIapDisabled() async {
    if (!mounted) return;
    if (await SubscriptionScreen.isDashboardIapEnabled()) return;
    debugPrint(
        'SubscriptionScreen: dashboard IAP disabled — leaving paywall');
    try {
      EasyLoading.dismiss();
    } catch (_) {}
    if (!mounted) return;
    if (widget.checkad == 'onboard') {
      await StreakFlowNavigation.navigateToStreakFlowOrHome(context);
      return;
    }
    if (Get.key.currentState?.canPop() == true ||
        (mounted && Navigator.of(context).canPop())) {
      Get.back();
      return;
    }
    await StreakFlowNavigation.navigateToStreakFlowOrHome(context);
  }

  /// Check and show exit offer when accessed from home screen
  Future<void> _checkAndShowExitOfferFromHome() async {
    try {
      final exitOfferFirstShownTime =
          await SharPreferences.getString('exit_offer_first_shown_time');
      final now = DateTime.now();
      DateTime? firstShownDateTime;

      // Check if 10 minutes have passed
      try {
        if (exitOfferFirstShownTime != null) {
          firstShownDateTime = DateTime.parse(exitOfferFirstShownTime);
          final difference = now.difference(firstShownDateTime);

          if (difference.inMinutes >= 10) {
            // 10 minutes have passed, don't show forever
            debugPrint('⏭️ Exit offer time expired (10 minutes passed)');
            return;
          }
        } else {
          // First time access from home: start the 10-minute window
          firstShownDateTime = now;
          await SharPreferences.setBoolean('has_shown_exit_offer', true);
          await SharPreferences.setString(
              'exit_offer_first_shown_time', now.toIso8601String());
        }
      } catch (e) {
        debugPrint('Error parsing exit offer timestamp: $e');
        return;
      }

      // Get exit offer from API using instance controller
      final exitOffer = await _getExitOfferFromApi(controller);

      if (exitOffer != null && mounted) {
        debugPrint('✅ Showing exit offer bottom sheet from home screen');
        // Show exit offer bottom sheet
        _showExitOfferBottomSheet(exitOffer);
      } else {
        debugPrint('⚠️ Exit offer not found or widget not mounted');
      }
    } catch (e) {
      debugPrint('Error showing exit offer from home: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      _dismissProcessingIfBuyAbandoned();
    } else {
      // Apple's sheet / password prompt is up again: the buy is not abandoned.
      _abandonLoaderTimer?.cancel();
    }
  }

  /// UI only: Apple payment sheet cancel often sends no purchase stream event.
  Future<void> _dismissProcessingIfBuyAbandoned() async {
    if (!_buySheetStarted || _buyDaysApplied) return;
    // Invisible host (main + exit): Apple sheet resume must not clear the buy.
    // Clearing `_buySheetStarted` / popping here caused Purchase Successful with
    // no Home handoff, then Close still showed Upgrade until a second buy.
    if (widget.invisiblePurchaseHost) {
      // Host already popped (cancel event came first): never raise a loader
      // that nothing is left to dismiss.
      if (!mounted || _hostPopped) return;
      // Keep Processing briefly so Exit/Main are not tappable in the gap
      // between Apple's sheet closing and the purchase event.
      try {
        EasyLoading.show(status: 'Processing......');
      } catch (_) {}
      setState(() {
        userTap = false;
      });
      _markBuyAbandoned();
      // No purchase event after 8s with the app in front: the sheet was
      // closed without buying. Hide Processing. The host stays alive below
      // so a late StoreKit success can still apply and hand off to Home.
      // (Card 2244: was 3s, which hid the loader before Apple's success
      // message appeared. A cancel reported by the store still hides it at
      // once, and a tap on the screen hides it too.)
      _abandonLoaderTimer?.cancel();
      // Card 2271 (8 Dec): 8s -> 4s, the loader stayed too long after the
      // sheet was closed without buying. A success still shows its own
      // Processing when it arrives, and Apple's success message puts the app
      // in the background again, which cancels this timer.
      _abandonLoaderTimer = Timer(const Duration(seconds: 4), () {
        if (!mounted || _buyDaysApplied || _hostPopped) return;
        if (WidgetsBinding.instance.lifecycleState !=
            AppLifecycleState.resumed) {
          return;
        }
        EasyLoading.dismiss();
      });
      // True cancel-without-event: wait long enough for StoreKit, then release.
      _loadingTimeoutTimer?.cancel();
      _loadingTimeoutTimer = Timer(const Duration(seconds: 45), () {
        if (!mounted || _buyDaysApplied) return;
        _clearAbandonedBuyUi(forceReleaseHost: true);
      });
      return;
    }
    // Card 2244, visible paywall: keep the loader between Apple's sheet
    // closing and Apple's success message (was cleared after 0.5s). The
    // button is usable again at once; with no answer after 8s the loader is
    // cleared as before.
    if (!mounted) return;
    _loadingTimeoutTimer?.cancel();
    try {
      EasyLoading.show(status: 'Processing......');
    } catch (_) {}
    setState(() {
      userTap = false;
    });
    _abandonLoaderTimer?.cancel();
    // Card 2271 (8 Dec): 8s -> 4s (see the note above).
    _abandonLoaderTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted || _buyDaysApplied) return;
      if (WidgetsBinding.instance.lifecycleState !=
          AppLifecycleState.resumed) {
        return;
      }
      _clearAbandonedBuyUi();
    });
  }

  /// UI only: drop Processing and the invisible buy host after cancel.
  void _clearAbandonedBuyUi({bool forceReleaseHost = false}) {
    if (!mounted || _buyDaysApplied) return;
    // Soft clear: keep pending buy so late StoreKit can still apply + Home.
    if (widget.invisiblePurchaseHost &&
        _pendingBuyProductId != null &&
        !forceReleaseHost) {
      try {
        EasyLoading.show(status: 'Processing......');
      } catch (_) {}
      if (mounted) {
        setState(() {
          userTap = false;
        });
      }
      return;
    }
    _buySheetStarted = false;
    _loadingTimeoutTimer?.cancel();
    EasyLoading.dismiss();
    if (mounted) {
      setState(() {
        userTap = false;
      });
    }
    _popInvisiblePurchaseHost(false);
  }

  @override
  void dispose() {
    debugPrint("iap ad - dispose");
    WidgetsBinding.instance.removeObserver(this);
    // Do not dismiss Processing after a successful grant — MultiSelect/Home
    // still needs it until reading screen opens (Exit idle gap).
    // A host released for another buy must not dismiss that buy's loader.
    if (!_buyDaysApplied && !_releasedAsAbandoned) {
      EasyLoading.dismiss();
    }
    if (_buyRequested && !_buyDaysApplied && !_buyResultSeen) {
      // Closed while the store has not answered the buy. Keep listening for
      // 2 minutes so a late success is still applied, then stop.
      _lingeringListeners.add(this);
      _lingerTimer?.cancel();
      _lingerTimer = Timer(const Duration(minutes: 2), _stopPurchaseListener);
    } else {
      _stopPurchaseListener();
    }
    _loadingTimeoutTimer?.cancel(); // Cancel loading timeout timer
    _abandonLoaderTimer?.cancel();
    _deferredPopTimer?.cancel();
    if (identical(_liveBuyHost, this)) {
      _liveBuyHost = null;
      _buyHostTapThrough.value = false;
    }
    // Reset exit offer flag on dispose
    _isExitOfferShowing = false;
    // Call async clean-up without awaiting
    alldispose();

    super.dispose();
  }

  void alldispose() async {
    if (Platform.isIOS) {
      final InAppPurchaseStoreKitPlatformAddition iosPlatformAddition =
          _inAppPurchase
              .getPlatformAddition<InAppPurchaseStoreKitPlatformAddition>();
      await iosPlatformAddition.setDelegate(null);
      // await _subscription?.cancel();
    }
  }

  double calculateOriginalPrice(
      double discountPercent, double discountedPrice) {
    // Convert the discount percentage to a fraction
    double discountFraction = discountPercent / 100;

    // Calculate the original price using the formula: original price = discounted price / (1 - discount fraction)
    double originalPrice = discountedPrice / (1 - discountFraction);

    return originalPrice;
  }

  //new iap logic

  /// Show restore dialog for restored purchase detected from purchase stream
  Future<void> _showRestoreDialogForRestoredPurchase(
    PurchaseDetails purchaseDetails,
    DashBoardController controller,
  ) async {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        return PopScope(
          canPop: false,
          child: AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: const Text(
              "You're Already on this Plan",
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            content: const Text(
              "Would You like to Restore it",
              style: TextStyle(
                fontSize: 16,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  // Reset flags
                  _shouldShowRestoreDialog = false;
                  _pendingRestoreProductId = null;
                },
                child: const Text(
                  "Cancel",
                  style: TextStyle(
                    fontSize: 16,
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  // Reset flags
                  _shouldShowRestoreDialog = false;
                  _pendingRestoreProductId = null;
                  // Process restore
                  if (mounted) {
                    await restorePurchaseHandle(
                      purchaseDetails.productID,
                      purchaseDetails.transactionDate ?? '',
                      controller,
                      context: context,
                    );
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: CommanColor.lightModePrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text(
                  "Yes, Restore",
                  style: TextStyle(
                    fontSize: 16,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 🔹 Handle restored purchases (after pressing restore button)
  Future<void> _handleRestore(
    PurchaseDetails purchaseDetails,
    DashBoardController controller,
  ) async {
    if (!mounted) return;
    debugPrint("Restored Purchase: ${purchaseDetails.productID}");

    // Additive: during Restore-button collection, only queue — apply once later.
    if (_restoreCollecting) {
      _queueRestoreProduct(
        purchaseDetails.productID,
        purchaseDetails.transactionDate ?? '',
      );
      return;
    }

    await restorePurchaseHandle(
      purchaseDetails.productID,
      purchaseDetails.transactionDate ?? '',
      controller,
      context: context,
    );
  }

  /// 🔹 Trigger restore (iOS only)
  Future<void> _restorePurchases(DashBoardController controller) async {
    // Check connectivity FIRST before showing loader
    final hasInternet = await InternetConnection().hasInternetAccess;
    if (!hasInternet) {
      _restoreCollecting = false;
      // Close the invisible purchase host too, or it blocks every tap on the
      // paywall underneath (same cleanup as the Restore dialog's Cancel).
      EasyLoading.dismiss();
      _shouldShowRestoreDialog = false;
      _pendingRestoreProductId = null;
      final closingHost = widget.invisiblePurchaseHost;
      _popInvisiblePurchaseHost(false);
      // Toasts share EasyLoading; the host's dispose() dismisses it, so show
      // the toast after the host has closed and keep it up ~2.5s.
      Future.delayed(
        Duration(milliseconds: closingHost ? 500 : 0),
        () => Constants.showToast("No Internet Connection", 2500),
      );
      return; // Return early - don't show loader or proceed
    }

    EasyLoading.show(status: "Restoring...");
    _beginRestoreCollection();

    try {
      await _inAppPurchase.restorePurchases();
      await Future.delayed(Duration(seconds: 9));

      // Additive: include API candidate when available (often fails with empty receipt).
      try {
        final res = await restorePurchase();
        if (res != null && res['status'] == 'success') {
          final rawData = res['data'].toString().split('-productId:');
          if (rawData.length == 2) {
            final data = rawData[1].split('-date:');
            final productId = data[0].toString();
            final date = data.length > 1 ? data[1].toString() : '';
            _queueRestoreProduct(productId, date);
          }
        } else {
          debugPrint(
            'Restore API status not success: ${res?['status']} '
            '(using StoreKit collected products)',
          );
        }
      } catch (e) {
        DebugConsole.log("restore API error - $e");
      }

      await _applyBestCollectedRestore(controller);
    } catch (e) {
      _restoreCollecting = false;
      EasyLoading.dismiss();
      DebugConsole.log("restore No active subscription available error - $e");
      Constants.showToast('No active subscription available');
      _popInvisiblePurchaseHost(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    // final controller =
    //     Get.put(DashBoardController()); // Initialize controller here
    //final controller = Get.find<DashBoardController>();

    // Move these helper functions outside the builder

    // Setup purchase stream listener once
    // WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
    //   _subscription = _inAppPurchase.purchaseStream.listen((data) {
    //     _listenToPurchaseUpdated(data, controller);
    //     // Use controller update instead of setState
    //     setState(() {
    //       _purchases.addAll(data);
    //       _verifyPurchases();
    //     });
    //   });
    // });

    if (widget.invisiblePurchaseHost) {
      return PopScope(
        canPop: true,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: const SizedBox.shrink(),
        ),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        // Exit offer commented out
        // await _checkAndShowExitOfferBeforeClose(controller);
        _onVisiblePaywallDismiss();
      },
      child: Scaffold(
        backgroundColor: _paywallCream,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom + 24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildPaywallHeroWithCard(context, size),
                  if (widget.checkad == 'image')
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          icon: const Icon(Icons.arrow_back,
                              color: Color(0xFF2D2D3A), size: 24),
                          onPressed: () => _navigateAwayFromPaywall(),
                        ),
                      ),
                    ),
                  _buildPaywallSectionTitle(),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: isPurchaseLoading
                          ? Padding(
                              padding: const EdgeInsets.symmetric(
                                  vertical: 24),
                              child: Column(
                                children: [
                                  const CircularProgressIndicator.adaptive(),
                                  const SizedBox(height: 12),
                                  Text(
                                    'Please wait...',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey.shade700,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : _buildPaywallPlanRow(controller),
                    ),
                  ),
                  if (!isPurchaseLoading && _products.isNotEmpty) ...[
                  if (widget.showOnboardingLifetimeExit) ...[
                    const SizedBox(height: 14),
                    _buildOneTimeCreditLine(),
                    const SizedBox(height: 14),
                  ] else
                    const SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () async {
                                await SharPreferences.setString('OpenAd', '1');
                                await SharPreferences.setBoolean(
                                    'startpurches', true);
                                _buyProduct(_products[selectedindex]);
                              },
                        style: ElevatedButton.styleFrom(
                          padding: EdgeInsets.zero,
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          disabledBackgroundColor: Colors.grey.shade300,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              widget.showOnboardingLifetimeExit ? 28 : 10,
                            ),
                          ),
                        ),
                        child: Ink(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFFD4894A),
                                Color(0xFFB86B2E),
                                Color(0xFF8B4E1F),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(
                              widget.showOnboardingLifetimeExit ? 28 : 10,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFC45A1F)
                                    .withValues(alpha: 0.35),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                            child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            alignment: Alignment.center,
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Start Growing Today',
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                                SizedBox(width: 6),
                                Icon(Icons.chevron_right,
                                    color: Colors.white, size: 22),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  ],
                  if (widget.showOnboardingLifetimeExit) ...[
                    if (!isPurchaseLoading && _products.isNotEmpty)
                      _buildOneTimeValueLine(),
                    const SizedBox(height: 7),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        'No subscription · Never auto-renews',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF4A4135),
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    TextButton(
                      onPressed: () async {
                        unawaited(
                            MixpanelAnalyticsService.trackContinueFreeTapped(
                          paywallType: _mpPaywallType,
                          intentAnswer: widget.onboardingIntent ?? '',
                        ));
                        _onVisiblePaywallDismiss();
                      },
                      child: const Text(
                        'Continue with Limited Access',
                        style: TextStyle(
                          color: Color(0xFF5A4636),
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                          decorationColor: Color(0xFF5A4636),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton(
                            onPressed: () async {
                              await SharPreferences.setBoolean(
                                  'restorepurches', true);
                              await _restorePurchases(controller);
                            },
                            style: TextButton.styleFrom(
                              minimumSize: Size.zero,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 4),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              'Restore Purchases',
                              style: TextStyle(
                                  fontSize: 11, color: Color(0xFF757575)),
                            ),
                          ),
                          const Text('·',
                              style: TextStyle(
                                  fontSize: 11, color: Color(0xFF757575))),
                          TextButton(
                            onPressed: () => _openLegalUrl(
                                'https://bibleoffice.com/terms_conditions.html'),
                            style: TextButton.styleFrom(
                              minimumSize: Size.zero,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 4),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              'Terms',
                              style: TextStyle(
                                  fontSize: 11, color: Color(0xFF757575)),
                            ),
                          ),
                          const Text('·',
                              style: TextStyle(
                                  fontSize: 11, color: Color(0xFF757575))),
                          TextButton(
                            onPressed: () => _openLegalUrl(
                                'https://bibleoffice.com/privacy_policy.html'),
                            style: TextButton.styleFrom(
                              minimumSize: Size.zero,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 4),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              'Privacy',
                              style: TextStyle(
                                  fontSize: 11, color: Color(0xFF757575)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text.rich(
                        textAlign: TextAlign.center,
                        TextSpan(
                          children: [
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Padding(
                                padding: const EdgeInsets.only(right: 5),
                                child: Icon(
                                  Icons.favorite,
                                  size: 13,
                                  color: Colors.amber.shade700,
                                ),
                              ),
                            ),
                            TextSpan(
                              text:
                                  'Join thousands of believers growing closer to God every day',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.brown.shade400,
                                fontWeight: FontWeight.w500,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    _buildPaywallTrustRow(),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () async {
                        _onVisiblePaywallDismiss();
                      },
                      child: const Text(
                        'Continue with Limited Access',
                        style: TextStyle(
                          color: Color(0xFF757575),
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          decoration: TextDecoration.underline,
                          decorationColor: Color(0xFF757575),
                        ),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: () => _openLegalUrl(
                              'https://bibleoffice.com/terms_conditions.html'),
                          child: const Text(
                            'Terms of Use',
                            style: TextStyle(
                                fontSize: 11, color: Color(0xFF757575)),
                          ),
                        ),
                        TextButton(
                          onPressed: () async {
                            await SharPreferences.setBoolean(
                                'restorepurches', true);
                            await _restorePurchases(controller);
                          },
                          child: const Text(
                            'Restore',
                            style: TextStyle(
                                fontSize: 11, color: Color(0xFF757575)),
                          ),
                        ),
                        TextButton(
                          onPressed: () => _openLegalUrl(
                              'https://bibleoffice.com/privacy_policy.html'),
                          child: const Text(
                            'Privacy Policy',
                            style: TextStyle(
                                fontSize: 11, color: Color(0xFF757575)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
            ),
            if (!_lifetimeExitVisible)
              Positioned(
                top: MediaQuery.paddingOf(context).top + 6,
                right: 8,
                child: _paywallCornerClose(_onVisiblePaywallDismiss),
              ),
            if (_lifetimeExitVisible) _buildOnboardingLifetimeExit(),
          ],
        ),
      ),
    );
  }

  static const Color _paywallGold = Color(0xFF9E7340);
  static const Color _paywallInk = Color(0xFF2D2D3A);
  static const Color _paywallTitleGold = Color(0xFF9E7340);
  static const Color _paywallCream = Color(0xFFFFFBF7);
  static const List<Shadow> _paywallHeroTextShadow = [
    Shadow(
      color: Color(0x59FFFFFF),
      blurRadius: 4,
      offset: Offset(0, 1),
    ),
  ];
  static const TextStyle _paywallHeroHighlightStyle = TextStyle(
    color: _paywallTitleGold,
    fontWeight: FontWeight.w800,
    shadows: _paywallHeroTextShadow,
  );
  static const TextStyle _paywallHeroTitleBaseStyle = TextStyle(
    fontSize: 34,
    fontWeight: FontWeight.w800,
    color: _paywallInk,
    height: 1.12,
    letterSpacing: -0.3,
    shadows: _paywallHeroTextShadow,
  );
  static const Color _paywallSubtitle = Color(0xFF5C534C);

  static const String _paywallIconPremium = 'assets/paywall_icons/premium.png';
  static const String _paywallIconPray =
      'assets/paywall_icons/praywithguidance.png';
  static const String _paywallIconScripture =
      'assets/paywall_icons/read_scripture.png';
  static const String _paywallIconPeace = 'assets/paywall_icons/finepaeace.png';
  static const String _paywallIconPlant = 'assets/paywall_icons/leaf_icon.png';
  static const String _paywallIconCrown = 'assets/paywall_icons/crown_icon.png';
  static const String _paywallIconLowerCost =
      'assets/paywall_icons/shield_icon.png';
  static const String _paywallHeroBg = 'assets/img.png';

  static const double _kPaywallPremiumBadgeHeight = 52;
  static const double _kPaywallValueIconSlotSize = 56;
  static const double _kPaywallValueIconSize = 48;
  static const double _kPaywallValueIconCircleSize = 42;
  static const Color _paywallPrayIconCircle = Color(0xFFFFF6EB);
  static const Color _paywallScriptureIconCircle = Color(0xFFF0F7EE);
  static const Color _paywallPeaceIconCircle = Color(0xFFFFF1ED);
  static const double _kPaywallPlanIconSize = 80;
  static const double _kPaywallPlanIconPadding = 8;
  static const double _kPaywallLowerCostIconPadding = 4;
  static const double _kPaywallTrustIconSize = 24;
  static const Color _paywallTrustIconColor = Color(0xFF6B6B6B);
  static const double _kPaywallCardOverlap = 94.0;
  static const double _kPaywallValueCardLayoutHeight = 130.0;
  static const double _kPaywallValueCardSectionGap = 30.0;
  static const double _kPlanBottomBannerHeight = 30;
  static const double _kPlanSubtitleBlockHeight = 33;
  static const double _kPlanPriceBlockHeight = 40;

  Widget _buildPaywallHeroWithCard(BuildContext context, Size size) {
    final topPadding = MediaQuery.paddingOf(context).top;
    final isCompactHeight = size.height < 750;
    // On smaller devices (e.g. iPhone SE), use a taller hero and less card overlap
    // so the subtitle stays fully visible above the value card.
    final imageHeight = isCompactHeight
        ? (size.height * 0.44).clamp(290.0, 340.0)
        : (size.height * 0.42).clamp(280.0, 340.0);
    final cardOverlap =
        isCompactHeight ? 72.0 : _kPaywallCardOverlap;
    final sectionHeight = imageHeight +
        (_kPaywallValueCardLayoutHeight - cardOverlap) +
        _kPaywallValueCardSectionGap;

    return SizedBox(
      height: sectionHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: imageHeight,
            child: Stack(
              clipBehavior: Clip.none,
              fit: StackFit.expand,
              children: [
              Positioned.fill(
                child: ColorFiltered(
                  colorFilter: ColorFilter.mode(
                    Colors.white.withOpacity(0.14),
                    BlendMode.lighten,
                  ),
                  child: Image.asset(
                    _paywallHeroBg,
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    filterQuality: FilterQuality.high,
                    gaplessPlayback: true,
                    errorBuilder: (_, __, ___) => Container(
                      color: const Color(0xFFE8D5C4),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        _paywallCream.withOpacity(0.06),
                        _paywallCream.withOpacity(0.22),
                        _paywallCream.withOpacity(0.72),
                        _paywallCream,
                      ],
                      stops: const [0.0, 0.30, 0.64, 1.0],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: topPadding + 40,
                left: 0,
                right: 0,
                child: Container(
                  height: 180,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        _paywallCream.withOpacity(0.26),
                        _paywallCream.withOpacity(0.14),
                        _paywallCream.withOpacity(0.03),
                        _paywallCream.withOpacity(0.0),
                      ],
                      stops: const [0.0, 0.35, 0.70, 1.0],
                    ),
                  ),
                ),
              ),
              SafeArea(
                bottom: false,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16, top: 6),
                    child: Image.asset(
                      _paywallIconPremium,
                      height: _kPaywallPremiumBadgeHeight,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                top: topPadding + 48,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RichText(
                      textAlign: TextAlign.left,
                      text: const TextSpan(
                        style: _paywallHeroTitleBaseStyle,
                        children: [
                          TextSpan(text: 'Grow Closer\n'),
                          TextSpan(text: 'to '),
                          TextSpan(
                            text: 'God',
                            style: _paywallHeroHighlightStyle,
                          ),
                          TextSpan(
                            text: ' Daily',
                            style: _paywallHeroHighlightStyle,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      widget.showOnboardingLifetimeExit
                          ? 'Guidance, prayer and encouragement.'
                          : 'Guidance, prayer, and encouragement\n whenever you need it.',
                      textAlign: TextAlign.left,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        color: _paywallSubtitle,
                        fontWeight: FontWeight.w500,
                        shadows: _paywallHeroTextShadow,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ),
          Positioned(
            left: 16,
            right: 16,
            top: imageHeight - cardOverlap,
            child: _buildPaywallValueCard(context),
          ),
        ],
      ),
    );
  }

  Widget _buildPaywallValueCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 8, 6, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: widget.showOnboardingLifetimeExit
          ? IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
            Expanded(
              child: _paywallValueColumn(
                _paywallIconPeace,
                'Find Peace\nEvery Day',
                _lifetimePlanSelected ? 'Ad-free, forever' : 'Ad-free reading',
                iconCircleColor: _paywallPeaceIconCircle,
                matchLines: true,
              ),
            ),
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: Colors.grey.shade300,
            ),
            Expanded(
              child: _paywallValueColumn(
                _paywallIconScripture,
                'Understand\nScripture Better',
                'Verse explanations',
                iconCircleColor: _paywallScriptureIconCircle,
                matchLines: true,
              ),
            ),
            VerticalDivider(
              width: 1,
              thickness: 1,
              color: Colors.grey.shade300,
            ),
            Expanded(
              child: _paywallValueColumn(
                _paywallIconPray,
                'Pray With\nConfidence',
                'Personal prayers',
                iconCircleColor: _paywallPrayIconCircle,
                matchLines: true,
              ),
            ),
                ],
              ),
            )
          : IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _paywallValueColumn(
                      _paywallIconPray,
                      'Pray With Confidence',
                      'Support during difficult moments',
                      iconCircleColor: _paywallPrayIconCircle,
                    ),
                  ),
                  VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: Colors.grey.shade300,
                  ),
                  Expanded(
                    child: _paywallValueColumn(
                      _paywallIconScripture,
                      'Understand Scripture Better',
                      'Make God\'s Word easier to apply',
                      iconCircleColor: _paywallScriptureIconCircle,
                    ),
                  ),
                  VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: Colors.grey.shade300,
                  ),
                  Expanded(
                    child: _paywallValueColumn(
                      _paywallIconPeace,
                      'Find Peace Every Day',
                      'Find hope during challenging times',
                      iconCircleColor: _paywallPeaceIconCircle,
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildPaywallValueIcon(String iconAsset, Color circleColor) {
    return SizedBox(
      width: _kPaywallValueIconSlotSize,
      height: _kPaywallValueIconSlotSize,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: _kPaywallValueIconCircleSize,
            height: _kPaywallValueIconCircleSize,
            decoration: BoxDecoration(
              color: circleColor,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: circleColor.withValues(alpha: 0.85),
                  blurRadius: 10,
                  spreadRadius: 0.5,
                ),
              ],
            ),
          ),
          Image.asset(
            iconAsset,
            width: _kPaywallValueIconSize,
            height: _kPaywallValueIconSize,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Icon(
              Icons.auto_awesome,
              color: _paywallGold,
              size: _kPaywallValueIconSize - 6,
            ),
          ),
        ],
      ),
    );
  }

  Widget _paywallValueColumn(
    String iconAsset,
    String title,
    String subtitle, {
    Color? iconCircleColor,
    bool matchLines = false,
  }) {
    final titleStyle = const TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      color: _paywallInk,
      height: 1.25,
    );
    final subtitleStyle = TextStyle(
      fontSize: 9,
      height: 1.3,
      color: Colors.grey.shade600,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(
        children: [
          if (iconCircleColor != null)
            _buildPaywallValueIcon(iconAsset, iconCircleColor)
          else
            SizedBox(
              width: _kPaywallValueIconSlotSize,
              height: _kPaywallValueIconSlotSize,
              child: Image.asset(
                iconAsset,
                width: _kPaywallValueIconSlotSize,
                height: _kPaywallValueIconSlotSize,
                fit: BoxFit.contain,
              ),
            ),
          const SizedBox(height: 8),
          if (matchLines)
            SizedBox(
              height: 30,
              width: double.infinity,
              child: Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: titleStyle,
              ),
            )
          else
            Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: titleStyle,
            ),
          SizedBox(height: matchLines ? 4 : 8),
          if (matchLines)
            SizedBox(
              height: 26,
              width: double.infinity,
              child: Text(
                subtitle,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: subtitleStyle,
              ),
            )
          else
            Text(
              subtitle,
              textAlign: TextAlign.center,
              maxLines: 3,
              style: subtitleStyle,
            ),
        ],
      ),
    );
  }

  Widget _buildPaywallSectionTitle() {
    // Card 2261 (iPad): the two decorative lines were stretched across the
    // whole free width, so they came out long and thick. On tablets they now
    // keep a short fixed width next to the heading. Phones are unchanged.
    final isTablet = MediaQuery.sizeOf(context).width > 600;
    Widget line(String asset, Alignment alignment) {
      final image = Image.asset(
        asset,
        height: 14,
        fit: BoxFit.fitWidth,
        errorBuilder: (_, __, ___) => Divider(color: Colors.grey.shade400),
      );
      if (!isTablet) return image;
      return Align(
        alignment: alignment,
        child: SizedBox(width: 48, height: 14, child: image),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
      child: Row(
        children: [
          Expanded(
            child: line('assets/Line 217.png', Alignment.centerRight),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              'Choose How You Want to Grow',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: _paywallInk,
              ),
            ),
          ),
          Expanded(
            child: line('assets/Line 216.png', Alignment.centerLeft),
          ),
        ],
      ),
    );
  }

  Widget _buildPaywallPlanRow(DashBoardController controller) {
    if (_products.isEmpty) {
      return const SizedBox.shrink();
    }
    if (_products.length == 1) {
      return _buildPlanCard(0, controller);
    }
    return Padding(
      padding: EdgeInsets.only(top: widget.showOnboardingLifetimeExit ? 16 : 4),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (int i = 0; i < _products.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: _buildPlanCard(i, controller)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPaywallTrustRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _paywallTrustItem(
              Icons.gpp_good_outlined,
              'Cancel anytime',
              'No commitment',
            ),
          ),
          Expanded(
            child: _paywallTrustItem(
              Icons.lock_outline,
              'Secure payment',
              '100% safe & trusted',
            ),
          ),
          Expanded(
            child: _paywallTrustItem(
              Icons.sync,
              'Restore anytime',
              'Access on all devices',
            ),
          ),
        ],
      ),
    );
  }

  Widget _paywallTrustItem(IconData icon, String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        children: [
          SizedBox(
            height: _kPaywallTrustIconSize + 4,
            child: Icon(
              icon,
              size: _kPaywallTrustIconSize,
              color: _paywallTrustIconColor,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: _paywallInk,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: TextStyle(
              fontSize: 9,
              height: 1.25,
              color: Colors.grey.shade600,
            ),
          ),
        ],
      ),
    );
  }

  double? _fakeOffer(ProductDetails product, DashBoardController controller) {
    if (_isSixMonthProductId(product.id)) {
      return double.tryParse(controller.sixMonthPlanValue ?? '');
    }
    if (_isOneYearProductId(product.id)) {
      final fromApi = double.tryParse(controller.oneYearPlanValue ?? '');
      if (fromApi != null && fromApi > 0) return fromApi;
      return double.tryParse(BibleInfo.oneYearPlanDiscount);
    }
    if (_isTwoYearProductId(product.id)) {
      return double.tryParse(BibleInfo.twoYearPlanDiscount);
    }
    if (_isLifetimeProductId(product.id)) {
      return double.tryParse(controller.lifeTimePlanValue ?? '');
    }
    return null;
  }

  String _getDiscountedPrice(
      ProductDetails product, DashBoardController controller) {
    final fakeOfferPercentage = _fakeOffer(product, controller);
    if (fakeOfferPercentage != null) {
      final fakePrice =
          calculateOriginalPrice(fakeOfferPercentage, product.rawPrice);
      if (_isOneYearProductId(product.id)) {
        return '${product.currencySymbol}${fakePrice.toStringAsFixed(0)}';
      }
      return '${product.currencySymbol}${fakePrice.toStringAsFixed(2)}';
    }
    return '';
  }

  String _getPlanTitle(int index) {
    if (_isSixMonthProductId(_products[index].id)) return '6 Months';
    if (_isOneYearProductId(_products[index].id)) return '1 Year';
    if (_isTwoYearProductId(_products[index].id)) return '2 Years';
    if (_isLifetimeProductId(_products[index].id)) return 'Lifetime';
    return _products[index].description;
  }

  String _getPlanSubtitle(int index) {
    if (_isSixMonthProductId(_products[index].id)) {
      return 'Build Your Faith Habit';
    }
    if (_isOneYearProductId(_products[index].id)) {
      return 'Best for Daily Spiritual Growth';
    }
    if (_isTwoYearProductId(_products[index].id)) {
      return 'Long-term Spiritual Companion';
    }
    if (_isLifetimeProductId(_products[index].id)) {
      return 'Long-term Spiritual Companion';
    }
    return '';
  }

  bool get _lifetimePlanSelected {
    if (_products.isEmpty ||
        selectedindex < 0 ||
        selectedindex >= _products.length) {
      return false;
    }
    return _isLifetimeProductId(_products[selectedindex].id);
  }

  /// Display only. 6 Months 1,000, 1 Year 2,000, Lifetime 5,000.
  /// Card 2310: every plan uses the same wording, "…, earn more free".
  String get _oneTimeCreditLine {
    if (_products.isEmpty ||
        selectedindex < 0 ||
        selectedindex >= _products.length) {
      return '2,000 AI credits, earn more free';
    }
    final id = _products[selectedindex].id;
    if (_isLifetimeProductId(id)) return '5,000 AI credits, earn more free';
    if (_isSixMonthProductId(id)) return '1,000 AI credits, earn more free';
    return '2,000 AI credits, earn more free';
  }

  Widget _buildOneTimeCreditLine() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF4E4),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.card_giftcard,
              size: 16,
              color: Color(0xFFE08A1C),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                _oneTimeCreditLine,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFC56A12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String get _currentBonusLabel {
    String label = "Get 5,000 Bonus credits with this plan";
    if (_products.isNotEmpty &&
        selectedindex >= 0 &&
        selectedindex < _products.length) {
      final currentId = _products[selectedindex].id;
      if (_isSixMonthProductId(currentId)) {
        label = "Get 1,000 Bonus credits with this plan";
      } else if (_isOneYearProductId(currentId)) {
        label = "Get 1,000 Bonus credits with this plan";
      } else if (_isLifetimeProductId(currentId)) {
        label = "Get 5,000 Bonus credits with this plan";
      }
    }
    return label;
  }

  String get _currentBonusHighlight {
    String highlight = "5,000 Bonus credits";
    if (_products.isNotEmpty &&
        selectedindex >= 0 &&
        selectedindex < _products.length) {
      final currentId = _products[selectedindex].id;
      if (_isSixMonthProductId(currentId)) {
        highlight = "1,000 Bonus credits";
      } else if (_isOneYearProductId(currentId)) {
        highlight = "1,000 Bonus credits";
      } else if (_isLifetimeProductId(currentId)) {
        highlight = "5,000 Bonus credits";
      }
    }
    return highlight;
  }

  String? _getBadgeText(int index, DashBoardController controller) {
    final fakeOfferValue = _fakeOffer(_products[index], controller);
    if (_isOneYearProductId(_products[index].id)) {
      if (fakeOfferValue != null && fakeOfferValue > 0) {
        return 'Save ${fakeOfferValue.toStringAsFixed(0)}%';
      }
      return null;
    }
    if (_isTwoYearProductId(_products[index].id)) {
      if (fakeOfferValue != null && fakeOfferValue > 0) {
        return 'Save ${fakeOfferValue.toStringAsFixed(0)}%';
      }
      return 'Best Value';
    }
    if (_isLifetimeProductId(_products[index].id)) {
      return 'Best Value';
    }
    return null;
  }

  String _planBadgeLabel(int index, String? badgeText) {
    if (_isOneYearProductId(_products[index].id)) {
      return 'MOST POPULAR';
    }
    if (_isTwoYearProductId(_products[index].id)) {
      return 'BEST VALUE';
    }
    if (_isLifetimeProductId(_products[index].id)) {
      return 'BEST VALUE';
    }
    return badgeText ?? '';
  }

  String _planCenterIconAsset(int index) {
    if (_isSixMonthProductId(_products[index].id)) {
      return _paywallIconPlant;
    }
    if (_isOneYearProductId(_products[index].id)) {
      return _paywallIconCrown;
    }
    return _paywallIconLowerCost;
  }

  double _planCenterIconPadding(int index) {
    return _planCenterIconAsset(index) == _paywallIconLowerCost
        ? _kPaywallLowerCostIconPadding
        : _kPaywallPlanIconPadding;
  }

  double _planCenterIconInnerSize(int index) {
    final padding = _planCenterIconPadding(index);
    return _kPaywallPlanIconSize - (padding * 2);
  }

  Widget _buildPlanCard(int index, DashBoardController controller) {
    final oneTimeUi = widget.showOnboardingLifetimeExit;
    final isSelected = selectedindex == index;
    final discountedPrice = _getDiscountedPrice(_products[index], controller);
    final badgeText = _getBadgeText(index, controller);
    final badgeLabel = _planBadgeLabel(index, badgeText);
    final isSixMonth = _isSixMonthProductId(_products[index].id);
    final isOneYear = _isOneYearProductId(_products[index].id);
    final isTwoYear = _isTwoYearProductId(_products[index].id);
    final isLifetime = _isLifetimeProductId(_products[index].id);
    final isLongTerm = isTwoYear || isLifetime;

    final themedAccent = isOneYear
        ? const Color(0xFF7B1FA2)
        : isLongTerm
            ? const Color(0xFF388E3C)
            : const Color(0xFF5D4037);
    final accent = isSelected ? themedAccent : const Color(0xFF5D4037);
    final bg = isSelected
        ? (isOneYear
            ? const Color(0xFFFAF5FC)
            : isLongTerm
                ? const Color(0xFFF5FBF6)
                : Colors.white)
        : Colors.white;
    final border = isSelected ? themedAccent : Colors.grey.shade300;

    String? bottomBanner;
    if (oneTimeUi) {
      if (isSelected) {
        bottomBanner = 'SELECTED';
      } else if (isLifetime) {
        bottomBanner = 'PAY ONCE';
      }
    } else if (isTwoYear) {
      bottomBanner = 'LOWEST COST';
    } else if (isSelected && isOneYear && badgeText != null) {
      bottomBanner = badgeText.toUpperCase();
    } else if (isSelected && isLifetime) {
      bottomBanner = 'LOWEST COST';
    }

    final borderWidth = isSelected ? 2.0 : 1.0;
    final hasBadge = badgeLabel.isNotEmpty;
    final bannerAccent = isTwoYear ? themedAccent : accent;

    Widget? badgeWidget;
    if (hasBadge) {
      badgeWidget = Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: oneTimeUi ? themedAccent : accent,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: (oneTimeUi ? themedAccent : accent).withValues(alpha: 0.35),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (oneTimeUi && (isOneYear || isLongTerm)) ...[
              Icon(
                isOneYear ? Icons.star_rounded : Icons.emoji_events_rounded,
                size: 12,
                color: Colors.white,
              ),
              const SizedBox(width: 3),
            ],
            Text(
              badgeLabel,
              maxLines: 1,
              style: const TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      );
    }

    return InkWell(
      onTap: () {
        setState(() {
          selectedindex = index;
        });
        if (index >= 0 && index < _products.length) {
          final planId = _products[index].id;
          final meta = _mpPriceMeta(planId);
          unawaited(MixpanelAnalyticsService.trackPaywallPlanSelected(
            paywallId: _mpPaywallId,
            paywallType: _mpPaywallType,
            planId: planId,
            isTrial: meta.isTrial,
            trigger: _mpTrigger,
          ));
        }
      },
      borderRadius: BorderRadius.circular(14),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!oneTimeUi) const SizedBox(height: 24),
              Expanded(
                child: Container(
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: border, width: borderWidth),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.18),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: Column(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 14),
                      child: Column(
                        children: [
                          Text(
                            _getPlanTitle(index),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: isSixMonth ? 14 : 15,
                              fontWeight: FontWeight.w800,
                              color: isSelected && !isSixMonth
                                  ? accent
                                  : _paywallInk,
                            ),
                          ),
                          const SizedBox(height: 4),
                          SizedBox(
                            height: _kPlanSubtitleBlockHeight,
                            child: Text(
                              _getPlanSubtitle(index),
                              textAlign: TextAlign.center,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9,
                                height: 1.2,
                                color: isSelected && !isSixMonth
                                    ? accent.withValues(alpha: 0.8)
                                    : Colors.grey.shade600,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Image.asset(
                            _planCenterIconAsset(index),
                            width: _kPaywallPlanIconSize,
                            height: _kPaywallPlanIconSize,
                            fit: BoxFit.contain,
                          ),
                          const Spacer(),
                          if (oneTimeUi &&
                              isLifetime &&
                              BibleInfo.paywallShowLifetimeWasPrice &&
                              _products[index].currencyCode == 'USD')
                            Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: Text(
                                BibleInfo.paywallLifetimeWasPriceUsd,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  height: 1.0,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF9A9181),
                                  decoration: TextDecoration.lineThrough,
                                  decorationColor: Color(0xFF9A9181),
                                ),
                              ),
                            ),
                          if (oneTimeUi)
                            Text(
                              _products[index].price,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 17,
                                height: 1.1,
                                fontWeight: FontWeight.w800,
                                color: isSelected && !isSixMonth
                                    ? accent
                                    : _paywallInk,
                              ),
                            )
                          else
                            SizedBox(
                              height: _kPlanPriceBlockHeight,
                              width: double.infinity,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  SizedBox(
                                    height: 14,
                                    child: discountedPrice.isNotEmpty
                                        ? Text(
                                            discountedPrice,
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 10,
                                              height: 1.1,
                                              color: isSelected
                                                  ? accent.withValues(
                                                      alpha: 0.65)
                                                  : Colors.grey.shade500,
                                              decoration:
                                                  TextDecoration.lineThrough,
                                            ),
                                          )
                                        : null,
                                  ),
                                  Text(
                                    _products[index].price,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 17,
                                      height: 1.1,
                                      fontWeight: FontWeight.w800,
                                      color: isSelected && !isSixMonth
                                          ? accent
                                          : _paywallInk,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    height: _kPlanBottomBannerHeight,
                    width: double.infinity,
                    child: bottomBanner != null
                        ? DecoratedBox(
                            decoration: BoxDecoration(
                              color: oneTimeUi
                                  ? (isOneYear
                                      ? const Color(0xFFF3E8FA)
                                      : isLifetime
                                          ? const Color(0xFFE7F6E4)
                                          : themedAccent.withValues(alpha: 0.12))
                                  : (isOneYear
                                      ? themedAccent
                                      : bannerAccent.withValues(alpha: 0.14)),
                              borderRadius: const BorderRadius.only(
                                bottomLeft: Radius.circular(12),
                                bottomRight: Radius.circular(12),
                              ),
                            ),
                            child: Center(
                              child: oneTimeUi
                                  ? Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        if (isSelected) ...[
                                          Icon(Icons.check_circle,
                                              size: 13, color: accent),
                                          const SizedBox(width: 4),
                                        ],
                                        Text(
                                          bottomBanner,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: accent,
                                            letterSpacing: 0.4,
                                          ),
                                        ),
                                      ],
                                    )
                                  : Text(
                                      bottomBanner,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: isOneYear
                                            ? Colors.white
                                            : bannerAccent,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                            ),
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
          if (hasBadge && badgeWidget != null)
            Positioned(
              top: oneTimeUi ? -11 : 0,
              left: 2,
              right: 2,
              height: oneTimeUi ? null : 24,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: badgeWidget,
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<TextSpan> _buildHighlightedText(
      String text, List<String> highlightWords, BuildContext context) {
    List<TextSpan> spans = [];
    String remainingText = text;
    final highlightColor = CommanColor.isDarkTheme(context)
        ? Colors.white
        : const Color(0xFF805531);

    while (remainingText.isNotEmpty) {
      int earliestIndex = -1;
      String? foundWord;

      // Find the earliest occurrence of any highlight word
      for (String word in highlightWords) {
        int index = remainingText.toLowerCase().indexOf(word.toLowerCase());
        if (index != -1 && (earliestIndex == -1 || index < earliestIndex)) {
          earliestIndex = index;
          foundWord = word;
        }
      }

      if (earliestIndex == -1) {
        // No more highlights, add remaining text
        spans.add(TextSpan(text: remainingText));
        break;
      } else {
        // Add text before highlight
        if (earliestIndex > 0) {
          spans.add(TextSpan(text: remainingText.substring(0, earliestIndex)));
        }

        // Add highlighted word
        final actualWord = remainingText.substring(
            earliestIndex, earliestIndex + foundWord!.length);
        spans.add(TextSpan(
          text: actualWord,
          style: TextStyle(
            color: highlightColor,
            fontWeight: FontWeight.w700,
          ),
        ));

        // Update remaining text
        remainingText =
            remainingText.substring(earliestIndex + foundWord.length);
      }
    }

    return spans;
  }

  Widget _buildFeatureItem(String image, String text,
      {List<String>? highlightWords}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 50),
      child: Row(
        // mainAxisAlignment: MainAxisAlignment.center,
        // crossAxisAlignment: CrossAxisAlignment.center,
        // mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(image, width: 28, height: 28), // ✅ use image, not Icon
          const SizedBox(width: 12),
          highlightWords != null && highlightWords.isNotEmpty
              ? RichText(
                  textAlign: TextAlign.center,
                  text: TextSpan(
                    style: TextStyle(
                        fontSize: 14, color: CommanColor.whiteBlack(context)),
                    children:
                        _buildHighlightedText(text, highlightWords, context),
                  ),
                )
              : Text(
                  text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 14, color: CommanColor.whiteBlack(context)),
                ),
        ],
      ),
    );
  }
}

/// Exit Offer Bottom Sheet Content Widget with countdown timer
class _ExitOfferBottomSheetContent extends StatefulWidget {
  final GetAudioModelDataSubFields exitOffer;
  final String lifetimePrice;
  final String originalLifetimePrice;
  final double screenWidth;
  final int initialMinutes;
  final int initialSeconds;
  final VoidCallback onUnlockPremium;
  final VoidCallback onMaybeLater;

  const _ExitOfferBottomSheetContent({
    required this.exitOffer,
    required this.lifetimePrice,
    required this.originalLifetimePrice,
    required this.screenWidth,
    required this.initialMinutes,
    required this.initialSeconds,
    required this.onUnlockPremium,
    required this.onMaybeLater,
  });

  @override
  State<_ExitOfferBottomSheetContent> createState() =>
      _ExitOfferBottomSheetContentState();
}

class _ExitOfferBottomSheetContentState
    extends State<_ExitOfferBottomSheetContent> {
  Timer? _countdownTimer;
  late int _countdownMinutes;
  late int _countdownSeconds;

  @override
  void initState() {
    super.initState();
    _countdownMinutes = widget.initialMinutes;
    _countdownSeconds = widget.initialSeconds;
    _startCountdown();
  }

  void _startCountdown() {
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        setState(() {
          if (_countdownSeconds > 0) {
            _countdownSeconds--;
          } else if (_countdownMinutes > 0) {
            _countdownMinutes--;
            _countdownSeconds = 59;
          } else {
            timer.cancel();
          }
        });
      } else {
        timer.cancel();
      }
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop:
          false, // Prevent back button dismissal on iPad - user must take action
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(24),
            topRight: Radius.circular(24),
          ),
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(24),
                  topRight: Radius.circular(24),
                ),
                child: SizedBox(
                  height: widget.screenWidth > 450 ? 160 : 140,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.asset(
                        'assets/paywall-bg.png',
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.05),
                              Colors.white,
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFF4E342E),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Text(
                                'LIMITED TIME OFFER',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ),
                            const Spacer(),
                            const Text(
                              'Lifetime Premium',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF2D2D3A),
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RichText(
                      textAlign: TextAlign.center,
                      text: TextSpan(
                        style: TextStyle(
                          fontSize: widget.screenWidth > 450 ? 15 : 14,
                          color: const Color(0xFF2D2D3A),
                          height: 1.4,
                        ),
                        children: [
                          const TextSpan(
                            text: 'Unlock every Premium Bible feature. ',
                          ),
                          TextSpan(
                            text: widget.exitOffer.item_2?.contains('%') == true
                                ? widget.exitOffer.item_2!
                                : '30% Off',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF7B1FA2),
                            ),
                          ),
                          const TextSpan(text: ' for a limited time.'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3E5F5),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFCE93D8),
                        ),
                      ),
                      child: Column(
                        children: [
                          if (widget.originalLifetimePrice !=
                                  widget.lifetimePrice &&
                              widget.originalLifetimePrice.isNotEmpty)
                            Text(
                              widget.originalLifetimePrice,
                              style: TextStyle(
                                fontSize: 16,
                                color: Colors.grey.shade600,
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                          Text(
                            widget.lifetimePrice,
                            style: TextStyle(
                              fontSize: widget.screenWidth > 450 ? 32 : 28,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF7B1FA2),
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'One-Time Blessing. Lifetime Access.',
                            style: TextStyle(
                              fontSize: 13,
                              color: Color(0xFF5D4037),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.access_time,
                                  size: 15, color: Colors.red.shade700),
                              const SizedBox(width: 6),
                              Text(
                                'Offer ends in ${_countdownMinutes.toString().padLeft(2, '0')}:${_countdownSeconds.toString().padLeft(2, '0')}',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.red.shade700,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () {
                          _countdownTimer?.cancel();
                          widget.onUnlockPremium();
                        },
                        style: ElevatedButton.styleFrom(
                          padding: EdgeInsets.zero,
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(28),
                          ),
                        ),
                        child: Ink(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFFE07A3A),
                                Color(0xFFC45A1F),
                                Color(0xFF9E4A18),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(28),
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            alignment: Alignment.center,
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Start Growing Today',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                                SizedBox(width: 4),
                                Icon(Icons.chevron_right,
                                    color: Colors.white, size: 20),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        _countdownTimer?.cancel();
                        widget.onMaybeLater();
                      },
                      child: const Text(
                        'Continue with Limited Access',
                        style: TextStyle(
                          fontSize: 14,
                          color: Color(0xFF757575),
                          decoration: TextDecoration.underline,
                          decorationColor: Color(0xFF757575),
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
    );
  }
}
