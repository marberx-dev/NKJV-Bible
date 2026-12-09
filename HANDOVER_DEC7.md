# Handover — Trello list "ANANDH DEC 7TH" (7 Dec 2026)

Board: Bala_Flutter Bible_IOS_Old Paper. App: NLT Bible, Old Paper theme.

## Read this first

- **Nothing in this batch has been compiled or run.** The changes were made on a machine without Flutter and checked by reading only. Start with `flutter pub get`, `flutter analyze`, then a device build.
- **The project is not in git.** The `lib` folder as it was before this batch is in `HANDOVER_DEC7_lib_before.zip` (next to this file). Unzip it outside the project to diff; do not unzip it inside the project or the analyzer will see two copies.
- **Old users must keep their data on update:** database, My Library, bookmarks, highlights, notes, streak and wallet coins. No change in this batch touches stored data or its keys on purpose; please keep it that way.
- The sibling folder `NKJV-Bible-new-one` is an older copy and was not touched.

## Most likely to need attention

1. **`lib/view/widget/paywall_sheet_loader.dart` (new).** Uses `flutter_easyloading` calls written from memory: `addStatusCallback`, `removeCallback`, `isShow`, `EasyLoadingStatus`, `indicatorWidget`, `boxShadow`. If the build fails, look here first.
2. **Fast purchase finish (card 2243).** `_finishHostBuyUiFast` in `lib/view/screens/intro_subcribtion_screen.dart`. See "Card 2243" below. Test every plan in sandbox and confirm the receipt still reaches the server.
3. **Sandbox "already purchased" pop-up (card 2235).** Cause not reproduced. See "Card 2235" below.

## Card 2243 — "Processing....." stays after a successful purchase

**Cause.** After Apple confirmed a purchase, the shared purchase code kept the loader up through: 1 s wait, receipt upload to the server (waits up to 8 s), 1 s wait, 2 s wait, StoreKit `completePurchase` (waits up to 8 s). That is about 5 s at best and about 20 s when the network steps are slow, which is common in sandbox. Purchases from the main paywall, the milestone paywall (50 chats / 10 prayers) and the out-of-credits sheet run on an invisible `SubscriptionScreen` laid over the screen, so nothing could be tapped meanwhile. No path was found where the loader stays forever.

**Fix.**

- `_finishHostBuyUiFast` (new) runs for every invisible purchase host. It grants the plan, starts the receipt upload and `completePurchase` in the background, shows "Purchase Successful" and leaves. Grants are the same as the old path:

  | Plan | Days | Plan level | Extra |
  |---|---|---|---|
  | 1 Month (auto-renew) | 30 | silver | — |
  | 6 Month | `_applySixMonthPremium` | silver | — |
  | 1 Year | 366 | gold | — |
  | 2 Year | 732 | gold | — |
  | Lifetime | lifetime | platinum | wallet bonus once |

- It returns `false` for a product it does not recognise, and the old path then handles it.
- The old path also fired an unawaited `verifyReceipt` request to Apple whose answer was never read. The fast path does not send it.
- `milestone_lifetime_iap_screen.dart`: dismisses any leftover loader when the purchase host closes, and ignores a second tap while a purchase is open.

**Not changed.** Exit offer (already had its own fast finish), restore, and the older full-screen paywall, which still uses the slow finish.

**To test (sandbox).**

1. Main paywall: buy 1 Month, 1 Year, Lifetime. Home should open within a second or two, right plan active, Lifetime adds the wallet bonus once.
2. Out-of-credits sheet: buy, and check you return to the chat or prayer screen with premium active.
3. Milestone paywall: reach the 10th prayer or 50th chat, buy 1 Year.
4. For each purchase, confirm it reaches the server (`purchaseSubmit`).

The Trello card is not ticked yet; tick it after this test passes.

## Card 2235 — sandbox says "already lifetime" after purchases were cleared

The owned check in `multi_select_paywall.dart` decides in this order: local plan is "platinum" → last product id stored in the Keychain → Apple restore (waits 2.5 s). The first two are skipped on sandbox builds (detected by `sandboxReceipt`).

Added in this batch:

- `_clearStaleLocalPlanForQa()`: on sandbox builds only, if Apple's restore returns nothing but a local plan or Keychain id exists, the local entitlement is cleared.
- A console line starting `MultiSelectPaywall OWNED CHECK:` that prints the build type, the product being bought, what was found as owned and where it came from.

Next step: reproduce the pop-up with the console attached and read that line.

## Other changes in this batch

