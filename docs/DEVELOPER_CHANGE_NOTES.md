# Developer change notes

Written 2026-12-06. Covers every code change made in this round of work.

**Read this first**

- None of these changes has been compiled, analysed or run. There was no Flutter toolchain where the edits were made. Run `flutter analyze` and a full build before anything else, and expect to fix small compile errors.
- The project is not a git repository, so there is no diff to review. The file list at the end of this document is the full set of touched files.
- No database schema change, no new package, and no change to `pubspec.yaml`. Two image files were added under `assets/journey/`, which is already registered.
- All paths are relative to `lib/` unless they start with `assets/` or `docs/`.

---

## 1. Paywall: loader stuck and plans not tappable after closing Apple's price sheet

### Issue

Reported by testers on every plan (1-month, 1-year, lifetime, 6-month, one-time plans, exit offer):

1. After tapping a plan and closing Apple's price sheet without buying, a loader kept spinning until the user tapped outside it.
2. Sometimes no other plan could be tapped afterwards.

### Cause

Paywalls do not run the purchase themselves. They push an invisible `SubscriptionScreen` "purchase host" route that runs the purchase and pops itself.

- On iOS, cancelling Apple's sheet often sends no event on the purchase stream. The host had nothing to react to, so it stayed alive for its 45-second timeout.
- While alive, the host route covered the paywall and absorbed every tap. That is the "cannot tap another plan" report.
- The host also re-showed the "Processing" loader when the app came back to the foreground. That is the stuck loader.

### Fix

Main file: `view/screens/intro_subcribtion_screen.dart`.

