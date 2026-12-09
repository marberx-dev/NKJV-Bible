/// Exact Mixpanel event names from OldPaper_Mixpanel_Events_DevHandoff.md.
/// Do not rename — funnels join on these strings.
class MixpanelEventNames {
  MixpanelEventNames._();

  // Existing — keep as-is
  static const appOpenDaily = 'app_open_daily';
  static const onboardingStepViewed = 'onboarding_step_viewed';
  static const onboardingCompleted = 'onboarding_completed';
  static const featureUsed = 'feature_used';
  static const widgetAdded = 'widget_added';
  static const prayerWallOpened = 'prayer_wall_opened';
  static const prayerWallPostCreated = 'prayer_wall_post_created';
  static const customPrayerGenerated = 'custom_prayer_generated';
  static const customPrayerRead = 'custom_prayer_read';

  // Onboarding branching
  static const onboardingIntentSelected = 'onboarding_intent_selected';

  // Purchases / exit
  static const purchaseSuccess = 'purchase_success';
  static const exitOfferConverted = 'exit_offer_converted';

  // Paywall funnel
  static const paywallShown = 'paywall_shown';
  static const paywallPlanSelected = 'paywall_plan_selected';
  static const checkoutStarted = 'checkout_started';
  static const trialStarted = 'trial_started';
  static const paywallDismissed = 'paywall_dismissed';
  static const purchaseFailed = 'purchase_failed';
  static const exitOfferShown = 'exit_offer_shown';
  static const exitOfferClaimed = 'exit_offer_claimed';
  static const exitOfferDeclined = 'exit_offer_declined';
  static const continueFreeTapped = 'continue_free_tapped';
  static const trialReminderToggled = 'trial_reminder_toggled';
  static const trialReminderScheduled = 'trial_reminder_scheduled';

  // Credits
  static const aiCreditsGranted = 'ai_credits_granted';
  static const aiCreditsSpent = 'ai_credits_spent';
  static const creditsTopupPurchased = 'credits_topup_purchased';
  static const creditsExhausted = 'credits_exhausted';

  // Engagement / retention
  static const notificationPermission = 'notification_permission';
  static const notificationOpened = 'notification_opened';
  static const chapterRead = 'chapter_read';
  static const bookmarkAdded = 'bookmark_added';
  static const highlightAdded = 'highlight_added';
  static const noteAdded = 'note_added';
  static const verseShared = 'verse_shared';
  static const appShared = 'app_shared';
  static const streakContinued = 'streak_continued';
  static const streakBroken = 'streak_broken';
  static const reviewPromptShown = 'review_prompt_shown';
  static const appRated = 'app_rated';

  // Server-side only (billing / RevenueCat webhook) — NOT fired from the app:
  // subscription_renewed, subscription_cancelled, subscription_refunded,
  // subscription_expired
}

/// Fixed enum value sets from the handoff (spell identically everywhere).
class MixpanelEnums {
  MixpanelEnums._();

  // intent_answer
  static const intentChat = 'chat';
  static const intentPray = 'pray';
  static const intentStudy = 'study';
  static const intentAll = 'all';

  // paywall_type / paywall_branch
  static const onetime = 'onetime';
  static const autorenew = 'autorenew';

  // trigger
  static const triggerOnboardingEnd = 'onboarding_end';
  static const triggerFeatureGate = 'feature_gate';
  static const triggerExitOffer = 'exit_offer';
  static const triggerSettings = 'settings';
  static const triggerStreakReward = 'streak_reward';
  static const triggerDeepLink = 'deep_link';
  static const triggerManual = 'manual';

  // dismiss_method
  static const dismissCloseButton = 'close_button';
  static const dismissBack = 'back';
  static const dismissSwipeDown = 'swipe_down';
  static const dismissSystem = 'system';

  // failure_reason
  static const failUserCancelled = 'user_cancelled';
  static const failPaymentDeclined = 'payment_declined';
  static const failNetwork = 'network';
  static const failPending = 'pending';
  static const failUnknown = 'unknown';

  // credits reason
  static const creditsPurchase = 'purchase';
  static const creditsSignup = 'signup';
  static const creditsTopup = 'topup';
  static const creditsEarned = 'earned';

  // subscription_status
  static const statusFree = 'free';
  static const statusTrial = 'trial';
  static const statusActive = 'active';
  static const statusGrace = 'grace';
  static const statusExpired = 'expired';
  static const statusCancelled = 'cancelled';

  // onboarding step_name
  static const stepIntent = 'intent';
  static const stepWeigh = 'weigh';
  static const stepFreq = 'freq';
  static const stepGrow = 'grow';
}