| Card | What changed | File (under `lib/`) |
|---|---|---|
| 2236 | Onboarding Q1 title, subtitle and option text sizes and weights | `view/screens/onboard_faith_screen.dart` |
| 2237 | Preference screen moves on only when all steps are done and the progress bar has finished | `view/screens/dashboard/preference_selection_screen.dart` |
| 2238 | Free-trial toggle on the paywall. **Changed again by the v26 work below:** the switch now only turns the trial reminder on or off, and the button reads "Start 3 Days Free" | `view/screens/multi_select_paywall.dart` |
| 2240 | Bottom-sheet style loader on the paywall in place of the centre loader | `view/widget/paywall_sheet_loader.dart`, `view/constants/constant.dart`, `view/screens/multi_select_paywall.dart` |
| 2242 | Store prices are asked for once per app session and reused | `services/paywall_preload_service.dart`, `view/screens/intro_subcribtion_screen.dart`, `view/screens/yearly_trial_paywall.dart`, `view/screens/multi_select_paywall.dart` |
| — | Streak flow: Connect can no longer be skipped. The Skip button is removed; tapping another step while Connect is pending opens Connect first | `streak_flow/streak_flow_screens.dart` |

The other files that differ from the backup belong to the 16 cards already ticked in Trello (chat, prayer, chat history, home, prayer wall, faith journey, wallet, theme and text size): `main.dart`, `services/wallet_service.dart`, `streak_flow/daily_journey_screen.dart`, `streak_flow/take_moment_complete_screen.dart`, `streak_flow/your_faith_journey_screen.dart`, `view/constants/share_preferences.dart`, `view/constants/theme_provider.dart`, `view/screens/chat/chat_history_screen.dart`, `view/screens/chat/chat_screen.dart`, `view/screens/chat/prayer_guidance_screen.dart`, `view/screens/dashboard/home_screen.dart`, `view/screens/prayer_wall/prayer_wall_screen.dart`, and the new widgets `view/widget/locked_answer_view.dart` and `view/widget/text_size_menu.dart`.

## Paywalls and exit offers (prototype v26)

Brief: `Claude_Code_Prompt_Paywall_ExitOffer_v26.md`. Source of truth: `OldPaper_Intent_Onboarding_Prototype_v26_LifetimeSimple.html`. Not compiled, not compared on a device.

**Decisions from Anandh (7 Dec 2026)**

- Trial switch = reminder only. The free trial belongs to the store product and always starts; the switch only decides whether the one trial-end reminder is sent. A real "no trial" purchase would need two extra subscriptions without a trial.
- One-time exit offer buys `com.balaklrapps.newlivingtranslation.lifetimeadsfree.exitoffer` ($27.99), not the main Lifetime product.
- Crossed-out prices are off. Wording is "Special price", not "Limited-time offer".

**Per-app settings** (`lib/view/screens/dashboard/constants.dart`)

| Setting | Now | Meaning |
|---|---|---|
| `paywallShowYearWasPrice`, `paywallYearWasPriceUsd` | off, $39.99 | Crossed-out price on the 1 Year box. US dollar prices only |
| `paywallShowLifetimeWasPrice`, `paywallLifetimeWasPriceUsd` | off, $49.99 | Crossed-out price on the Lifetime box, both paywalls |
| `paywallOfferHasRealEndDate` | off | On = "Limited-time offer". Off = "Special price" |

**What changed**

| Area | Change | File (under `lib/`) |
|---|---|---|
| Auto-renewable paywall (chat, pray, and the in-app paywall) | Sunrise backdrop; new headline, subtitle and benefits per intent and for Lifetime; reminder switch or Lifetime info row; plan boxes resized with gold BEST VALUE badge and glow; fixed footer with proof line, "Start 3 Days Free" / "Unlock Lifetime Access", price line with lock, "Continue with Limited Access" | `view/screens/multi_select_paywall.dart` |
| One-time paywall (study, all) | Subtitle and benefit small text; green value line under the button; "No subscription · Never auto-renews" | `view/screens/intro_subcribtion_screen.dart` |
| Exit pop-ups | One shared pop-up card. Auto-renewable: 30% off first year (`oneyearautoexit`). One-time: 30% off Lifetime (exit-offer product). Shown once, only after close or "Continue with Limited Access" | `view/widget/exit_offer_popup.dart` (new), both paywall files |
| Calculated price text, trial length, eligibility | "$0.20 a day", "Save $41.89", "$2.08 a month", "SAVE 58%", "30% off" are all worked out from store prices. Also holds the trial-length and intro-eligibility helpers | `services/paywall_money.dart` (new) |
| Trial reminder | `reminderWanted` / `setReminderWanted`; the reminder is scheduled only when the switch is on, exactly 24 hours before the trial ends, using the store's trial length | `services/trial_reminder_ux.dart`, `view/screens/trial_started_alert.dart` |
| Analytics | Added `exit_offer_claimed`, `exit_offer_declined`, `continue_free_tapped`, `trial_reminder_toggled`, `trial_reminder_scheduled` (they were not in the code) | `services/analytics/` |
| Image | `assets/onboarding/paywall_sunrise.jpg`, taken from the prototype | — |