- **New route class `InvisiblePurchaseHostRoute`.** It blocks taps while a purchase is live and lets taps through once the purchase is judged abandoned. The widget tree is the same in both states (`AbsorbPointer` wrapping `IgnorePointer`), so the host's `State` is not recreated and the purchase is not started twice.
- **Abandon detection.** When the app returns to the foreground (Apple's sheet closed) with no purchase event, the host shows the loader for 3 seconds, then dismisses it and marks the purchase abandoned. The 45-second release timer stays as a backstop.
- **Release on next action.** `SubscriptionScreen.pushInvisibleBuyHost(...)` is the new single entry point. Tapping another plan, or closing the paywall, releases an abandoned host first (`releaseAbandonedBuyHost()`).
- **Safe pop.** `_popInvisiblePurchaseHost` now pops only if the host route is the current route. Otherwise it retries after 2 seconds. Before, it could pop whatever route was on top.
- **Apple sheet never appears.** If 6 seconds pass with the app still in the foreground, the host shows "The App Store is not responding. Please try again." and releases.
- **Purchase listeners.** The purchase-stream subscription is now stored and cancelled in `dispose`. Before, it was never cancelled, so every paywall visit left a listener behind. A host disposed with an unanswered purchase keeps its listener for 2 more minutes so a late success is still applied.
- **Cancel on a visible paywall** no longer shows "Something went wrong".

Callers switched to `pushInvisibleBuyHost`:

| File | Change |
|---|---|
| `view/screens/multi_select_paywall.dart` | `_startPurchase()`; releases the host in `_navigateAwayFromPaywall()`, `_onClose()` and `_claimExitGift()` |
| `view/screens/yearly_trial_paywall.dart` | `_startTrial()`; re-enables the button when the host is abandoned; releases in `_leavePaywall()` |
| `view/screens/multi_select_paywallscreen.dart` | `_startPurchase()` |
| `view/widget/credits_sheets.dart` | `_startPlan()` |

### Known limits

- Restore still uses the old blocking route. This is deliberate; it is bounded at about 9 seconds.
- On the out-of-credits sheet, after a cancel the user may need two taps outside to close it.
- A slow Apple sheet (over 6 seconds) can show the "not responding" message before the sheet appears.
- If a success arrives more than 3 seconds after the sheet closed and the user has already tapped another plan, the hand-off to Home may be missed. The purchase itself is still applied.
- A single app-wide purchase service would remove these edge cases. Recommended for a later release.

---

## 2. Splash: users stuck on the splash screen for minutes

### Issue

Users reported being stuck on splash, or waiting minutes to reach the reading screen.

### Cause

Splash ran `updateLocalDB()` on every launch (`view/screens/auth/splash.dart`).

- For each saved library item (bookmark, highlight, underline, note) it read the whole `verse` table and HTML-parsed rows until it found a match. Cost grew with library size, so heavy users were hit hardest.
- It also re-inserted every calendar row on each launch. The `calendar` table doubled every time the app opened.

### Fix

- **`view/screens/auth/splash.dart`**: `updateLocalDB()` is no longer called from `_initialize()`. The method still exists, uncalled. The verse flags it set are already painted by `LibraryVerseFlagsSync.reapplyToVerseTable()`.
- **`controller/dpProvider.dart`**: new `DBHelper.removeDuplicateCalendarRows()`. It deletes duplicate calendar rows, keeping the lowest `id` per `(title, date)`. It runs on splash and repairs tables that have already grown.
- **`utils/library_verse_flags_sync.dart`**: the fallback that matches a library row by plain text now reads and parses the `verse` table once per run, in a background isolate (`compute`), and only if at least one row could not be placed by book, chapter and verse. The matching rule is unchanged.

### Data safety

- No table is dropped, recreated or migrated. `bible_enc.db` stays at version 3.
- Library rows, reading progress, streak data and wallet credits are not written by these changes.
- `updateVersesDataByContentnew` and `updateVersesDataByContentnewcheck` are unchanged. Backup restore still uses them.

---

## 3. Daily journey invitation showed once per install

### Issue

The "Continue Today's Journey" sheet on Home set a lifetime flag on its first close, so a user saw it once and never again.

### Fix

`streak_flow/streak_flow_screens.dart`, `view/constants/share_preferences.dart`.

- The sheet now returns once a day while today's journey is not started.
- It pauses after 3 dismissals in a row (`StreakFlowNavigation.continuePromptMaxDismissals`).
- It resumes after a journey is completed on or after the day of the last dismissal.
- New preference key: `streak_flow_continue_prompt_dismiss_streak`.
- The old key `streak_flow_continue_prompt_lifetime_dismissed` is no longer read. Existing users who had dismissed it once will see it again.
- The sheet now pops with `true` for Continue and `false` for Not now.

---

## 4. Next-step suggestion after the journey

### Issue

The connection check-in only chose the day's content. It never led to another feature.

### Fix

`streak_flow/streak_flow_screens.dart`: new `_StreakCompleteNextStepCard` on the Streak Completed screen, between the stats bar and the Continue button.

| Check-in answer | Card opens |
|---|---|
| Very Far, Far | Find Peace (`PourOutWorriesScreen`) |
| Growing | Ask Anything (`ChatScreen`) |
| Close, Very Close | Prayer Wall (`PrayerWallScreen`) |

- The level comes from `connectionSliderValue` saved in `streak_flow_item_by_day`. If it is missing, no card is shown.
- The target opens on top of the Streak Completed screen, so "Continue My Journey" behaves as before.
- It is on the completed screen, not the check-in screen, so it cannot pull a user out of an unfinished journey.

---

## 5. Find Peace: Prayer Wall link and usage tracking

### Issue

Find Peace ended only in Prayer Guidance, and recorded nothing, so its use could not be measured.

### Fix

- **`streak_flow/take_moment_complete_screen.dart`**: new "Ask others to pray with you" link under Continue. `TakeMomentCompleteScreen` takes an optional `worryText`.
- **`streak_flow/take_moment_pray_screen.dart`**: passes `worryText` through.
- **`view/screens/prayer_wall/prayer_wall_screen.dart`**: new optional `startPostWithDescription`. After the auth state is loaded, the wall opens Post a Prayer once with that text as the description. The usual login check runs. Nothing is posted until the user submits.
- **Events** (worry text is never sent): `find_peace_opened`, `find_peace_started`, `find_peace_completed`, `find_peace_next_action` with `action` = `continue` or `prayer_wall`.

Not done: the unused `_showPublishOrChatChoice` dialog in `prayer_guidance_screen.dart` was left unused, because it opens Post a Prayer without the login check.

---

## 6. Rating prompts

### Issues

1. Analytics logged `app_rated` with `rating: 5` whenever a "rate" button was tapped. Apple never reports the rating, so the numbers were false.
2. When Apple's review sheet was unavailable, the user got a "not available" toast or nothing.
3. In chat, the first-share rating dialog appeared before the share sheet and blocked the share.
4. `about.dart` used a hardcoded App Store ID of a different app.

### Fix

- **`services/analytics/mixpanel_analytics_service.dart`**: new `trackReviewRequested(trigger)`, event `review_requested`. The three `trackAppRated` call sites now use it. `trackAppRated` remains but has no callers. **Mixpanel reports built on `app_rated` will drop to zero from this build.**
- **Store fallback**: `home_screen.dart`, `setting_screen.dart` and `about.dart` open the App Store listing when the review sheet is unavailable or throws.
- **`view/screens/chat/chat_screen.dart`**: share first, rating dialog after the share sheet closes.
- **`view/screens/dashboard/about.dart`**: `_appStoreId` now reads `BibleInfo.apple_AppId`.

Not changed: the five prompts still have separate "shown" flags. A single rating manager is in the plan document as second-group work.

---

## 7. Referral code missing from invite shares

### Issue

The out-of-credits "Invite friend" share and the About share had no referral code, so the inviter earned nothing.

### Fix

`view/widget/credits_sheets.dart` (`_invite()`) and `view/screens/dashboard/about.dart` now append the cached referral code, the same way the Home menu invite does. Both are tracked with `trackAppShared` (surfaces `out_of_credits_sheet` and `about`).

---

## 8. Notifications

### Issues

1. Every user got "New prayer on the Prayer Wall", including people who had never opened the wall.
2. Turning all three daily reminders off did not stop notifications. A "smart" daily notification took over.
3. There was no in-app way to turn Prayer Wall notifications off.

### Fix

- **Wall users only.** `PrayerWallLocalStore.hasUsedWall()` and `markWallOpened()` (`view/screens/prayer_wall/prayer_wall_local_store.dart`). `PrayerWallActivityNotifier` sends the new-prayer notification only when `hasUsedWall()` is true. It is true once the wall has been opened, or if the device already holds wall data from an earlier version. Likes and comments on the user's own prayers are unaffected.
- **All off is respected.** `SmartNotificationHelper.onUserTurnedSlotOff()` replaces the three `scheduleSmartNotificationIfNeeded()` calls in `setting_screen.dart`. When the last reminder is switched off, it sets `daily_notifications_all_off_by_user` and cancels the smart notification. Turning any reminder on clears the flag.
- **Settings toggle.** New "Prayer Wall" row under Morning / Afternoon / Evening (`_buildPrayerWallNotificationRow`). Key `is_prayer_wall_notification_on`, missing means on. It controls new prayers, likes and comments together. The activity snapshot is still saved while off, so switching on does not replay old activity.

### Known limit

Users who had switched all three reminders off before this build keep the smart notification until they toggle a reminder once. There is no reliable record of an earlier deliberate "all off".

---

## 9. "Your Faith Journey" screen redesign

### Issue

The screen was a plain calendar with lock icons, two streak cards and a total card. A reference design was supplied.

### Fix

`streak_flow/your_faith_journey_screen.dart`. Everything from `build` down was rewritten. `_load()` and the streak and calendar calculations are unchanged, apart from one new value, `_stepsToday`.

- **Days Connected card**: total completed days inside a laurel wreath image, a tagline, and a Bible image. It replaces the "Total Days Walked" card.
- **Streak row**: Current Streak and Best Streak in one card.
- **Calendar**: larger numbers, no lock icons. State is drawn on the number: filled circle (completed), orange ring (in progress), ring (today), dashed ring (missed), faded number (upcoming).
- **Today's Journey**: Connection Check-in, Verse, Devotion, Prayer as four linked circles.
- **Tapping a step** (`_openTodayStep`) follows the Daily Journey card rules:
  - Not started: any step opens the check-in.
  - In progress: a finished step opens alone; an unfinished step opens the pager at that step.
  - Finished: any step opens the read-only pager.
- The screen reloads on return. `daily_journey_screen.dart` now also reloads when the user comes back from this screen.

New assets: `assets/journey/faith_journey_laurels.png`, `assets/journey/faith_journey_bible.png`.

---

## New preference keys

| Key | Meaning |
|---|---|
| `streak_flow_continue_prompt_dismiss_streak` | Dismissals in a row of the journey invitation |
| `daily_notifications_all_off_by_user` | User switched all three daily reminders off |
| `is_prayer_wall_notification_on` | Prayer Wall notification toggle; missing means on |
| `prayer_wall_opened_once_v1` | Prayer Wall has been opened on this device |

## New analytics events

`review_requested`, `find_peace_opened`, `find_peace_started`, `find_peace_completed`, `find_peace_next_action`, `next_step_suggestion_shown`, `next_step_suggestion_accepted`, and `feature_used` with `continue_journey_prompt_accepted` or `continue_journey_prompt_dismissed`.

## Files touched

| File | Sections |
|---|---|
| `view/screens/intro_subcribtion_screen.dart` | 1 |
| `view/screens/multi_select_paywall.dart` | 1 |
| `view/screens/yearly_trial_paywall.dart` | 1 |
| `view/screens/multi_select_paywallscreen.dart` | 1 |
| `view/widget/credits_sheets.dart` | 1, 7 |
| `view/screens/auth/splash.dart` | 2 |
| `controller/dpProvider.dart` | 2 |
| `utils/library_verse_flags_sync.dart` | 2 |
| `streak_flow/streak_flow_screens.dart` | 3, 4 |
| `streak_flow/take_moment_complete_screen.dart` | 5 |
| `streak_flow/take_moment_pray_screen.dart` | 5 |
| `streak_flow/pour_out_worries_screen.dart` | 5 |
| `view/screens/prayer_wall/prayer_wall_screen.dart` | 5, 8 |
| `view/screens/prayer_wall/prayer_wall_local_store.dart` | 8 |
| `services/prayer_wall_activity_notifier.dart` | 8 |
| `services/smart_notification_helper.dart` | 8 |
| `services/analytics/mixpanel_analytics_service.dart` | 6 |
| `utils/rating_dialog_helper.dart` | 6 |
| `view/screens/chat/chat_screen.dart` | 6 |
| `view/screens/dashboard/home_screen.dart` | 6 |
| `view/screens/dashboard/setting_screen.dart` | 6, 8 |
| `view/screens/dashboard/about.dart` | 6, 7 |
| `view/constants/share_preferences.dart` | 3, 8 |
| `streak_flow/your_faith_journey_screen.dart` | 9 |
| `streak_flow/daily_journey_screen.dart` | 9 |

Related documents: `docs/TESTING_CHECKLIST.md` (test cases for each section) and `docs/FEATURE_SHOWCASE_AND_ENGAGEMENT_PLAN.md` (the wider plan and what is still open).
