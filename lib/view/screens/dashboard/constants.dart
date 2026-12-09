import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BibleInfo {
  static String apple_AppId = "6459818399";

  // 6484270584  //6459793603
  static String ios_Bundle_Id = "com.balaklrapps.newlivingtranslation";
  static String bible_shortName = "NLT Bible";
  static String current_Version = "1.0.135";
  static String android_Package_Name = "com.whitebibles.genevabible";
  static String appID = 'e8b91815-ed0a-11ef-b28e-fa163e8c011b';
  //static int surveyAppId = 3;

//IAP
  static String sixMonthPlanid =
      'com.balaklrapps.newlivingtranslation.sixmonthadsfree';

  /// Paywall 1 classic short plan (1 Month card).
  static String oneMonthPlanid =
      'com.balaklrapps.newlivingtranslation.onemonthadsfree';

  static String oneYearPlanid =
      'com.balaklrapps.newlivingtranslation.oneyearadsfree';

  /// Paywall 2 (`paywallShows == 2`) auto-renewable IDs. Paywall 1 keeps classic IDs.
  static String arOneMonthPlanid =
      'com.balaklrapps.newlivingtranslation.onemonthauto';
  static String arSixMonthPlanid =
      'com.balaklrapps.newlivingtranslation.arsixmadfree';
  static String arOneYearPlanid =
      'com.balaklrapps.newlivingtranslation.oneyearauto';

  static String twoYearPlanid =
      'com.balaklrapps.newkingsjamesversion.twoyearadsfree';
  static String lifeTimePlanid =
      'com.balaklrapps.newlivingtranslation.lifetimeadsfree';
  static String subIdentifierTwoYear = twoYearPlanid;

  /// GetappInfo Identifier 9 — Exit Offer Yearly.
  static String exitOfferPlanid =
      'com.balaklrapps.newlivingtranslation.oneyearautoexit';

  /// GetappInfo Identifier 10 — Lifetime Exit Offer (one-time).
  static String exitOfferLifetimePlanid =
      'com.balaklrapps.newlivingtranslation.lifetimeadsfree.exitoffer';

  static bool isExitOfferYearlyProductId(String productId) {
    final id = productId.toLowerCase();
    return productId == exitOfferPlanid ||
        id.contains('oneyearautoexit') ||
        (id.contains('exit') && id.contains('oneyear'));
  }

  static bool isExitOfferLifetimeProductId(String productId) {
    final id = productId.toLowerCase();
    return productId == exitOfferLifetimePlanid ||
        id.contains('lifetimeadsfree.exitoffer') ||
        id.contains('lifetime.exitoffer');
  }

  /// Prefer oneyearautoexit id, then GetappInfo Identifier 9, then legacy 8.
  static T? findExitOfferSubField<T>(List<T?>? fields) {
    if (fields == null || fields.isEmpty) return null;
    for (final f in fields) {
      if (f == null) continue;
      try {
        final id = ((f as dynamic).identifier ?? '').toString();
        if (isExitOfferYearlyProductId(id)) return f;
      } catch (_) {}
    }
    T? legacy8;
    for (final f in fields) {
      if (f == null) continue;
      try {
        final num = ((f as dynamic).fieldNum ?? '').toString().trim();
        final id = ((f as dynamic).identifier ?? '').toString();
        if (id.trim().isEmpty) continue;
        if (num == '9') return f;
        if (num == '8') legacy8 ??= f;
      } catch (_) {}
    }
    return legacy8;
  }

  /// Prefer lifetime exit id, then GetappInfo Identifier 10.
  static T? findExitOfferLifetimeSubField<T>(List<T?>? fields) {
    if (fields == null || fields.isEmpty) return null;
    for (final f in fields) {
      if (f == null) continue;
      try {
        final id = ((f as dynamic).identifier ?? '').toString();
        if (isExitOfferLifetimeProductId(id)) return f;
      } catch (_) {}
    }
    for (final f in fields) {
      if (f == null) continue;
      try {
        final num = ((f as dynamic).fieldNum ?? '').toString().trim();
        final id = ((f as dynamic).identifier ?? '').toString();
        if (num == '10' && id.trim().isNotEmpty) return f;
      } catch (_) {}
    }
    return null;
  }

  // IAP Discounts (for offline mode)
  static String sixMonthPlanDiscount = '0';
  static String oneMonthPlanDiscount = '0';
  static String oneYearPlanDiscount = '30';
  static String twoYearPlanDiscount = '50';
  static String lifeTimePlanDiscount = 'Best Value';

  /// GetappInfo Identifier 9 `value` — used when StoreKit has no intro pair.
  static String exitOfferPlanDiscount = '25';

  /// GetappInfo Identifier 10 `value` — lifetime exit discount fallback.
  static String exitOfferLifetimePlanDiscount = '25';

  /// Crossed-out "was" prices on the paywall plan boxes (per-app setting).
  /// Turn one on ONLY if this app really sold that plan at that price.
  /// They are shown for US dollar store prices only.
  static bool paywallShowYearWasPrice = false;
  static bool paywallShowLifetimeWasPrice = false;
  static String paywallYearWasPriceUsd = '\$39.99';
  static String paywallLifetimeWasPriceUsd = '\$49.99';

  /// "Limited-time offer" may be shown only while a real end date is running.
  /// Off: the paywall and the exit offer say "Special price" instead.
  static bool paywallOfferHasRealEndDate = false;

  static String get paywallOfferLabel =>
      paywallOfferHasRealEndDate ? 'Limited-time offer' : 'Special price';

  /// Fallback display discount for AR one-month (paywall 2).
  static String arOneMonthPlanDiscount = '0';
  static String arSixMonthPlanDiscount = '0';
  static String arOneYearPlanDiscount = '30';

  // Coin Pack IDs
  static String coinPack1Id =
      'com.balaklrapps.newlivingtranslation.creditpack1';
  static String coinPack2Id =
      'com.balaklrapps.newlivingtranslation.creditpack2';
  static String coinPack3Id =
      'com.balaklrapps.newlivingtranslation.creditpack3';

  // Coin Pack Credits (for offline mode)
  static String coinPack1Credits = '500';
  static String coinPack2Credits = '1500';
  static String coinPack3Credits = '3000';

  // Coin Pack Discounts (for offline mode)
  static String coinPack1Discount = '0';
  static String coinPack2Discount = '30';
  static String coinPack3Discount = '50';

  // Coin Pack display prices (offline / IAP-load fallback)
  static String coinPack1Price = '\$0.99';
  static String coinPack2Price = '\$3.99';
  static String coinPack3Price = '\$6.99';

  static bool enableIAP = true;

  /// Paywall UI: `1` = AR paywall and open ads. `2` = pro paywall.
  /// Pro paywall stays until purchase, restore, or an already-active premium
  /// plan. Open ads stay off while this is `2`.
  static int paywallShows = 1;

  static bool get isProPaywall => paywallShows == 2;

  /// Both visible paywalls use the auto-renewable product IDs.
  static bool get isAutoRenewablePaywallMode =>
      paywallShows == 1 || paywallShows == 2;

  /// Active premium, including old builds that saved only an expiry date.
  /// A reward-ad window of 3 days or less is not premium.
  static Future<bool> hasActivePremiumPlan() async {
    final prefs = await SharedPreferences.getInstance();
    final plan =
        (prefs.getString('subscription_plan') ?? '').toLowerCase().trim();
    final hasPlan = plan == 'platinum' ||
        plan == 'gold' ||
        plan == 'silver' ||
        plan == 'twoyear';
    final rewardTime = prefs.getString('isRewardAdViewTime');
    if (rewardTime == null || rewardTime.isEmpty) return false;
    final saveTime = DateTime.tryParse(rewardTime);
    if (saveTime == null) return false;
    final now = DateTime.now();
    if (hasPlan) return saveTime.isAfter(now);
    return saveTime.isAfter(now.add(const Duration(days: 3)));
  }

  /// When [paywallShows] is `2`, Chat & Prayer may skip credits for AI Premium.
  /// Prefer [shouldSkipChatPrayerCredits] (checks plan). Free/Lifetime use coins.
  static bool get skipsChatPrayerCredits => isAutoRenewablePaywallMode;

  /// Same key as [DownloadProvider] subscription plan storage.
  static const String _subscriptionPlanPrefsKey = 'subscription_plan';

  /// Set only when Buy/Restore writes silver/gold/twoyear via [DownloadProvider].
  static const String aiPremiumCreditSkipGrantedKey =
      'ai_premium_credit_skip_granted_v2';

  static Future<void> setAiPremiumCreditSkipGranted(bool granted) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(aiPremiumCreditSkipGrantedKey, granted);
    } catch (_) {}
  }

  static Future<void> clearOrphanAiPremiumCreditSkipIfNeeded() async {
    if (!isAutoRenewablePaywallMode) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final plan =
          prefs.getString(_subscriptionPlanPrefsKey)?.toLowerCase().trim();

      if (plan != 'silver' && plan != 'gold' && plan != 'twoyear') {
        if (prefs.getBool(aiPremiumCreditSkipGrantedKey) == true) {
          await prefs.setBool(aiPremiumCreditSkipGrantedKey, false);
        }
        return;
      }

      final granted = prefs.getBool(aiPremiumCreditSkipGrantedKey) == true;
      final expiryRaw = prefs.getString('isRewardAdViewTime');
      final expiry = (expiryRaw != null && expiryRaw.isNotEmpty)
          ? DateTime.tryParse(expiryRaw)
          : null;

      final hasActivePremium = expiry != null && expiry.isAfter(DateTime.now());

      if (granted && hasActivePremium) return;

      await prefs.setString(_subscriptionPlanPrefsKey, '');
      await prefs.setBool(aiPremiumCreditSkipGrantedKey, false);

      debugPrint(
        'BibleInfo: cleared orphan AI premium plan=$plan '
        'granted=$granted hasActivePremium=$hasActivePremium',
      );
    } catch (_) {}
  }

  static Future<bool> shouldSkipChatPrayerCredits() async {
    if (!isAutoRenewablePaywallMode) return false;
    try {
      await clearOrphanAiPremiumCreditSkipIfNeeded();
      final prefs = await SharedPreferences.getInstance();
      final plan =
          prefs.getString(_subscriptionPlanPrefsKey)?.toLowerCase().trim();

      if (plan != 'silver' && plan != 'gold' && plan != 'twoyear') {
        return false;
      }

      if (prefs.getBool(aiPremiumCreditSkipGrantedKey) != true) {
        return false;
      }

      final expiryRaw = prefs.getString('isRewardAdViewTime');
      final expiry = (expiryRaw != null && expiryRaw.isNotEmpty)
          ? DateTime.tryParse(expiryRaw)
          : null;

      if (expiry == null || !expiry.isAfter(DateTime.now())) {
        return false;
      }

      return true;
    } catch (_) {}

    return false;
  }

  static bool isClassicOneMonthProductId(String productId) {
    final id = productId.toLowerCase();
    return productId == oneMonthPlanid || id.contains('onemonth');
  }

  static bool isOneMonthProductId(String productId) =>
      isClassicOneMonthProductId(productId) || isArOneMonthProductId(productId);

  static bool isArOneMonthProductId(String productId) {
    final id = productId.toLowerCase();
    return productId == arOneMonthPlanid ||
        id.contains('onemonthauto') ||
        id.contains('aronemadfree') ||
        id.contains('aronem.');
  }

  static bool isArSixMonthProductId(String productId) {
    final id = productId.toLowerCase();
    return productId == arSixMonthPlanid || id.contains('arsixm');
  }

  static bool isArOneYearProductId(String productId) {
    final id = productId.toLowerCase();
    // Exit (`oneyearautoexit`) contains "oneyearauto" but is not AR 1Y trial.
    if (isExitOfferYearlyProductId(productId)) return false;
    return productId == arOneYearPlanid ||
        id.contains('oneyearauto') ||
        id.contains('aroney');
  }

  // enable-> true or disable-> false e-products here
  static bool enableEShop = false;

  // AD Enable - Set to true to enable ads, false to disable.
  // API `ads_Type` is used first. This value is used only when that
  // API param is not received. When ads are off, Mobile Ads is not
  // initialized, so GADApplicationIdentifier in Info.plist is not required.
  static bool enableAds = false;

  // Ads IDs - Android
  static String adsGoogleBannerIdAndroid = "";
  static String adsGoogleBannerId_2Android = "";
  static String adsGoogleBannerId_3Android = "";
  static String adsGoogleInterstitialIdAndroid = "";
  static String adsGoogleRewardIdAndroid = "";
  static String adsGoogleOpenAppIdAndroid = "";
  static String adsGoogleNativeIdAndroid = "";
  static String adsGoogleRewardInterstitialIdAndroid = "";

  // Ads IDs - iOS
  static String adsGoogleBannerIdIos = "ca-app-pub-4194577750257069/6616901313";
  static String adsGoogleBannerId_2Ios = "";
  static String adsGoogleBannerId_3Ios = "";
  static String adsGoogleInterstitialIdIos =
      "ca-app-pub-4194577750257069/9827735629";
  static String adsGoogleRewardIdIos = "ca-app-pub-4194577750257069/8514653950";
  static String adsGoogleOpenAppIdIos =
      "ca-app-pub-4194577750257069/9007260938";
  static String adsGoogleNativeIdIos = "ca-app-pub-4194577750257069/5670984257";
  static String adsGoogleRewardInterstitialIdIos = "";

  // TEST Ads IDs - iOS
  // static String adsGoogleBannerIdIos = "ca-app-pub-4194577750257069~7649128990";
  // static String adsGoogleBannerId_2Ios =
  //     "ca-app-pub-4194577750257069/8207532192";
  // static String adsGoogleBannerId_3Ios =
  //     "ca-app-pub-4194577750257069/8207532192";
  // static String adsGoogleInterstitialIdIos =
  //     "ca-app-pub-4194577750257069/4182309663";
  // static String adsGoogleRewardIdIos = "ca-app-pub-4194577750257069/1556146326";
  // static String adsGoogleOpenAppIdIos =
  //     "ca-app-pub-4194577750257069/6029797702";
  // static String adsGoogleNativeIdIos = "ca-app-pub-4194577750257069/1528575170";
  // static String adsGoogleRewardInterstitialIdIos =
  //     "ca-app-pub-4194577750257069/8842883017";