**Not matched, and why**

1. If the store does not return an offer price, or the person is not eligible (see "Cross-check" below), the pop-up is skipped and the person goes to the free app. In that case the "shown once" flag is not set.
2. People who are no longer eligible for a free trial still see "Start N Days Free" on the main paywall. The prototype has no wording for that case, so none was invented. Apple's own sheet shows the real terms.
3. Calculated figures are hidden when the store price is not written symbol-first (for example "5,99 €"), so those stores see a shorter line.
4. One-time exit pop-up chips are the same for study and all ("Understand verses · Connection Paths · Ad-free"). The prototype does this; the brief lists different chips for "all". The prototype wins.
5. Exit pop-ups have no Restore / Terms / Privacy row, as in the prototype. The paywall behind still has it.
6. Backdrop has no sepia tint; icons are Material icons, not the prototype's drawings (prayer uses a heart).
7. The one-time paywall keeps its existing layout and artwork. Only the items in the table were changed; it was not re-measured against the prototype.
8. The paywall "x" keeps its existing small, delayed style.
9. The exit-offer success message is a toast, not a full "You're in" screen.

**Cross-check: three things written without a build (added after the first pass)**

All three use `in_app_purchase_storekit` 0.4.7 (StoreKit 2 is its default; the app never calls `enableStoreKit1`). The API names were taken from the plugin source on GitHub `main`, not from the 0.4.7 tag, so confirm they compile.

*A. Intro-offer eligibility (30%-off-first-year pop-up)*

- Code: `paywallIntroOfferEligible()` in `lib/services/paywall_money.dart`, called from `_presentExitOffer()` in `multi_select_paywall.dart`.
- It calls `SK2Product.isIntroductoryOfferEligible(BibleInfo.exitOfferPlanid)` (added in plugin 0.4.3). Apple decides eligibility per subscription group, so a person who used the free trial on 1 Month or 1 Year is not eligible for the first-year price.
- Result `true`: pop-up shows. `false`: skipped. Could not be checked (iOS below 15, no network, plugin error): shows only if the device has no saved last-purchase id.
- The answer is kept for the app session, so Apple is asked once.
- Console line to read: `MultiSelectPaywall EXIT OFFER ELIGIBILITY: apple=... show=...`
- Check: (1) new sandbox user closes the paywall: `apple=true`, pop-up shows. (2) sandbox user who already used the free trial: `apple=false`, no pop-up, goes to the app. (3) the 1 Month, 1 Year and `oneyearautoexit` products are in the **same subscription group** in App Store Connect; if not, eligibility will not work as intended.

*B. Trial length read from the store*

- Code: `paywallTrialDays()` in `lib/services/paywall_money.dart`; used by `_trialDays`, `_ctaLabel` and `_trustLine` in `multi_select_paywall.dart`.
- It reads the product's introductory offer with payment mode "free trial" and converts it to days (3 days = 3, 1 week = 7). The button reads "Start 3 Days Free" or "Start 7 Days Free", and the line under it "Day 3:" or "Day 7:".
- If the store does not report a free trial, it falls back to 3.
- On the buy tap the length is saved (`TrialReminderUx.setTrialDays`) and reused by the reminder, the reminder text ("Day 7 of 7") and the "trial started" pop-up ("free for 7 days").
- Check: change the trial to 1 week on a sandbox product and confirm all four places say 7. Under StoreKit 2 the code looks for the free trial in `subscription.promotionalOffers` with type `introductory`; if the button still says 3 after the change, that list does not carry the intro offer in this plugin version and this function needs another source.
- Not changed: `trialDurationDays: 3` in the analytics call inside `intro_subcribtion_screen.dart`, and the fixed "3 days" texts on the older screens (`free_trial_intro_screen.dart`, `free_trail_screen.dart`, `yearly_trial_paywall.dart`).

*C. Reminder exactly 24 hours before the trial ends*

