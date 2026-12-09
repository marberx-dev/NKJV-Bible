import 'dart:convert';

import 'package:biblebookapp/view/constants/constant.dart';
import 'package:biblebookapp/view/screens/dashboard/constants.dart';
import 'package:biblebookapp/view/screens/intro_subcribtion_screen.dart';
import 'package:biblebookapp/view/screens/multi_select_paywall.dart';
import 'package:biblebookapp/view/screens/yearly_trial_paywall.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:internet_connection_checker_plus/internet_connection_checker_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Routes to the visible paywall UI based on [BibleInfo.paywallShows].
/// IAP / restore always run through [SubscriptionScreen] (invisible host when multi).
class PaywallNavigation {
  PaywallNavigation._();

  static const _offlinePaywallToast =
      "You're offline. Please check your internet connection and try again.";

  static bool get _useArProductIds => BibleInfo.isAutoRenewablePaywallMode;

  /// Paywall 1 and 2 use the auto-renewable plan IDs.
  /// AR 6M / classic 6M stay in constants for fallback/restore only.
  static String _sixMonthIdForVisiblePaywall(String sixMonthPlan) =>
      _useArProductIds
          ? BibleInfo.arOneMonthPlanid
          : BibleInfo.oneMonthPlanid;

  static String _oneYearIdForVisiblePaywall(String oneYearPlan) =>
      _useArProductIds ? BibleInfo.arOneYearPlanid : oneYearPlan;

  static Widget buildVisiblePaywall({
    required String sixMonthPlan,
    required String oneYearPlan,
    required String lifeTimePlan,
    required String checkad,
    bool fromHomeExitOffer = false,
    bool selectLifetime = false,
    String? onboardingIntent,
  }) {
    final six = _sixMonthIdForVisiblePaywall(sixMonthPlan);
    final year = _oneYearIdForVisiblePaywall(oneYearPlan);
    if (BibleInfo.isProPaywall) {
      return YearlyTrialPaywall(
        sixMonthPlan: six,
        oneYearPlan: year,
        lifeTimePlan: lifeTimePlan,
        checkad: checkad,
      );
    }
    if (BibleInfo.paywallShows == 1) {
      return MultiSelectPaywall(
        sixMonthPlan: six,
        oneYearPlan: year,
        lifeTimePlan: lifeTimePlan,
        checkad: checkad,
        selectLifetime: selectLifetime,
        onboardingIntent: onboardingIntent,
      );
    }
    return SubscriptionScreen(
      sixMonthPlan: six,
      oneYearPlan: year,
      lifeTimePlan: lifeTimePlan,
      checkad: checkad,
      fromHomeExitOffer: fromHomeExitOffer,
    );
  }

  /// Same choice as onboarding: study / a bit of everything keep the one-time
  /// paywall. Ask / pray keep the current auto-renew paywall.
  static Future<String?> savedOnboardingIntent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('faith_survey_v1');
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final purpose = decoded['purpose'];
        if (purpose is String && purpose.isNotEmpty) return purpose;
      }
    } catch (_) {}
    return null;
  }

  static bool isOneTimeOnboardingIntent(String? intent) =>
      intent == 'study' || intent == 'all';

  /// Main paywall for a saved onboarding answer. Study / a bit of everything
  /// keep the one-time paywall. Ask / pray keep the current auto-renew paywall.
  static Widget paywallForIntent({
    required String? intent,
    required String sixMonthPlan,
    required String oneYearPlan,
    required String lifeTimePlan,
    required String checkad,
    bool fromHomeExitOffer = false,
    bool selectLifetime = false,
  }) {
    if (isOneTimeOnboardingIntent(intent)) {
      return SubscriptionScreen(
        sixMonthPlan: BibleInfo.sixMonthPlanid,
        oneYearPlan: BibleInfo.oneYearPlanid,
        lifeTimePlan: BibleInfo.lifeTimePlanid,
        checkad: checkad,
        initialSelectedPlanIndex: selectLifetime ? 2 : null,
        showOnboardingLifetimeExit: true,
        onboardingIntent: intent,
      );
    }
    return buildVisiblePaywall(
      sixMonthPlan: sixMonthPlan,
      oneYearPlan: oneYearPlan,
      lifeTimePlan: lifeTimePlan,
      checkad: checkad,
      fromHomeExitOffer: fromHomeExitOffer,
      selectLifetime: selectLifetime,
    );
  }

  static Future<T?> openStacked<T>({
    required String sixMonthPlan,
    required String oneYearPlan,
    required String lifeTimePlan,
    required String checkad,
    bool fromHomeExitOffer = false,
    bool selectLifetime = false,
  }) async {
    // Offline / 2G / no data: do not open paywall — toast only.
    if (!await InternetConnection().hasInternetAccess) {
      Constants.showToast(_offlinePaywallToast, 3000);
      return null;
    }
    final intent = await savedOnboardingIntent();
    return Get.to<T>(
      () => paywallForIntent(
        intent: intent,
        sixMonthPlan: sixMonthPlan,
        oneYearPlan: oneYearPlan,
        lifeTimePlan: lifeTimePlan,
        checkad: checkad,
        fromHomeExitOffer: fromHomeExitOffer,
        selectLifetime: selectLifetime,
      ),
      transition: SubscriptionScreen.paywallRouteTransition,
      duration: SubscriptionScreen.paywallRouteDuration,
    );
  }
}
