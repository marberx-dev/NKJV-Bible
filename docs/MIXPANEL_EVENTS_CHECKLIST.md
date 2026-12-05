# Mixpanel Events Checklist (Old Paper / NLT)

Central Mixpanel singleton: `MixpanelAnalyticsService`  
(`lib/services/analytics/mixpanel_analytics_service.dart`)

Firebase keeps its separate `AnalyticsService` — do not merge them.

Event name constants: `lib/services/analytics/mixpanel_event_names.dart`  
Token: `.env` → `MIXPANEL_PROD_TOKEN` / `MIXPANEL_TEST_TOKEN` / `MIXPANEL_USE_PROD`  
(read via `MixpanelConfig`; not hardcoded in Dart)

---

## Event → call site

| Event | Wired at |
|---|---|
| `app_open_daily` | `MixpanelAnalyticsService.trackAppOpenDaily` ← `initialize()` / remote config |
| `onboarding_step_viewed` | `onboard_faith_screen.dart` — `initState` + `_next` (steps `intent`/`weigh`/`freq`/`grow`, index 1–4) |
| `onboarding_completed` | `preference_selection_screen.dart` — Start now CTA |
| `onboarding_intent_selected` | `onboard_faith_screen.dart` — `_IntentQuestionPage.onSelected` (+ super props) |
| `feature_used` | Existing call sites (home, chat, settings, audio, streak mood, …) |
| `widget_added` | `MixpanelAnalyticsService.checkWidgetAddedOnOpen` |
| `prayer_wall_opened` | `prayer_wall_screen.dart` |
| `prayer_wall_post_created` | `post_prayer_screen.dart` |
| `custom_prayer_generated` | `prayer_guidance_screen.dart` |
| `custom_prayer_read` | `prayer_guidance_screen.dart` |
| `paywall_shown` | `SubscriptionScreen.initState` (visible) · `MultiSelectPaywall._onPaywallOpen` (debounced) |
| `paywall_plan_selected` | Plan card tap: `SubscriptionScreen._buildPlanCard` · `MultiSelectPaywall` plan cards; also `_buyProduct` before StoreKit |
| `checkout_started` | `SubscriptionScreen._buyProduct` (before `buyNonConsumable`) |
| `trial_started` | `SubscriptionScreen._trackMixpanelPurchaseSuccess` (intro price) · `TrialStartedAlert.show` |
| `paywall_dismissed` | `SubscriptionScreen._navigateAwayFromPaywall` · `MultiSelectPaywall._navigateAwayFromPaywall` |
| `purchase_failed` | `SubscriptionScreen` purchase stream `error` / `canceled` |
| `exit_offer_shown` | `MultiSelectPaywall._presentExitOffer` · `SubscriptionScreen._showExitOfferBottomSheet` (`gift`) · onboarding lifetime exit (`lifetime`) |
| `exit_offer_converted` | `SubscriptionScreen._finishExitOfferYearlyBuyUiFast` |
| `purchase_success` | **Every SKU**: `_trackMixpanelPurchaseSuccess` via `_navigateToHomeAfterPurchaseSuccess` + exit finish path (once-guard) |
| `ai_credits_granted` | Lifetime wallet bonus · wallet top-up · streak day-7 bonus |
| `ai_credits_spent` | `chat_screen._deductChatCredits` · `prayer_guidance_screen` deduct paths |
| `credits_topup_purchased` | `wallet_screen._grantCreditsForPurchase` |
| `credits_exhausted` | `CreditsSheets.showOutOfCredits` |
| `notification_permission` | `onboard_faith_screen._requestNotificationPermission` |
| `notification_opened` | `NotificationsServices._onNotificationTap` |
| `chapter_read` | `DashBoardController.getBookContentForRead` finally (deduped per book:chapter) |
| `bookmark_added` | `HomeContentEditProvider.toggleBookmark` (add only) |
| `highlight_added` | `home_screen._applyMultiHighlight` (when applying color) |
| `note_added` | `HomeContentEditProvider.toggleNote` (new note) |
| `verse_shared` | `home_screen` daily-verse share text/image |
| `app_shared` | `home_screen` invite/share app |
| `streak_continued` | `StreakService.recordActivity` |
| `streak_broken` | `StreakService.recordActivity` (gap > 1 day) |
| `review_prompt_shown` | `home_screen.showMainFeedbackDialog` · `RatingDialogHelper` · Settings Rate Us |
| `app_rated` | home Rate · `RatingDialogHelper` · Settings (rating=5 proxy; OS sheet has no score) |

---

## Server-side (NOT in app)

```dart
// TODO(server-side Mixpanel): Fire subscription_renewed /
// subscription_cancelled / subscription_refunded / subscription_expired
// from the billing / RevenueCat webhook — do not fake these client-side.
```

(Also noted in `mixpanel_analytics_service.dart`.)

---

## Could NOT find a clean trigger (do not guess)

| Event / property | Why |
|---|---|
| `ai_credits_granted` for **6mo=1000 / 1yr=2000** purchase grants | App only grants Lifetime (5k) (+ milestone 1k) and top-ups / streak / signup. No 6mo/1yr credit grant path found — tell me where those grants live if they exist outside this tree. |
| `app_rated` true star value | StoreKit `requestReview()` does not return a rating; we fire with `rating: 5` when user taps Rate. |
| Push (`source: remote`) `notification_opened` | Only local notification tap path found (`FlutterLocalNotifications`). No FCM `onMessageOpenedApp` wiring found. |
| Exit offer `type: trial7` | Yearly exit → `gift`; onboarding lifetime exit → `lifetime`. No `trial7` overlay found. |

---

## Super properties

Registered on init and updated when values change:

`is_pro`, `subscription_status`, `current_plan_id`, `credits_balance`, `intent_answer`, `intent_index`, `paywall_branch`, `app_version`, `bible_version`, `days_since_install`