- Code: `markTrialStartedAndScheduleReminder()` and `scheduleTrialEndPush()` in `lib/services/trial_reminder_ux.dart`.
- Trial end = start time + trial length. Reminder = trial end minus 24 hours. For a 3-day trial started Monday 4:10 pm, the reminder fires Wednesday 4:10 pm. Before, it was 9 am on the day before the last free day.
- The start time is the moment the "trial started" pop-up runs on Home, a few seconds after purchase, not Apple's transaction time. It is saved, so opening the app again inside the trial does not move the reminder.
- Check: start a trial with the switch on and read the log line `Trial end reminder once at ...` (it prints UTC). With the switch off, no reminder is scheduled.

*D. Store requests (question from Anandh)*

- Prices are asked from Apple **once per app session**, not each time the paywall opens. `PaywallPreloadService.queryProductsOncePerSession` keeps every answered product in memory; both paywalls and both exit pop-ups go through it. A failed request is not remembered, so it is tried again. Nothing needed changing.

**To test**

1. Onboarding, chat and pray: 1 Month, 1 Year, Lifetime on a small and a large iPhone. Check nothing scrolls on a normal iPhone and the button does not move when the plan changes.
2. Reminder switch off, start a trial: no reminder is scheduled. Switch on: one reminder.
3. Close the paywall: pop-up once; "x" and "No thanks" go to the app; second close goes straight to the app.
4. Buy from each pop-up in sandbox. Lifetime exit must give Lifetime and the 5,000 credits once, and restore must bring it back.
5. Onboarding, study and all: 6 Months, 1 Year, Lifetime, then the Lifetime pop-up.

## Cards 2249 to 2253 (second batch, 7 Dec 2026)

Nothing here was compiled or run. Card 2248 (background music) is above 2249 on the list and was not part of this batch.

| Card | What changed | Files |
|---|---|---|
| 2249 Devotion share sheet | Share on Streak → Devotion now opens a bottom sheet "Share Devotional" with two rows, Share as Text then Share as Image, built from the image on the card. Drag down, tap outside or "×" closes it. What gets shared is unchanged. Verse of the Day and Prayer still use the old centre pop-up, because the card names Devotion only. | `lib/view/widget/streak_share_sheet.dart` (new), `lib/streak_flow/streak_flow_screens.dart` |
| 2250 Text size slider | Cause: the verse rows read the font size inside lazily built children, so the reading screen's GetX builder never knew it had changed and did not rebuild until something else did. The builder now reads `fontSize` and `selectedFontFamily` at its top, so the text follows the slider on every step and also when the saved size finishes loading after a fresh start. The size was already saved on every step. | `lib/view/screens/dashboard/home_screen.dart` |
| 2251 Onboarding reminder line | "Get a daily reminder at your preferred time." shows above Continue on "How often do you read the Bible?" only, in the same style as "Select all that apply". It is in the fixed footer, so the button cannot be pushed off screen. | `lib/view/screens/onboard_faith_screen.dart` |
| 2252 Give Your Worries to God | Problem 1: this screen already keeps its background fixed. The jump came from the next screen, which shrank while the keyboard was still closing. The keyboard is now closed before moving on, and the next two screens no longer resize for the keyboard. Problem 2 (cause not known): tap outside now also tells iOS to hide the keyboard, not only clears the focus, and the screen closes the keyboard when the app goes to the background and when it comes back. Dragging the page also closes it. The typed text is kept. | `lib/streak_flow/pour_out_worries_screen.dart`, `take_moment_intro_screen.dart`, `take_moment_rest_screen.dart` |
| 2253 Faith Journey top pictures | The wreath and the Bible are bright glossy pictures. Both now get the same small tone-down (less colour, slightly warmer) and the same width (150, equal halves of the card). The pictures themselves are not replaced. `_topArtToned = false` in the screen shows the originals. | `lib/streak_flow/your_faith_journey_screen.dart` |

Check on a build:

1. 2250: fresh start, open a chapter, drag Text size one step. The text behind the menu must change while dragging. Repeat on both chat screens (those already rebuilt on every step and were not changed).
2. 2252: run the five situations on the card. Problem 2 was fixed without a reproduction, so please confirm it on a device.
3. 2253: compare before and after in light and night mode and send the screenshots the card asks for. The tone values are in `_topArtTone`.
4. 2249: small and large iPhone, light and night mode.

## Cards 2244 and 2245 — exit offer: loader gap and no redirect after Apple's success

Not compiled, not run. Both need a sandbox test before the cards are ticked.

Both behaviours already existed in the code (a "Processing" loader, and an automatic move to the reading screen with Premium Unlocked), but each had a gap.

