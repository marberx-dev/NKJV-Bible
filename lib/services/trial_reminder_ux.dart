import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:biblebookapp/services/analytics/mixpanel_analytics_service.dart';
import 'package:biblebookapp/services/premium_entitlement_label_sync.dart';
import 'package:biblebookapp/view/screens/dashboard/constants.dart';
import 'package:biblebookapp/view/widget/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Trial reminder UX only (Day 0 screen / Day 2 push / drawer row).
/// Does not change purchase, restore, or IAP validation.
class TrialReminderUx {
  TrialReminderUx._();

  static const _freeUntilKey = 'trial_ux_free_until';
  /// Used only when the store's trial length is not known.
  static const _trialDays = 3;

  /// Trial length in days, saved by the paywall from the store product when
  /// the buy button is tapped (3-day trial = 3, 7-day trial = 7).
  static const _trialDaysKey = 'trial_ux_days';

  /// When the trial was marked as started (ISO time).
  static const _startedAtKey = 'trial_ux_started_at';

  static Future<int> trialDays() async {
    final prefs = await SharedPreferences.getInstance();
    final days = prefs.getInt(_trialDaysKey) ?? _trialDays;
    return days > 0 ? days : _trialDays;
  }

  static Future<void> setTrialDays(int days) async {
    if (days <= 0) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_trialDaysKey, days);
  }

  /// Paywall switch "I want to try the app for free": on = send the one
  /// trial-end reminder. Default on.
  static const _reminderWantedKey = 'trial_reminder_wanted';

  static Future<bool> reminderWanted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_reminderWantedKey) ?? true;
  }

  static Future<void> setReminderWanted(bool on) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_reminderWantedKey, on);
  }

  static const _weekdayShort = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];
  static const _monthShort = [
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

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Last free calendar day (Day 2 of a 3-day trial). Same math as yearly trial paywall.
  static DateTime freeUntilFromStart([DateTime? now, int days = _trialDays]) {
    final today = _dateOnly(now ?? DateTime.now());
    final planBegins = today.add(Duration(days: days > 0 ? days : _trialDays));
    return planBegins.subtract(const Duration(days: 1));
  }

  static String formatFreeUntil(DateTime date) {
    final week = _weekdayShort[date.weekday - 1];
    return '$week, ${date.day} ${_monthShort[date.month - 1]}';
  }

  static String formatWeekdayShort(DateTime date) =>
      _weekdayShort[date.weekday - 1];

  /// Subscriptions that use the 3-day trial confirmation UX.
  /// Lifetime and Exit Offer yearly have no free trial → Premium Unlocked instead.
  static Future<bool> shouldShowTrialStartedFlow() async {
    final id =
        (await PremiumEntitlementLabelSync.readLastProductId() ?? '')
            .toLowerCase()
            .trim();
    if (id.contains('lifetime')) return false;
    // Exit (`oneyearautoexit`) contains "oneyear" but is not a free-trial SKU.
    if (BibleInfo.isExitOfferYearlyProductId(id)) return false;
    if (id.isEmpty) return true;
    if (id.contains('oneyear') ||
        id.contains('1year') ||
        BibleInfo.isArOneYearProductId(id) ||
        id.contains('sixmonth') ||
        id.contains('6month') ||
        id.contains('onemonth') ||
        BibleInfo.isOneMonthProductId(id) ||
        BibleInfo.isArSixMonthProductId(id)) {
      return true;
    }
    return !id.contains('lifetime');
  }

  static Future<DateTime?> readFreeUntil() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_freeUntilKey);
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  /// Persist free-until + schedule the one Day-2 local push (HTML copy).
  static Future<DateTime> markTrialStartedAndScheduleReminder({
    bool schedulePush = true,
  }) async {
    final days = await trialDays();
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    // Keep the first start time if this is called again inside the same
    // trial, so the reminder does not move later.
    var startedAt = now;
    final savedStart = DateTime.tryParse(prefs.getString(_startedAtKey) ?? '');
    if (savedStart != null &&
        !savedStart.isAfter(now) &&
        now.difference(savedStart) < Duration(days: days)) {
      startedAt = savedStart;
    } else {
      await prefs.setString(_startedAtKey, now.toIso8601String());
    }
    final freeUntil = freeUntilFromStart(startedAt, days);
    await prefs.setString(_freeUntilKey, freeUntil.toIso8601String());
    // The paywall switch decides whether the reminder is sent.
    if (schedulePush && await reminderWanted()) {
      await scheduleTrialEndPush(startedAt: startedAt, days: days);
      unawaited(MixpanelAnalyticsService.trackTrialReminderScheduled());
    }
    return freeUntil;
  }

  /// Tap action: open the Premium Active / Manage Premium screen.
  static const openManagePremiumAction = 'open_manage_premium';

  /// One push exactly 24 hours before the trial ends
  /// (trial end = start + trial length; reminder = trial end - 24h).
  static Future<void> scheduleTrialEndPush({
    required DateTime startedAt,
    required int days,
    bool promptForPermission = true,
  }) async {
    final trialEnds = startedAt.add(Duration(days: days));
    final when = trialEnds.subtract(const Duration(hours: 24));
    final renewLabel = formatWeekdayShort(trialEnds);
    await NotificationsServices().scheduleTrialEndReminder(
      when: when,
      title: 'Your premium continues tomorrow 🌿',
      body:
          'Day $days of $days — your plan renews $renewLabel. Nothing to do to keep your AI study & ad-free reading. Manage anytime in Settings.',
      payload: openManagePremiumAction,
      promptForPermission: promptForPermission,
    );
  }

  /// Re-arm the same 24h reminder after a relaunch so an already scheduled
  /// notification keeps the tap payload and the current copy.
  static Future<void> reschedulePendingReminderIfNeeded() async {
    try {
      if (!await reminderWanted()) {
        await NotificationsServices().cancelTrialEndReminder();
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final startedAt =
          DateTime.tryParse(prefs.getString(_startedAtKey) ?? '');
      if (startedAt == null) return;
      final days = await trialDays();
      final when = startedAt
          .add(Duration(days: days))
          .subtract(const Duration(hours: 24));
      if (!when.isAfter(DateTime.now())) return;
      await scheduleTrialEndPush(
        startedAt: startedAt,
        days: days,
        promptForPermission: false,
      );
    } catch (e) {
      debugPrint('Trial reminder reschedule failed: $e');
    }
  }

  static Future<TrialDrawerState> drawerState() async {
    final freeUntil = await readFreeUntil();
    if (freeUntil == null) return TrialDrawerState.none;
    final today = _dateOnly(DateTime.now());
    final last = _dateOnly(freeUntil);
    final renewDay = last.add(const Duration(days: 1));
    if (today.isAfter(last)) {
      return TrialDrawerState.none;
    }
    final renewLabel = formatWeekdayShort(renewDay);
    if (today == last) {
      return TrialDrawerState(
        showTrialBadge: true,
        showEndingCard: true,
        title: 'Trial ends today',
        body:
            'Premium continues $renewLabel — AI study & ad-free reading. Tap to manage.',
      );
    }
    final dayBefore = last.subtract(const Duration(days: 1));
    if (today == dayBefore) {
      return TrialDrawerState(
        showTrialBadge: true,
        showEndingCard: true,
        title: 'Trial ends tomorrow',
        body:
            'Premium continues $renewLabel — AI study & ad-free reading. Tap to manage.',
      );
    }
    return TrialDrawerState(
      showTrialBadge: true,
      showEndingCard: false,
      title: '',
      body: '',
    );
  }
}

class TrialDrawerState {
  const TrialDrawerState({
    required this.showTrialBadge,
    required this.showEndingCard,
    required this.title,
    required this.body,
  });

  static const none = TrialDrawerState(
    showTrialBadge: false,
    showEndingCard: false,
    title: '',
    body: '',
  );

  final bool showTrialBadge;
  final bool showEndingCard;
  final String title;
  final String body;
}
