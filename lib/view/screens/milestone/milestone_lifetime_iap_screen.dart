import 'package:biblebookapp/controller/dashboard_controller.dart';
import 'package:biblebookapp/services/paywall_preload_service.dart';
import 'package:biblebookapp/view/constants/colors.dart';
import 'package:biblebookapp/view/constants/share_preferences.dart';
import 'package:biblebookapp/view/constants/theme_provider.dart';
import 'package:biblebookapp/view/screens/dashboard/constants.dart';
import 'package:biblebookapp/view/screens/intro_subcribtion_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

enum MilestoneLifetimeKind { scripture, prayer }

/// Themed offer screen after milestone (chat vs prayer copy).
/// Unlock runs IAP via a transparent [SubscriptionScreen] host (store sheet only).
class MilestoneLifetimeIapScreen extends StatefulWidget {
  const MilestoneLifetimeIapScreen({super.key, required this.kind});

  final MilestoneLifetimeKind kind;

  @override
  State<MilestoneLifetimeIapScreen> createState() =>
      _MilestoneLifetimeIapScreenState();
}

class _MilestoneLifetimeIapScreenState extends State<MilestoneLifetimeIapScreen> {
  /// Display price for the 1-year plan (from store when available).
  String _oneYearPrice = '\$19.99';
  String _oneYearComparePrice = '\$99.99';

  @override
  void initState() {
    super.initState();
    _loadOneYearPlanPrice();
  }

  void _loadOneYearPlanPrice() {
    final products = PaywallPreloadService.getPreloadedProducts();
    for (final product in products) {
      // Same 1-year SKU as the main paywall (auto-renew), never classic non-renewing.
      if (BibleInfo.isAutoRenewablePaywallMode) {
        if (!BibleInfo.isArOneYearProductId(product.id)) continue;
      } else {
        final id = product.id.toLowerCase();
        if (!id.contains('oneyear') || BibleInfo.isArOneYearProductId(product.id)) {
          continue;
        }
      }
      if (mounted) {
        setState(() {
          _oneYearPrice = product.price;
        });
      }
      return;
    }
  }

  /// Same premium check as the main paywall (plan + expiry, incl. previous version).
  Future<bool> _hasActivePremium() => BibleInfo.hasActivePremiumPlan();