**Causes found**

1. *Loader disappears (2244).* When Apple's sheet closes, the app comes back to the front before the store reports the result. The yearly exit buy hid the loader after 3 s; the one-time paywall (Lifetime exit pop-up) hid it after 0.5 s. In sandbox the success message often comes later than that.
2. *Stuck until the button is tapped again (2245), one-time paywall.* 6 s after the buy tap, and again 0.5 s after Apple's sheet closed, the screen cleared its "buy in progress" flag. A success that arrived after that was ignored. The second tap bought again, the store answered at once, and only then Premium Unlocked showed.
3. *Same symptom, yearly exit pop-up.* If the hidden buy screen had already closed (slow store answer, or a second tap released it), the purchase was still granted, but nothing told the paywall to leave.
4. The Lifetime exit pop-up went through the slow finish (several fixed waits plus the receipt upload) before the reading screen opened.

**What changed** (`lib/view/screens/intro_subcribtion_screen.dart`, `lib/view/screens/multi_select_paywall.dart`)

- Loader stays up to 8 s after Apple's sheet closes (both paywalls), and stays while Apple's sheet or success message is on screen. A cancel reported by the store still hides it at once.
- One-time paywall: the 6 s timer no longer clears the buy while Apple's sheet is up, and a fresh "purchased" for the plan the screen asked for is applied even if the loader was already cleared (`lateVisibleBuy`).
- Yearly exit: `SubscriptionScreen.exitOfferBuyGranted` signals the paywall when the buy is granted; `MultiSelectPaywall._onExitOfferBuyGranted` then leaves for the reading screen. The normal path still runs once only.
- Lifetime exit pop-up now uses `_finishHostBuyUiFast` (same grants, no fixed waits).
- Compile fix: `SubscriptionScreen.releaseAbandonedBuyHost()` returned `void` but was used as a condition in `MultiSelectPaywall._runClaimExitGift`. It now returns `bool`.

**Sandbox test**

1. Chat or Pray onboarding → close paywall → exit pop-up → buy. Wait at each Apple step for 10 s or more. Expected: loader visible from Apple's sheet closing until the reading screen, then Premium Unlocked, with no second tap.
2. Study or All onboarding → close paywall → Lifetime exit pop-up → buy, same waits. Expected: the same, and the 5,000 credits once.
3. Open Apple's sheet and cancel on both. Expected: loader gone within 8 s (or on a tap), button works again, no purchase.
4. Buy a normal plan on the one-time paywall and wait more than 6 s on Apple's sheet. Expected: purchase applies the first time.

## Card 2255 — Settings → Notification section look

Not compiled, not run. Built from the image on the card.

- Morning, Afternoon, Evening and Prayer Wall are now flat rows with a thin line between them (no boxes): gold icon, name, time with a small arrow, plain green switch without ON/OFF text.
- Prayer Wall subtitle is now "Prayers from people you follow and comments".
- Only the look changed. Tapping the time still opens the time picker, and the switches save and schedule exactly as before.
- Icons are the closest built-in ones (`wb_twilight`, `wb_sunny_outlined`, `bedtime_outlined`). Prayer Wall uses the existing picture `assets/take_moment/praying_hands.png`, which is a painted picture, not the gold line drawing in the image. Swap in a line icon if the designer supplies one.
- File: `lib/view/screens/dashboard/setting_screen.dart` (`_notificationFlatRow`, `_notificationSwitch`, `_buildNotificationScheduleRow`, `_buildPrayerWallNotificationRow`).
- Check: small and large iPhone, light and night mode; toggle each switch and change each time.

## Still open

- **Cards 2244 and 2245:** fixes written, need the sandbox test above.
- **Card 2252, stuck input box:** fixed without a reproduction. Needs a device test.
- **Card 2253:** needs before and after screenshots for review.
- **Card 2232, exit offer:** built to prototype v26, see "Paywalls and exit offers (prototype v26)" below. Needs a build and a sandbox test.
- **Card 2243:** fix written, needs the sandbox test above.
- **Card 2235:** needs the console line from a reproduction.
- **Older full-screen paywall:** still shows 5–20 s of "Processing" after purchase.
- **Free-question count:** `WalletService.dailyFreeQuestions` has no configured number, so the locked-answer card shows generic wording.

---

## 8 Dec 2026 — Janaki "8-12 Recent build testing bugs" and Sabitha "8 dec recent build bugs"

Nothing below has been compiled or run (no Flutter on the machine used). Bracket balance was checked against the pre-change copy of every file.