// add folder names here  assets/zipped/
  static List<String> folders = ["NLT Bible"];

  static String emailVerify = "0";

  static int appcount = 5;

  static String thankyoucontent = "";

  static String thankyoutitle = " 🙏 Help Us Keep the Bible App Free ";

  static int old_testament_count =
      39; //book count 65 - olt 39, book count 72 - olt 45
  static String new_testament_count = "27";

  static String exportText =
      'Save your Bookmarked verses, Highlights, Notes and Verse Images directly to your device. This option stores a backup file locally, which can be transferred or accessed later. You can import this file into the app whenever needed, even on another device.';
  static String importText = 'Please select the file you exported last time.';

  static String termsandConditionURL =
      "https://bibleoffice.com/terms_conditions.html";
  static String privacyPolicyURL =
      "https://bibleoffice.com/privacy_policy.html";

  static int imageMaxLines = 7;

  static const double fontSizeScale = 1.0;
  static const double letterSpacing = 0.4;

  // Chat feature visibility: 0 = hide, 1 = show
  static int chat = 1;

  // Audio and Text to Speech Constants (fallback when API data is not available)
  // Audio Settings
  static String audioBasePath =
      "https://bibleoffice.com/BibleReplications/dev/v1/uploads/bible_audio/Portuguese/";
  static String audioBasePathType = "3";

  static String isShowMp3Audio = "1";
  // Sample English chapter. Shown in MP3 Audio Settings only when this file loads.
  static const String englishBibleAudio =
      "https://bibleoffice.com/BibleReplications/dev/v1/uploads/bible_audio/English/1/1.mp3";
  static const String englishBibleAudioName = 'English Bible Audio';

  // Text to Speech Settings - iOS
  static String isTextToSpeechAvailableIos = "1";
  static String textToSpeechLanguageCodeIos = "en-GB";
  static String textToSpeechIdentifierIos =
      "com.apple.ttsbundle.siri_male_en-GB_compact";

  // Text to Speech Settings - Android
  static String isTextToSpeechAvailableAndroid = "0";
  static String textToSpeechLanguageCodeAndroid = "";

  // Subscription Plan IDs (for fallback)
  static String subIdentifierSixMonth = sixMonthPlanid;
  static String subIdentifierOneYear = oneYearPlanid;
  static String subIdentifierLifetime = lifeTimePlanid;

  // Basic App Settings
  static String isSubscriptionEnabled = "1";
  static String adsDuration = "3";
  static String offerEnabled = "1";
  static int offerDays = 20;
  static int offerCount = 200;

  // Wallpaper and Quotes IDs (fallback when API data is not available)
  // These are the ACTUAL IDs for Geneva Bible app (confirmed from API response)
  static String wallpaperCatId =
      "177"; // Actual wallpaper category ID for Geneva Bible
  static String imageAppId =
      "322"; // Actual quote/image app ID for Geneva Bible

  // More Apps fallback data (when API data is not available)
  // These are default apps to show when API fails
  static List<Map<String, dynamic>> getMoreAppsFallbackData() {
    return [
      {
        'appId': '132',
        'appName': 'The Amplified Bible Flutter iOS',
        'appurl': 'https://apps.apple.com/app/id6459793603',
        'developed_by': 'MBX',
        'apptype': 'ios',
        'thumburl':
            'https://bibleoffice.com/BibleReplications/dev/v1/uploads/moreapp_img/moreapp_thumb132_1745498978.webp',
        'thumburl_2': '',
      },
      {
        'appId': '133',
        'appName': 'Bible Word Search Puzzle',
        'appurl': 'https://apps.apple.com/app/id6739329590',
        'developed_by': 'MBX',
        'apptype': 'ios',
        'thumburl':
            'https://bibleoffice.com/BibleReplications/dev/v1/uploads/moreapp_img/moreapp_thumb133_1745313891.png',
        'thumburl_2': '',
      },
      {
        'appId': '143',
        'appName': 'KJV Bible',
        'appurl': 'https://apps.apple.com/app/id6461349171',
        'developed_by': 'MBX',
        'apptype': 'ios',
        'thumburl':
            'https://bibleoffice.com/BibleReplications/dev/v1/uploads/moreapp_img/moreapp_thumb143_1745499032.webp',
        'thumburl_2': '',
      },
      {
        'appId': '154',
        'appName': 'New Jerusalem Bible',
        'appurl': 'https://apps.apple.com/app/id6460890871',
        'developed_by': 'MBX',
        'apptype': 'ios',
        'thumburl':
            'https://bibleoffice.com/BibleReplications/dev/v1/uploads/moreapp_img/moreapp_thumb154_1745499573.webp',
        'thumburl_2': '',
      },
      {
        'appId': '163',
        'appName': 'Messianic Bible',
        'appurl': 'https://apps.apple.com/app/id6472878164',
        'developed_by': 'MBX',
        'apptype': 'ios',
        'thumburl':
            'https://bibleoffice.com/BibleReplications/dev/v1/uploads/moreapp_img/moreapp_thumb163_1745499221.webp',
        'thumburl_2': '',
      },
      {
        'appId': '170',
        'appName': 'Geneva Bible Pro',
        'appurl': 'https://apps.apple.com/app/id6478524481',
        'developed_by': 'MBX',
        'apptype': 'ios',
        'thumburl':
            'https://bibleoffice.com/BibleReplications/dev/v1/uploads/moreapp_img/moreapp_thumb_1745584375.png',
        'thumburl_2': '',
      },
    ];
  }
}
