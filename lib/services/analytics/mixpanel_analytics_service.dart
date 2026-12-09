import 'dart:async';
import 'dart:convert';

import 'package:biblebookapp/home_widget/bible_home_widget.dart';
import 'package:biblebookapp/services/analytics/mixpanel_config.dart';
import 'package:biblebookapp/services/analytics/mixpanel_event_names.dart';
import 'package:biblebookapp/services/analytics/mixpanel_tracking_gate.dart';
import 'package:biblebookapp/services/wallet_service.dart';
import 'package:biblebookapp/view/screens/dashboard/constants.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mixpanel_flutter/mixpanel_flutter.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Central Mixpanel singleton for Old Paper.
///
/// All Mixpanel tracking goes through this class (Firebase keeps its own
/// [AnalyticsService]). Methods: [init]/[track]/[setSuperProps]/[registerUser]/
/// [setUserProps]/[reset], plus typed helpers per handoff event.
class MixpanelAnalyticsService {
  MixpanelAnalyticsService._();

  static const _prefsConfig = 'mixpanel_remote_config_v1';
  static const _prefsSampled = 'mixpanel_sampled_in_v1';
  static const _prefsEventsDate = 'mixpanel_events_date_v1';
  static const _prefsEventsCount = 'mixpanel_events_count_v1';
  static const _prefsAppOpenDate = 'mixpanel_app_open_date_v1';
  static const _prefsFirstOpen = 'mixpanel_first_open_date_v1';
  static const _prefsStreak = 'mixpanel_streak_day_v1';
  static const _prefsLastOpen = 'mixpanel_last_open_date_v1';
  static const _prefsOnboardingStart = 'mixpanel_onboarding_start_ms_v1';
  static const _prefsWidgetPrefix = 'mixpanel_widget_added_';
  static const _prefsIntentAnswer = 'mixpanel_intent_answer_v1';
  static const _prefsIntentIndex = 'mixpanel_intent_index_v1';
  static const _prefsPaywallBranch = 'mixpanel_paywall_branch_v1';
  static const _prefsCurrentPlanId = 'mixpanel_current_plan_id_v1';
  static const _prefsSubscriptionStatus = 'mixpanel_subscription_status_v1';
  static Mixpanel? _mixpanel;
  static MixpanelRemoteConfig? _config;
  static bool? _sampledIn;
  static String _anonymousId = '';
  static bool _initStarted = false;
  static bool _ready = false;
  static final Set<String> _featuresUsedThisSession = <String>{};
  static DateTime? _paywallShownAt;
  static String? _lastPaywallShownSignature;
  static DateTime? _lastPaywallShownAt;

  // ─── Core API ───────────────────────────────────────────────────────

  /// Alias for [initialize] (handoff name).
  static Future<void> init() => initialize();