### Janaki list

| Card | What was wrong | Change | File |
|---|---|---|---|
| 2268 | Night mode on from the ":" menu: black page first, paper later | The other paper picture was only decoded after the switch. Both papers are now decoded when Home opens (`_precacheBackupDialogAssets` list) | `view/screens/dashboard/home_screen.dart` |
| 2270 | Night mode off: top row stayed dark for a moment | Top bar colour under the light paper was dark brown `0xFF745248`; now cream `0xFFF5F0E6` | same |
| 2277 | Premium Unlocked pop-up uneven | More space above the crown (top padding 24 → 34), side margin on the description, the two cards in each row share one height (`IntrinsicHeight`) | same, `PremiumWelcomeAlert` |
| 2284 | Selected verse looked highlighted | Selection fill `0xFFf2b272` solid → `0x47F2B272` (28% tint) | `view/widget/verse_item_widget.dart` |
| 2266 | iPhone SE, Devotion → Share as Image: text covered the watermark | Share card text is shrunk only when it does not fit (`FittedBox` scaleDown at card width). Applies to all three streak share cards | `streak_flow/streak_flow_screens.dart`, `_streakShareCardForCapture` |
| 2285 | Update alert must become mandatory | See below | `view/widget/bible_upgrade_alert.dart`, `view/constants/share_preferences.dart` |
| 2262 | Background music from Verse of the Day, more tracks, choice in Settings | **Not done.** Same request as 2248. Needs music files and a decision on tracks | — |

**2285 in detail**
- Close icon removed from both alerts. The "or / You can always update from the App Store later" footer removed from both.
- First alert: Update Now + Remind Later. Remind Later saves the time and the store version (`upgrade_intro_remind_later_version`, new key).
- From the 3rd day: second alert, Update Now only, cannot be dismissed, stays open after the store opens, and is not saved as "alerted", so it returns on every app open until the app is updated.
- A newer store version than the one "Remind Later" was tapped for starts again with the first alert.
- Behaviour changes to know about: (1) the old "closed for ever" flag `upgrade_alert_dismissed_permanently` is no longer read, so users who closed the alert before will see it again; (2) Update Now on the first alert used to hide the alert for ever, it now counts as Remind Later.
- Compile check: uses `widget.upgrader.currentAppStoreVersion` (upgrader 11.4). If that getter is missing in the installed version, use `widget.upgrader.state.versionInfo?.appStoreVersion?.toString()`.
- While the second alert is open, the Continue Journey wait gives up after its existing 60 s limit and then waits for Home to be on top, as before.

### Sabitha list

| Card | What was wrong | Change | File |
|---|---|---|---|
| 2257 | Bottom loader visible under Apple's purchase sheet | Bottom-sheet loader is hidden while the app is not in front (Apple sheet / password prompt) | `view/widget/paywall_sheet_loader.dart` |
| 2259 | iPad: bottom loader appearing and disappearing | The loader followed every EasyLoading show/dismiss. Hiding now waits 400 ms and showing after the app comes back waits 450 ms, so quick dismiss/show pairs do not move it | same |
| 2271 | Loader stayed after the purchase sheet was closed without buying | Wait after the sheet closes 8 s → 4 s (both branches of `_dismissProcessingIfBuyAbandoned`) | `view/screens/intro_subcribtion_screen.dart` |
| 2258 | iPad paywall: headline block too high, big gap above plans | Tablets only: free space is shared above (flex 2) and below (flex 3) the headline block | `view/screens/multi_select_paywall.dart` |
| 2261 | iPad: lines beside "Choose How You Want to Grow" long and thick | Tablets only: each line is 48 wide next to the heading | `view/screens/intro_subcribtion_screen.dart`, `_buildPaywallSectionTitle` |
| 2260 | "Suggested for today" did not stand out | Light parchment card with brown label pill, larger title, gold rule, round arrow, and the Bible photo as background (new asset `assets/streak_completed_icons/suggested_today_bg.webp`, folder already declared in pubspec). Text keeps to the left 62% of the card; card minimum height 150 | `streak_flow/streak_flow_screens.dart` |
| 2280 | Welcome toast, Continue Journey and Update alert came together | Toast is shown and awaited (3.2 s) before Home continues; Update Alert is held by `BibleUpgradeAlertState.holdForWelcomeToast` until then | `home_screen.dart`, `bible_upgrade_alert.dart` |
| 2291 | Note with 5 verses selected saved on the last verse only | After the note is saved on the last verse it is copied to the other selected verses (`_applyNoteToSelection`): verse flag `is_noted` + one `save_notes` row per verse | `home_screen.dart` |