  /// Same Restore alert as the main paywall's "already on this plan" dialog.
  Future<bool> _askRestore(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text(
            "You're Already on this Plan",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          content: const Text(
            "Would You like to Restore it ?",
            style: TextStyle(fontSize: 16),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text("Cancel", style: TextStyle(fontSize: 16)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: CommanColor.lightModePrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text(
                "Yes, Restore",
                style: TextStyle(fontSize: 16, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
    return result == true;
  }

  /// True while a buy / restore is open, so a second tap cannot start another.
  bool _purchaseOpen = false;

  Future<void> _openInvisibleLifetimePurchase(BuildContext context) async {
    if (_purchaseOpen) return;
    _purchaseOpen = true;
    try {
      await _runInvisibleLifetimePurchase(context);
    } finally {
      _purchaseOpen = false;
    }
  }

  Future<void> _runInvisibleLifetimePurchase(BuildContext context) async {
    final sixMonth = await SharPreferences.getString('sixMonthPlan') ??
        BibleInfo.sixMonthPlanid;
    final oneYear = BibleInfo.isAutoRenewablePaywallMode
        ? BibleInfo.arOneYearPlanid
        : (await SharPreferences.getString('oneYearPlan') ??
            BibleInfo.oneYearPlanid);
    final lifeTime =
        await SharPreferences.getString('lifeTimePlan') ?? BibleInfo.lifeTimePlanid;

    if (!context.mounted) return;

    final checkad = widget.kind == MilestoneLifetimeKind.scripture
        ? 'milestone_scripture_lifetime'
        : 'milestone_prayer_lifetime';

    // Already purchased (e.g. previous version): offer Restore instead of buy.
    var restoreOnly = false;
    if (await _hasActivePremium()) {
      if (!context.mounted) return;
      restoreOnly = await _askRestore(context);
      if (!restoreOnly) return;
    }
    if (!context.mounted) return;

    // Plan slot: 0=6mo, 1=1yr, 2=2yr, 3=lifetime — purchase the 1-year plan.
    final ok = await Navigator.of(context).push<bool>(
      PageRouteBuilder<bool>(
        opaque: false,
        barrierDismissible: false,
        barrierColor: Colors.transparent,
        pageBuilder: (ctx, _, __) => SubscriptionScreen(
          sixMonthPlan: sixMonth,
          oneYearPlan: oneYear,
          lifeTimePlan: lifeTime,
          checkad: checkad,
          initialSelectedPlanIndex: 1,
          autoStartSelectedPlanPurchase: !restoreOnly,
          autoStartRestore: restoreOnly,
          invisiblePurchaseHost: true,
        ),
      ),
    );

    // The purchase host is closed: its Processing loader must not stay up.
    try {
      await EasyLoading.dismiss();
    } catch (_) {}

    if (!context.mounted) return;
    if (Get.isRegistered<DashBoardController>()) {
      await Get.find<DashBoardController>().refreshPremiumStatusFromPrefs();
    }
    // Close after success, or if premium is now active even when the host
    // did not return true (iOS restored / already-owned).
    final success = ok == true || await BibleInfo.hasActivePremiumPlan();
    if (success && context.mounted) {
      Navigator.of(context).maybePop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    final isDark = themeProvider.themeMode == ThemeMode.dark;
    final brown = const Color(0xFF5C4033);
    final cream = isDark ? CommanColor.darkPrimaryColor : const Color(0xFFF5F0E6);

    final isScripture = widget.kind == MilestoneLifetimeKind.scripture;
    final title = isScripture
        ? 'Deepen Your Journey in Scripture'
        : 'Strengthen Your Prayer Life';
    final features = isScripture
        ? const [
            'Ask Questions About Any Scripture',
            'Instant Verse Explanations',
            'AI-Assisted Bible Study',
            'Deeper Spiritual Understanding',
          ]
        : const [
            'Generate Personalized Prayers',
            'Pray for Any Situation',
            'AI-Assisted Prayer Guidance',
            'Strengthen Your Faith Daily',
          ];

    final subtitleStyle = TextStyle(
      fontSize: 14,
      color: isDark ? Colors.white70 : Colors.black87,
      overflow: TextOverflow.ellipsis,
    );

    final offColor = isDark ? const Color(0xFFFFB4AB) : Colors.red.shade700;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          Column(
            children: [
              SizedBox(
                height: 200,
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
                            Colors.black.withValues(alpha: 0.08),
                            Colors.white,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ColoredBox(
                  color: cream,
                  child: SafeArea(
                    top: false,
                    child: Stack(
                      children: [
                        SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                title,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'Georgia',
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                  color: isDark ? Colors.white : brown,
                                  height: 1.2,
                                ),
                              ),
                  const SizedBox(height: 12),
                  Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.45,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                      children: [
                        TextSpan(
                            text: isScripture
                                ? 'Continue exploring '
                                : 'Continue seeking '),
                        TextSpan(
                          text: isScripture ? 'God\'s Word' : 'God\'s',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(
                          text: isScripture
                              ? ' with deeper understanding and spiritual insight with AI-assisted study.'
                              : ' guidance through heartfelt prayers with AI-assisted support.',
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.topCenter,
                    children: [
                      Container(
                        margin: const EdgeInsets.only(top: 14),
                        padding: const EdgeInsets.fromLTRB(16, 24, 16, 18),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.06)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: brown.withValues(alpha: 0.35),
                            width: 1.5,
                          ),
                        ),
                        child: Column(
                          children: [
                            Text(
                              '1 YEAR ACCESS',
                              style: TextStyle(
                                fontFamily: 'Georgia',
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: isDark ? Colors.white : brown,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Annual Plan',
                              textAlign: TextAlign.center,
                              style: subtitleStyle,
                            ),
                            const SizedBox(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(
                                  _oneYearComparePrice,
                                  style: TextStyle(
                                    decoration: TextDecoration.lineThrough,
                                    fontSize: 14,
                                    color: isDark
                                        ? Colors.white54
                                        : Colors.grey.shade600,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  _oneYearPrice,
                                  style: TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w800,
                                    color: isDark ? Colors.white : brown,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '- 80% OFF',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: offColor,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            ...features.map(
                              (f) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(Icons.check_circle,
                                        size: 20, color: brown),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        f,
                                        style: TextStyle(
                                          fontSize: 13,
                                          height: 1.35,
                                          color: isDark
                                              ? Colors.white
                                              : Colors.black87,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade100
                                  .withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                  color: Colors.amber.shade700
                                      .withValues(alpha: 0.5)),
                            ),
                            child: Text(
                              'Limited-Time Blessing',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: brown,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  ElevatedButton(
                    onPressed: () => _openInvisibleLifetimePurchase(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: brown,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(28),
                      ),
                    ),
                    child: const Text(
                      'Unlock 1 Year Access',
                      style: TextStyle(
                        fontFamily: 'Georgia',
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Bonus credits are added to wallet after purchase',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? Colors.white54 : Colors.grey.shade700,
                    ),
                  ),
                            ],
                          ),
                        ),
                        Positioned(
                          top: 4,
                          right: 4,
                          child: IconButton(
                            icon: Icon(
                              Icons.close,
                              color: isDark ? Colors.white70 : brown,
                            ),
                            style: IconButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              padding: const EdgeInsets.all(10),
                            ),
                            onPressed: () =>
                                Navigator.of(context).maybePop(),
                            tooltip: 'Close',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