  /// Non-blocking launch hook. Safe to call multiple times.
  static Future<void> initialize() async {
    if (_initStarted) return;
    _initStarted = true;
    try {
      final token = MixpanelConfig.token;
      if (token.isEmpty) {
        debugPrint('MixpanelAnalyticsService: token missing from env — skip');
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      _loadCachedConfig(prefs);

      _mixpanel = await Mixpanel.init(
        token,
        trackAutomaticEvents: false,
      );
      _anonymousId = (await _mixpanel!.getDistinctId()).trim();
      await _registerSuperProperties();

      unawaited(_fetchRemoteConfig());

      if (_canTrack()) {
        await trackAppOpenDaily();
        await checkWidgetAddedOnOpen();
      }
      _ready = true;
    } catch (e) {
      debugPrint('MixpanelAnalyticsService init error: $e');
    }
  }

  static Future<void> track(
    String eventName, [
    Map<String, dynamic>? props,
  ]) =>
      _track(eventName, props);

  static Future<void> setSuperProps(Map<String, dynamic> map) async {
    if (_mixpanel == null || map.isEmpty) return;
    try {
      await _mixpanel!.registerSuperProperties(_sanitize(map));
    } catch (e) {
      debugPrint('MixpanelAnalyticsService setSuperProps error: $e');
    }
  }

  static Future<void> registerUser(String id) async {
    final trimmed = id.trim();
    if (_mixpanel == null || trimmed.isEmpty) return;
    try {
      await _mixpanel!.identify(trimmed);
    } catch (e) {
      debugPrint('MixpanelAnalyticsService registerUser error: $e');
    }
  }

  static Future<void> setUserProps(Map<String, dynamic> map) async {
    if (_mixpanel == null || map.isEmpty) return;
    try {
      final people = _mixpanel!.getPeople();
      for (final e in _sanitize(map).entries) {
        people.set(e.key, e.value);
      }
    } catch (e) {
      debugPrint('MixpanelAnalyticsService setUserProps error: $e');
    }
  }

  static Future<void> reset() async {
    if (_mixpanel == null) return;
    try {
      await _mixpanel!.reset();
      _anonymousId = (await _mixpanel!.getDistinctId()).trim();
      await _registerSuperProperties();
    } catch (e) {
      debugPrint('MixpanelAnalyticsService reset error: $e');
    }
  }

  // ─── Init helpers ───────────────────────────────────────────────────

  static void _loadCachedConfig(SharedPreferences prefs) {
    final raw = prefs.getString(_prefsConfig);
    if (raw == null || raw.isEmpty) return;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      _config = MixpanelRemoteConfig.fromJson(map);
      if (prefs.containsKey(_prefsSampled)) {
        _sampledIn = prefs.getBool(_prefsSampled);
      }
    } catch (e) {
      debugPrint('MixpanelAnalyticsService cache parse error: $e');
    }
  }

  static Future<void> _fetchRemoteConfig() async {
    try {
      final appId = BibleInfo.apple_AppId.trim();
      final uri = Uri.parse(
        '${MixpanelConfig.configUrlBase}?app_id=${Uri.encodeQueryComponent(appId)}',
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return;
      final config =
          MixpanelRemoteConfig.fromJson(Map<String, dynamic>.from(decoded));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsConfig, jsonEncode(config.toJson()));
      _config = config;

      final sampled = MixpanelTrackingGate.isSampledIn(
        anonymousId: _anonymousId,
        samplePct: config.samplePct,
      );
      _sampledIn = sampled;
      await prefs.setBool(_prefsSampled, sampled);

      if (_canTrack()) {
        await trackAppOpenDaily();
        await checkWidgetAddedOnOpen();
      }
    } catch (e) {
      debugPrint('MixpanelAnalyticsService config fetch error: $e');
    }
  }