**2271 against 2244.** 2244 asked for the loader to stay between Apple's sheet closing and Apple's success message; 2271 asks for it to go when the sheet is closed without buying. A cancel often sends no event, so the two cannot be told apart at once. 4 s is the middle value. A success that arrives later still shows its own Processing and still goes to Home.

### To test first
1. Sandbox buy from the chat/pray paywall on iPhone and iPad: loader hidden under Apple's sheet, no flicker, success still lands on Home.
2. Close Apple's sheet without buying: loader gone in about 4 s.
3. Update alert with an older build number: first alert, Remind Later, then device date +3 days.
4. Select 5 verses → note → all 5 show the note icon and appear in My Library.

---

## 9 Dec 2026 — Sabitha list, "8 dec recent build bugs" (second round)

Not compiled (no Flutter on the machine that made these edits). Run `flutter analyze` first.

| Card | What was asked | What changed | File |
|---|---|---|---|
| 2280 (reopened) | Remove the "Welcome You. God's Word is always with you." toast | Toast and its two waits removed from `_checkAndShowDailyWelcomeToastInner`. The `dailyWelcomeFirstTimeShown` flag is still saved. The `holdForWelcomeToast` hold on the Update Alert is still set in `initState` but is now released almost at once. | `lib/view/screens/dashboard/home_screen.dart` |
| 2296 | Today's Journey ticks too large and too dark (normal theme) | Circle 50 → 40, icon 24 → 19. Normal-theme fill is now the text colour at 72% opacity (dark theme still gold). The connecting lines use the same colour. | `lib/streak_flow/your_faith_journey_screen.dart` (`_todaysJourneyCard`) |
| 2297 | Completed dates in the calendar had no tick | A completed date now shows its number with a small 15 px tick badge under it (as in the reference image), instead of a filled circle. Legend unchanged. | `lib/streak_flow/your_faith_journey_screen.dart` (`_dayCell`) |
| 2301 | Onboarding prayer page: replace Save / Share / Pray again with Copy and Share, both disabled | Two greyed labels, "Copy" and "Share", with no tap action. `_prayerSaved` and the `share_plus` import were removed from this file because nothing uses them now. | `lib/view/screens/onboarding_guidance_screen.dart` |
| 2307 | Paywall line under the button: remove "Cancel before, pay ₹0", keep it centred | Line is now `Today free · Day N: price/unit`. Its row was already centred, so the shorter line sits in the middle. | `lib/view/screens/multi_select_paywall.dart` |
| 2303 | Turning the free-trial switch off should select Lifetime | DONE (owner confirmed 9 Dec). `_toggleRemind` now selects the Lifetime card; the row then shows the Lifetime info line, and tapping 1 Month / 1 Year brings the switch back (on). The trial reminder can no longer be turned off here: `initState` calls `TrialReminderUx.setReminderWanted(true)`, which also turns it back on for users who had switched it off. The "Trial reminder turned off / We will remind you" toasts are gone. | `lib/view/screens/multi_select_paywall.dart` |

Test: (1) finish the streak flow and land on Home — no welcome toast; (2) Faith Journey in both themes — smaller, lighter ticks, completed dates show number + tick; (3) onboarding prayer page — only greyed Copy / Share; (4) paywall with 1 Month and 1 Year — line under the button ends after the price and is centred.

---

## 9 Dec 2026 — "Naren Bugs" list

Not compiled. Run `flutter analyze` first.

| Card | What was asked | What changed | File |
|---|---|---|---|
| 2292 | Onboarding questions: numbered circles let the user skip ahead without answering | A circle now only goes back to a step already passed (and `step` is updated with the page, which it was not before). Forward is only through Continue. `_StepperDots` takes `onStepTap` instead of the `PageController`. | `lib/view/screens/onboard_faith_screen.dart` |
| 2293 (suggestion) | Font Type list: show each font name in its own font | List title uses `fontFamily: itemlist[index]`. | `lib/view/screens/dashboard/FontType.dart` |
| 2294 | Prayer Wall: no Edit / Delete on own comments | The large comments sheet (the one opened from the wall) had no actions. Edit / Delete added for the user's own comments, calling the existing `_edit` / `_delete`. "Own" is still decided by the comment ids saved on the device (`PrayerWallLocalStore.loadMyCommentIds`), so comments posted from another device or before a reinstall are not editable. | `lib/view/screens/prayer_wall/prayer_wall_comments_sheet.dart` |
| 2308 | Prayer Wall: report a comment | "Report" link on every comment that is not the user's own (all three comment layouts). Opens the existing report-reason dialog (its title still says "Report Prayer"), then `PrayerWallService.reportComment`. **BACKEND TO CONFIRM:** there is no comment-report endpoint, so this posts to `/api/prayer-reports` with `report_reason: "Comment report: …"`, `report_type: "comment"`, `commentId`, `comment_text`. If the server rejects extra fields or allows one report per prayer per user, it needs a server change. | `prayer_wall_comments_sheet.dart`, `prayer_wall_service.dart` |
| 2299 | Prayer result: header takes too much space | Header is now the fixed title "Your Prayer" with the gold divider; the long request text and the subtitle line are gone from this view. `_prayerInstructionalSubtitle` is kept but unused. | `lib/view/screens/chat/prayer_guidance_screen.dart` (`_buildPrayerResponseView`) |
| 2305 | Sign up: Name accepts only numbers | Name must contain at least one letter (any language); letters + numbers still allowed. Sign-up screen only; Edit Profile "Full Name" not changed. | `lib/view/screens/authenitcation/view/signup_screen.dart` |
| 2306 | Sign up: verify the email with an OTP | NO CODE CHANGE. Sign-up already checks the email format and, on success, opens `OtpScreen` (`auth.notifier.dart`, about line 405). Needs a retest with exact steps if the OTP step is not appearing. | — |

---

## 9 Dec 2026 — Janaki list, "9-12 Recent build testing bugs"

Not compiled. Run `flutter analyze` first.

| Card | What was asked | What changed | File |
|---|---|---|---|
| 2268 (reopened) | Night mode switch shows a black page first | 8 Dec fix (precache both papers) kept. Added a paper-coloured base under the page image and the top bar in Night mode (`0xFF77574C`, the average colour of `night_mode.png`); before, the page had no base colour and the top bar's base was black. The reopen was on a build without the 8 Dec fix, and the video was not viewed, so this needs a retest. | `lib/view/screens/dashboard/home_screen.dart` |
| 2304 (+2299) | Prayer result: title at the top, no subtext, more room for the prayer | Title block removed from the body. The title is now in the top row between Back and the wallet, one line, with the small gold divider: the category name ("Thanksgiving") when a category was chosen, "Your Prayer" for a typed request. Replaces the 2299 change made earlier the same day. | `lib/view/screens/chat/prayer_guidance_screen.dart` (`_compactPrayerTitle`, app bar row, `_buildPrayerResponseView`) |
| 2310 | One-time paywall: same credits wording on all plans | "1,000 / 2,000 / 5,000 AI credits, earn more free". | `lib/view/screens/intro_subcribtion_screen.dart` (`_oneTimeCreditLine`) |
| 2311 | Streak completed: "SUGGESTED FOR TODAY" badge cut off | Badge moved out of the 62%-wide text column so it sizes to its text; padding 12 × 6; one line, font size unchanged. | `lib/streak_flow/streak_flow_screens.dart` |
| 2312 | Reopen shows default font size first, then the saved size | Saved font size / family are read in `main()` with the theme (`ThemeProvider.bootFontSize`, `bootFontFamily`) and used as the controller's starting values. | `lib/view/constants/theme_provider.dart`, `lib/controller/dashboard_controller.dart` |
| 2314 | Yearly with 3-day trial shows "Renews On 10 Dec 2027", expected 12 Dec 2027 | `_finishHostBuyUiFast` granted a flat 366 days (30 for monthly). For auto-renew 1 Month / 1 Year it now grants today + trial days + one period (`_firstPeriodWithTrial`), trial length from `TrialReminderUx.trialDays()`. **Still device-side maths.** It does not read Apple's expiry date, and it assumes the trial applied (a user who already used the trial is charged at once, so their date would be 3 days late). The exact fix is to store the StoreKit transaction / server receipt expiry and show that. Restore path unchanged. | `lib/view/screens/intro_subcribtion_screen.dart` |
| 2315 | Prayer request: Undo icon; confirm before Use default | Undo icon left of "Use default" (steps back through texts replaced by Use default; greyed when nothing to undo). Use default with typed text shows "Replace your text?": Use Default = default text only; Cancel = typed text followed by the default text (as the card asks). Empty field or unchanged default: fills without asking. | `lib/view/screens/chat/prayer_request_screen.dart` |
| 2128 | Push 24 h before renewal | Not touched (marked DEVELOPER SIDE). |
| 2262 | Background music | Not touched (needs tracks and a decision). |