  static Future<void> _registerSuperProperties() async {
    if (_mixpanel == null) return;
    String appVersion = BibleInfo.current_Version;
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.trim().isNotEmpty) appVersion = info.version.trim();
    } catch (_) {}

    final prefs = await SharedPreferences.getInstance();
    final isPro = await BibleInfo.hasActivePremiumPlan();
    final credits = await WalletService.getCredits();
    final bibleVersion = _bibleVersionCode(BibleInfo.bible_shortName);
    final days = await _daysSinceInstall(prefs);
    final intentAnswer = prefs.getString(_prefsIntentAnswer) ?? '';
    final intentIndex = prefs.getInt(_prefsIntentIndex) ?? 0;
    final paywallBranch = prefs.getString(_prefsPaywallBranch) ?? '';
    final planId = prefs.getString(_prefsCurrentPlanId) ?? '';
    final subStatus = prefs.getString(_prefsSubscriptionStatus) ??
        (isPro ? MixpanelEnums.statusActive : MixpanelEnums.statusFree);

    await _mixpanel!.registerSuperProperties({
      'is_pro': isPro,
      'subscription_status': subStatus,
      'current_plan_id': planId,
      'credits_balance': credits,
      'intent_answer': intentAnswer,
      'intent_index': intentIndex,
      'paywall_branch': paywallBranch,
      'app_version': appVersion,
      'bible_version': bibleVersion,
      'days_since_install': days,
      // Extra context (not in handoff super list; harmless)
      'app_id': BibleInfo.apple_AppId,
      'environment': MixpanelConfig.environment,
    });
  }

  static String _bibleVersionCode(String shortName) {
    final s = shortName.trim();
    if (s.toLowerCase().endsWith(' bible')) {
      return s.substring(0, s.length - 6).trim();
    }
    return s;
  }

  static Future<int> _daysSinceInstall(SharedPreferences prefs) async {
    final now = DateTime.now();
    final today = MixpanelTrackingGate.dateYmd(now);
    var firstOpen = prefs.getString(_prefsFirstOpen);
    if (firstOpen == null || firstOpen.isEmpty) {
      firstOpen = today;
      await prefs.setString(_prefsFirstOpen, firstOpen);
    }
    return MixpanelTrackingGate.daysSinceInstall(
      firstOpenDateYmd: firstOpen,
      now: now,
    );
  }

  /// Call after purchase / restore so [is_pro] stays current.
  static Future<void> updateIsPro(bool isPro) async {
    await setSuperProps({
      'is_pro': isPro,
      'subscription_status':
          isPro ? MixpanelEnums.statusActive : MixpanelEnums.statusFree,
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsSubscriptionStatus,
        isPro ? MixpanelEnums.statusActive : MixpanelEnums.statusFree,
      );
    } catch (_) {}
  }

  static Future<void> updateCreditsBalance(int balance) async {
    await setSuperProps({'credits_balance': balance < 0 ? 0 : balance});
  }

  static Future<void> updateCurrentPlan({
    required String planId,
    String? subscriptionStatus,
  }) async {
    final status = subscriptionStatus ?? MixpanelEnums.statusActive;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsCurrentPlanId, planId);
      await prefs.setString(_prefsSubscriptionStatus, status);
    } catch (_) {}
    await setSuperProps({
      'current_plan_id': planId,
      'subscription_status': status,
      'is_pro': status == MixpanelEnums.statusActive ||
          status == MixpanelEnums.statusTrial ||
          status == MixpanelEnums.statusGrace,
    });
  }

  static Future<void> updateIntentSuperProps({
    required String intentAnswer,
    required int intentIndex,
    required String paywallBranch,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsIntentAnswer, intentAnswer);
      await prefs.setInt(_prefsIntentIndex, intentIndex);
      await prefs.setString(_prefsPaywallBranch, paywallBranch);
    } catch (_) {}
    await setSuperProps({
      'intent_answer': intentAnswer,
      'intent_index': intentIndex,
      'paywall_branch': paywallBranch,
    });
  }

  static bool _canTrack() {
    return MixpanelTrackingGate.canSendEvent(
      config: _config,
      sampledInCached: _sampledIn,
      anonymousId: _anonymousId,
      eventsSentToday: 0,
    );
  }

  static Future<bool> _prepareTrack() async {
    if (_mixpanel == null) return false;
    final prefs = await SharedPreferences.getInstance();
    if (_config == null) _loadCachedConfig(prefs);

    final today = MixpanelTrackingGate.dateYmd(DateTime.now());
    final storedDate = prefs.getString(_prefsEventsDate);
    var count = prefs.getInt(_prefsEventsCount) ?? 0;
    if (storedDate != today) {
      count = 0;
      await prefs.setString(_prefsEventsDate, today);
      await prefs.setInt(_prefsEventsCount, 0);
    }

    return MixpanelTrackingGate.canSendEvent(
      config: _config,
      sampledInCached: _sampledIn,
      anonymousId: _anonymousId,
      eventsSentToday: count,
    );
  }

  static Map<String, dynamic> _sanitize(Map<String, dynamic> properties) {
    final safe = <String, dynamic>{};
    for (final e in properties.entries) {
      final v = e.value;
      if (v == null) continue;
      if (v is String || v is num || v is bool) {
        safe[e.key] = v;
      } else if (v is List) {
        // plan_ids_shown etc.
        safe[e.key] = v
            .where((x) => x is String || x is num || x is bool)
            .toList(growable: false);
      }
    }
    return safe;
  }

  static Future<void> _track(
    String eventName, [
    Map<String, dynamic>? properties,
  ]) async {
    try {
      if (!await _prepareTrack()) return;
      if (_mixpanel == null) return;

      final safe = _sanitize(properties ?? const {});
      await _mixpanel!.track(eventName, properties: safe);

      final prefs = await SharedPreferences.getInstance();
      final today = MixpanelTrackingGate.dateYmd(DateTime.now());
      final storedDate = prefs.getString(_prefsEventsDate);
      var count = prefs.getInt(_prefsEventsCount) ?? 0;
      if (storedDate != today) count = 0;
      count += 1;
      await prefs.setString(_prefsEventsDate, today);
      await prefs.setInt(_prefsEventsCount, count);
    } catch (e) {
      debugPrint('MixpanelAnalyticsService track $eventName error: $e');
    }
  }

  // ─── Trigger / branch helpers ───────────────────────────────────────

  /// Map app `checkad` / entry strings → handoff `trigger` enum.
  static String triggerFromCheckad(String checkad) {
    final c = checkad.trim().toLowerCase();
    if (c == 'onboard' || c.startsWith('onboard')) {
      return MixpanelEnums.triggerOnboardingEnd;
    }
    if (c.contains('exit')) return MixpanelEnums.triggerExitOffer;
    if (c.contains('setting')) return MixpanelEnums.triggerSettings;
    if (c.contains('streak') || c.contains('milestone')) {
      return MixpanelEnums.triggerStreakReward;
    }
    if (c.contains('deep')) return MixpanelEnums.triggerDeepLink;
    if (c.contains('credit') ||
        c.contains('chat') ||
        c.contains('prayer') ||
        c.contains('feature') ||
        c.contains('gate') ||
        c.contains('wallet')) {
      return MixpanelEnums.triggerFeatureGate;
    }
    if (c.isEmpty || c == 'home' || c == 'manual') {
      return MixpanelEnums.triggerManual;
    }
    return MixpanelEnums.triggerManual;
  }

  static String paywallBranchForIntent(String? intent) {
    if (intent == MixpanelEnums.intentChat ||
        intent == MixpanelEnums.intentPray) {
      return MixpanelEnums.autorenew;
    }
    return MixpanelEnums.onetime;
  }

  static int intentIndexForAnswer(String intent) {
    switch (intent) {
      case MixpanelEnums.intentChat:
        return 1;
      case MixpanelEnums.intentPray:
        return 2;
      case MixpanelEnums.intentStudy:
        return 3;
      case MixpanelEnums.intentAll:
        return 4;
      default:
        return 0;
    }
  }

  static String paywallTypeFromBranch(String? branch) =>
      branch == MixpanelEnums.autorenew
          ? MixpanelEnums.autorenew
          : MixpanelEnums.onetime;

  // ─── Existing events ────────────────────────────────────────────────

  static Future<void> trackAppOpenDaily() async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final today = MixpanelTrackingGate.dateYmd(now);
    final lastSent = prefs.getString(_prefsAppOpenDate);
    if (!MixpanelTrackingGate.shouldSendAppOpenDaily(
      lastSentDateYmd: lastSent,
      now: now,
    )) {
      return;
    }

    var firstOpen = prefs.getString(_prefsFirstOpen);
    if (firstOpen == null || firstOpen.isEmpty) {
      firstOpen = today;
      await prefs.setString(_prefsFirstOpen, firstOpen);
    }

    final lastOpen = prefs.getString(_prefsLastOpen);
    final prevStreak = prefs.getInt(_prefsStreak) ?? 0;
    final streak = MixpanelTrackingGate.nextStreakDay(
      lastOpenDateYmd: lastOpen,
      previousStreak: prevStreak,
      now: now,
    );
    final days = MixpanelTrackingGate.daysSinceInstall(
      firstOpenDateYmd: firstOpen,
      now: now,
    );

    await _track(MixpanelEventNames.appOpenDaily, {
      'days_since_install': days,
      'streak_day': streak,
    });
    await setSuperProps({'days_since_install': days});

    await prefs.setString(_prefsAppOpenDate, today);
    await prefs.setString(_prefsLastOpen, today);
    await prefs.setInt(_prefsStreak, streak);
  }

  static Future<void> trackOnboardingStepViewed({
    required int stepIndex,
    required String stepName,
    int stepsTotal = 4,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getInt(_prefsOnboardingStart) == null) {
      await prefs.setInt(
        _prefsOnboardingStart,
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    await _track(MixpanelEventNames.onboardingStepViewed, {
      'step_index': stepIndex,
      'step_name': stepName,
      'steps_total': stepsTotal,
    });
  }

  static Future<void> trackOnboardingCompleted({
    required int stepsTotal,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final startMs = prefs.getInt(_prefsOnboardingStart);
    final seconds = startMs == null
        ? 0
        : ((DateTime.now().millisecondsSinceEpoch - startMs) / 1000)
            .round()
            .clamp(0, 86400);
    await _track(MixpanelEventNames.onboardingCompleted, {
      'steps_total': stepsTotal,
      'seconds_total': seconds,
    });
  }

  static Future<void> trackFeatureUsed(
    String featureName, {
    int? secondsTotal,
  }) async {
    final key = featureName.trim();
    if (key.isEmpty) return;
    if (_featuresUsedThisSession.contains(key)) return;
    _featuresUsedThisSession.add(key);
    final props = <String, dynamic>{'feature_name': key};
    if (secondsTotal != null) props['seconds_total'] = secondsTotal;
    await _track(MixpanelEventNames.featureUsed, props);
  }

  static Future<void> trackPrayerWallOpened({String source = 'home'}) async {
    await _track(MixpanelEventNames.prayerWallOpened, {'source': source});
  }

  /// Never pass prayer text.
  static Future<void> trackPrayerWallPostCreated({String? category}) async {
    final props = <String, dynamic>{};
    final c = (category ?? '').trim();
    if (c.isNotEmpty) props['category'] = c;
    await _track(MixpanelEventNames.prayerWallPostCreated, props);
  }

  static Future<void> trackCustomPrayerGenerated({
    required String method,
  }) async {
    await _track(MixpanelEventNames.customPrayerGenerated, {
      'method': method == 'manual' ? 'manual' : 'ai',
    });
  }

  static Future<void> trackCustomPrayerRead({
    required int readSeconds,
  }) async {
    final capped = readSeconds.clamp(5, 120);
    await _track(MixpanelEventNames.customPrayerRead, {
      'read_seconds': capped,
    });
  }

  static Future<void> trackWidgetAdded({
    required String widgetType,
    required String family,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_prefsWidgetPrefix$widgetType';
    if (prefs.getBool(key) == true) return;
    await _track(MixpanelEventNames.widgetAdded, {
      'widget_type': widgetType,
      'family': family,
    });
    await prefs.setBool(key, true);
  }

  static Future<void> checkWidgetAddedOnOpen() async {
    try {
      final kinds = await installedHomeWidgetKinds();
      for (final kind in kinds) {
        await trackWidgetAdded(
          widgetType: kind,
          family: _familyForWidgetKind(kind),
        );
      }
    } catch (e) {
      debugPrint('MixpanelAnalyticsService widget check error: $e');
    }
  }

  static String _familyForWidgetKind(String kind) {
    final k = kind.toLowerCase();
    if (k.contains('small')) return 'small';
    if (k.contains('large')) return 'large';
    if (k.contains('medium')) return 'medium';
    return 'medium';
  }

  // ─── Onboarding intent ──────────────────────────────────────────────

  static Future<void> trackOnboardingIntentSelected({
    required String intentAnswer,
  }) async {
    final answer = intentAnswer.trim();
    if (answer != MixpanelEnums.intentChat &&
        answer != MixpanelEnums.intentPray &&
        answer != MixpanelEnums.intentStudy &&
        answer != MixpanelEnums.intentAll) {
      return;
    }
    final index = intentIndexForAnswer(answer);
    final branch = paywallBranchForIntent(answer);
    await updateIntentSuperProps(
      intentAnswer: answer,
      intentIndex: index,
      paywallBranch: branch,
    );
    await _track(MixpanelEventNames.onboardingIntentSelected, {
      'intent_answer': answer,
      'intent_index': index,
      'paywall_branch': branch,
    });
  }

  // ─── Paywall funnel ─────────────────────────────────────────────────

  static Future<void> trackPaywallShown({
    required String trigger,
    required String paywallId,
    required String paywallType,
    String placement = 'full_screen',
    List<String> planIdsShown = const [],
    bool hasTrialOffer = false,
    bool? isPro,
  }) async {
    // Once per presentation — debounce re-renders / backgrounding.
    final signature = '$paywallId|$paywallType|$trigger|$placement';
    final now = DateTime.now();
    if (_lastPaywallShownSignature == signature &&
        _lastPaywallShownAt != null &&
        now.difference(_lastPaywallShownAt!).inSeconds < 3) {
      return;
    }
    _lastPaywallShownSignature = signature;
    _lastPaywallShownAt = now;
    _paywallShownAt = now;

    final pro = isPro ?? await BibleInfo.hasActivePremiumPlan();
    await _track(MixpanelEventNames.paywallShown, {
      'trigger': trigger,
      'placement': placement,
      'paywall_id': paywallId,
      'paywall_type': paywallType,
      'plan_ids_shown': planIdsShown,
      'has_trial_offer': hasTrialOffer,
      'is_pro': pro,
    });
  }

  static Future<void> trackPaywallPlanSelected({
    required String paywallId,
    required String paywallType,
    required String planId,
    required bool isTrial,
    required String trigger,
  }) async {
    await _track(MixpanelEventNames.paywallPlanSelected, {
      'paywall_id': paywallId,
      'paywall_type': paywallType,
      'plan_id': planId,
      'is_trial': isTrial,
      'trigger': trigger,
    });
  }

  static Future<void> trackCheckoutStarted({
    required String paywallId,
    required String paywallType,
    required String planId,
    required bool isTrial,
    required num price,
    required String currency,
    required String trigger,
  }) async {
    await _track(MixpanelEventNames.checkoutStarted, {
      'paywall_id': paywallId,
      'paywall_type': paywallType,
      'plan_id': planId,
      'is_trial': isTrial,
      'price': price,
      'currency': currency,
      'trigger': trigger,
    });
  }

  static Future<void> trackTrialStarted({
    required String planId,
    required int trialDurationDays,
    required num priceAfterTrial,
    required String currency,
    required String paywallId,
    required String trigger,
  }) async {
    await _track(MixpanelEventNames.trialStarted, {
      'plan_id': planId,
      'trial_duration_days': trialDurationDays,
      'price_after_trial': priceAfterTrial,
      'currency': currency,
      'paywall_id': paywallId,
      'trigger': trigger,
    });
  }

  static Future<void> trackPaywallDismissed({
    required String paywallId,
    required String paywallType,
    required String trigger,
    String placement = 'full_screen',
    String dismissMethod = MixpanelEnums.dismissCloseButton,
  }) async {
    final started = _paywallShownAt;
    final seconds = started == null
        ? 0
        : DateTime.now().difference(started).inSeconds.clamp(0, 3600);
    await _track(MixpanelEventNames.paywallDismissed, {
      'paywall_id': paywallId,
      'paywall_type': paywallType,
      'trigger': trigger,
      'placement': placement,
      'dismiss_method': dismissMethod,
      'time_on_paywall_seconds': seconds,
    });
  }

  static Future<void> trackPurchaseFailed({
    required String planId,
    required String paywallId,
    required String trigger,
    required bool isTrial,
    required String failureReason,
  }) async {
    await _track(MixpanelEventNames.purchaseFailed, {
      'plan_id': planId,
      'paywall_id': paywallId,
      'trigger': trigger,
      'is_trial': isTrial,
      'failure_reason': failureReason,
    });
  }

  static Future<void> trackExitOfferShown({
    required String type,
    required String paywallType,
    required String intentAnswer,
  }) async {
    await _track(MixpanelEventNames.exitOfferShown, {
      'type': type,
      'paywall_type': paywallType,
      'intent_answer': intentAnswer,
    });
  }

  /// CTA tapped on the exit offer pop-up (purchase not yet confirmed).
  static Future<void> trackExitOfferClaimed({
    required String type,
    required String paywallType,
    required String intentAnswer,
  }) async {
    await _track(MixpanelEventNames.exitOfferClaimed, {
      'type': type,
      'paywall_type': paywallType,
      'intent_answer': intentAnswer,
    });
  }

  /// Close "x" or "No thanks" on the exit offer pop-up.
  static Future<void> trackExitOfferDeclined({
    required String type,
    required String paywallType,
    required String intentAnswer,
  }) async {
    await _track(MixpanelEventNames.exitOfferDeclined, {
      'type': type,
      'paywall_type': paywallType,
      'intent_answer': intentAnswer,
    });
  }

  /// "Continue with Limited Access" tapped on a paywall.
  static Future<void> trackContinueFreeTapped({
    required String paywallType,
    required String intentAnswer,
  }) async {
    await _track(MixpanelEventNames.continueFreeTapped, {
      'paywall_type': paywallType,
      'intent_answer': intentAnswer,
    });
  }

  static Future<void> trackTrialReminderToggled({required bool on}) async {
    await _track(MixpanelEventNames.trialReminderToggled, {'on': on});
  }

  static Future<void> trackTrialReminderScheduled() async {
    await _track(MixpanelEventNames.trialReminderScheduled, {
      'fire_at': 'trial_end - 24h',
    });
  }

  static Future<void> trackExitOfferConverted({
    required String offerId,
    required String planId,
    required num price,
    required String currency,
    required String trigger,
    required String paywallType,
  }) async {
    await _track(MixpanelEventNames.exitOfferConverted, {
      'offer_id': offerId,
      'plan_id': planId,
      'price': price,
      'currency': currency,
      'trigger': trigger,
      'paywall_type': paywallType,
    });
  }

  /// Fire for EVERY SKU (Lifetime, 1M, 1Y, 6M, exit, etc.).
  static Future<void> trackPurchaseSuccess({
    required String planId,
    required num price,
    required String currency,
    required bool isTrial,
    required bool isRestored,
    required String paywallId,
    required String paywallType,
    required String trigger,
    required String offerId,
  }) async {
    await _track(MixpanelEventNames.purchaseSuccess, {
      'plan_id': planId,
      'price': price,
      'currency': currency,
      'is_trial': isTrial,
      'is_restored': isRestored,
      'paywall_id': paywallId,
      'paywall_type': paywallType,
      'trigger': trigger,
      'offer_id': offerId,
    });
    await updateCurrentPlan(
      planId: planId,
      subscriptionStatus: isTrial
          ? MixpanelEnums.statusTrial
          : MixpanelEnums.statusActive,
    );
  }

  // ─── Credits ────────────────────────────────────────────────────────

  static Future<void> trackAiCreditsGranted({
    required int creditsAdded,
    required String reason,
    required String planId,
    required int creditsBalanceAfter,
  }) async {
    await _track(MixpanelEventNames.aiCreditsGranted, {
      'credits_added': creditsAdded,
      'reason': reason,
      'plan_id': planId,
      'credits_balance_after': creditsBalanceAfter,
    });
    await updateCreditsBalance(creditsBalanceAfter);
  }

  static Future<void> trackAiCreditsSpent({
    required String featureName,
    required int creditsSpent,
    required int creditsBalanceAfter,
    required String planId,
  }) async {
    await _track(MixpanelEventNames.aiCreditsSpent, {
      'feature_name': featureName,
      'credits_spent': creditsSpent,
      'credits_balance_after': creditsBalanceAfter,
      'plan_id': planId,
    });
    await updateCreditsBalance(creditsBalanceAfter);
  }

  static Future<void> trackCreditsTopupPurchased({
    required String packId,
    required int creditsAdded,
    required num price,
    required String currency,
  }) async {
    await _track(MixpanelEventNames.creditsTopupPurchased, {
      'pack_id': packId,
      'credits_added': creditsAdded,
      'price': price,
      'currency': currency,
    });
  }

  static Future<void> trackCreditsExhausted({
    required String lastFeature,
    required String planId,
    required int creditsBalance,
  }) async {
    await _track(MixpanelEventNames.creditsExhausted, {
      'last_feature': lastFeature,
      'plan_id': planId,
      'credits_balance': creditsBalance,
    });
  }

  // ─── Engagement / retention ─────────────────────────────────────────

  static Future<void> trackNotificationPermission({
    required String result,
  }) async {
    await _track(MixpanelEventNames.notificationPermission, {
      'result': result == 'granted' ? 'granted' : 'denied',
    });
  }

  static Future<void> trackNotificationOpened({
    required String type,
    required String source,
  }) async {
    await _track(MixpanelEventNames.notificationOpened, {
      'type': type,
      'source': source,
    });
  }

  static Future<void> trackChapterRead({
    required String bibleVersion,
    required String book,
    required int chapter,
  }) async {
    await _track(MixpanelEventNames.chapterRead, {
      'bible_version': bibleVersion,
      'book': book,
      'chapter': chapter,
    });
  }

  static Future<void> trackBookmarkAdded({
    required String bibleVersion,
    required String book,
    required int chapter,
    required int verse,
  }) async {
    await _track(MixpanelEventNames.bookmarkAdded, {
      'bible_version': bibleVersion,
      'book': book,
      'chapter': chapter,
      'verse': verse,
    });
  }

  static Future<void> trackHighlightAdded({
    required String bibleVersion,
    required String book,
    required int chapter,
    required int verse,
  }) async {
    await _track(MixpanelEventNames.highlightAdded, {
      'bible_version': bibleVersion,
      'book': book,
      'chapter': chapter,
      'verse': verse,
    });
  }

  static Future<void> trackNoteAdded({
    required String bibleVersion,
    required String book,
    required int chapter,
    required int verse,
  }) async {
    await _track(MixpanelEventNames.noteAdded, {
      'bible_version': bibleVersion,
      'book': book,
      'chapter': chapter,
      'verse': verse,
    });
  }

  static Future<void> trackVerseShared({
    required String surface,
    required String channel,
    required String book,
    required int chapter,
    required int verse,
  }) async {
    await _track(MixpanelEventNames.verseShared, {
      'surface': surface,
      'channel': channel,
      'book': book,
      'chapter': chapter,
      'verse': verse,
    });
  }

  static Future<void> trackAppShared({
    required String surface,
    required String channel,
  }) async {
    await _track(MixpanelEventNames.appShared, {
      'surface': surface,
      'channel': channel,
    });
  }

  static Future<void> trackStreakContinued({required int streakDay}) async {
    await _track(MixpanelEventNames.streakContinued, {
      'streak_day': streakDay,
    });
  }

  static Future<void> trackStreakBroken({required int streakDay}) async {
    await _track(MixpanelEventNames.streakBroken, {
      'streak_day': streakDay,
    });
  }

  static Future<void> trackReviewPromptShown({required String trigger}) async {
    await _track(MixpanelEventNames.reviewPromptShown, {
      'trigger': trigger,
    });
  }

  /// The user tapped a "rate" button and the review sheet or store page was
  /// requested. Apple does not report whether a rating was given or how many
  /// stars, so this must not be logged as [trackAppRated].
  static Future<void> trackReviewRequested({required String trigger}) async {
    await _track('review_requested', {'trigger': trigger});
  }

  static Future<void> trackAppRated({
    required String trigger,
    required num rating,
  }) async {
    await _track(MixpanelEventNames.appRated, {
      'trigger': trigger,
      'rating': rating,
    });
  }

  // TODO(server-side Mixpanel): Fire subscription_renewed / subscription_cancelled /
  // subscription_refunded / subscription_expired from the billing / RevenueCat
  // webhook — do not fake these client-side.

  // Visible for tests / debug.
  static bool get debugHasConfig => _config != null;
  static bool get debugReady => _ready;
  static MixpanelRemoteConfig? get debugConfig => _config;
}
