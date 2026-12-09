# Test document — NLT Bible (Old Paper), Trello list "ANANDH DEC 7TH"

Date written: 8 Dec 2026
Build under test: ____________  Tester: ____________  Device / iOS: ____________

## Before you start

- None of these changes has been compiled or run yet. Make a build first. If the build fails, send the error to the developer and stop.
- Purchase tests need a sandbox Apple account. Use a fresh one unless the test says otherwise.
- Run every screen test on one small iPhone and one large iPhone, in light mode and night mode, unless the test says otherwise.
- Mark each test Pass or Fail. For a Fail, write what you saw and attach a screenshot or recording.
- Card 2248 (background music) was not worked on. There is nothing to test for it.

---

## A. Reading screen

| # | Card | Steps | Expected | Pass / Fail | Notes |
|---|---|---|---|---|---|
| A1 | 2227 | Open any chapter. Tap the flame icon in the top bar. | The Faith Journey screen opens. | | |
| A2 | 2227 | Look at the top bar. Tap ":". | No night mode icon and no font icon in the bar. The ":" menu shows a Night mode switch and a Text size slider with 5 steps. | | |
| A3 | 2227 | In the ":" menu, turn Night mode on, then off. | The screen changes theme each time. | | |
| A4 | 2250 | Close the app fully and open it. Open a chapter. Tap ":" and drag Text size one step at a time through all 5 steps. | The reading text behind the menu changes on every step while dragging. Tapping outside only closes the menu. | | |
| A5 | 2250 | After A4, close the app fully and open it again. | The chosen text size is still applied. | | |
| A6 | 2250 | Delete the app, install it again, open a chapter and repeat A4. | The first change works without restarting the app. | | |
| A7 | 2231 | Close the app fully. Open it in light mode and watch the top bar from the first moment. Repeat in night mode. | The top bar uses the current theme from the first frame. No dark bar flashes in light mode. | | |

## B. Chat and Prayer

| # | Card | Steps | Expected | Pass / Fail | Notes |
|---|---|---|---|---|---|
| B1 | 2229 / 2234 | Open the chat home screen and a chat detail screen. Tap ":" on each. | Text size slider is inside the ":" menu on both. No separate "AA" icon. | | |
| B2 | 2229 | Drag the Text size slider on a chat screen. | Chat text changes on every step. | | |
| B3 | 2229 | Ask a question and watch while the answer loads. | The loader is 3 waving dots. With Reduce Motion on (iOS Settings → Accessibility → Motion), the dots do not animate. | | |
| B4 | 2229 | Look at the input box before asking anything, then after the first answer, then after opening a recent conversation. | "Ask anything" before the first question. "Continue conversation" after it and in a recent conversation. | | |
| B5 | 2229 | After an answer, look below it. Tap one suggestion. | A section titled "Suggestions" shows under the latest answer only. The tapped suggestion is asked as a follow-up and its answer appears below the previous one. | | |
| B6 | 2239 | Fresh install. Open Chat. Then open Prayer. | The AI Consent screen does not show on opening either screen. | | |
| B7 | 2239 | On each screen, send the first question. | The AI Consent screen shows now. After accepting, the question is sent. | | |
| B8 | 2241 | Use up the free chat questions, then ask one more. Repeat for AI prayer. | The answer still arrives and is blurred. Below it is the card "Today's free questions are used" with the button "Unlock this answer". | | |
| B9 | 2241 | Tap "Unlock this answer". | The unlock / paywall flow opens. | | |

## C. Faith Journey and Streak

| # | Card | Steps | Expected | Pass / Fail | Notes |
|---|---|---|---|---|---|
| C1 | 2228 | Open Faith Journey with some steps not done. | The first unfinished step has a soft glow and a ripple on its right circle. No right arrow and no "UP NEXT" tag. | | |
| C2 | 2228 | Turn Reduce Motion on and open Faith Journey again. | No glow and no ripple. | | |
| C3 | 2228 | With Connect not done, tap Verse of the Day, then Devotional, then Prayer (one at a time). | Connect opens first each time. After Continue on Connect, Connect is marked done and the step you tapped opens. | | |
| C4 | 2228 | On Connect, look for a Skip option. Tap X or back. | Connect cannot be skipped. X and back return to Faith Journey without opening the tapped step. | | |
| C5 | 2253 | Open Your Faith Journey. Look at the wreath and the Bible picture at the top. | Both look toned to the Old Paper colours, are the same width, centred and sharp. Take before / after screenshots for review. | | |
| C6 | 2230 | Finish a streak. On Streak Completion tap "Ask others to pray". | Only the Prayer Wall opens. No rating pop-up. No login pop-up on arrival. | | |
| C7 | 2230 | On the Prayer Wall (not logged in), tap Like or Comment. | The login pop-up shows now. Never two pop-ups together. | | |
| C8 | 2233 | Look at the top of Streak Completion. | No two circles around the flame. No "20 credits earned" box. The new box fits on the same screen without scrolling. | | |
| C9 | 2249 | Streak → Devotion → tap Share. | A bottom sheet "Share Devotional" opens with two rows: Share as Text, then Share as Image. | | |
| C10 | 2249 | Close the sheet three ways: drag down, tap outside, tap "×". | Each one closes the sheet. | | |
| C11 | 2249 | Tap Share as Text. Then open the sheet again and tap Share as Image. | Text shares the devotional text. Image shares a devotional picture. | | |

## D. Give Your Worries to God (card 2252)

| # | Steps | Expected | Pass / Fail | Notes |
|---|---|---|---|---|
| D1 | Open the screen, tap the box, type some text. | The background picture stays still. Only the content moves above the keyboard. | | |
| D2 | Tap "Give It To God". | The next screen opens and its background does not jump up. | | |
| D3 | Type text, lock the phone for a few minutes, unlock, return, tap outside the box. | Keyboard closes. The typed text is still there. | | |
| D4 | Type text, switch to another app, come back, tap outside. | Same as D3. | | |
| D5 | Type text, open Control Centre or Notification Centre, close it, tap outside. | Same as D3. | | |
| D6 | Type text, receive a call or a notification banner, come back, tap outside. | Same as D3. | | |
| D7 | Type text, send the app to the background with the keyboard open, open it again. | The keyboard is closed and the box is in its normal place. | | |
| D8 | Type text and drag the page up or down. | Keyboard closes. | | |

## E. Onboarding

| # | Card | Steps | Expected | Pass / Fail | Notes |
|---|---|---|---|---|---|
| E1 | 2236 | Fresh install. Compare the first question ("What do you want most from NLT Bible") with the next question screen. | Question text and option text have the same font size and colour on both. | | |
| E2 | 2251 | Go to "How often do you read the Bible?". | "Get a daily reminder at your preferred time." shows just above Continue, centred, small, soft colour. The line does not show on the other questions. | | |
| E3 | 2251 | Check E2 on the smallest iPhone. | The Continue button is fully on screen. | | |
| E4 | 2237 | Reach "Preparing your Journey" and wait. | No Continue button. The next screen opens by itself when the progress finishes. | | |

## F. Paywalls (sandbox account)

| # | Card | Steps | Expected | Pass / Fail | Notes |
|---|---|---|---|---|---|
| F1 | — | In onboarding choose the Ask intent and reach the paywall. Repeat with Pray. | The auto-renewing paywall opens (1 Month, 1 Year, Lifetime). | | |
| F2 | — | Repeat with the Study intent and the All intent. | The one-time paywall opens (6 Months, 1 Year, Lifetime). | | |
| F3 | — | On the auto-renewing paywall, tap 1 Month, 1 Year and Lifetime in turn. | Nothing scrolls on a normal iPhone. The main button does not move when the plan changes. The line above the button and the line under it change with the plan. | | |
| F4 | — | Look at the main button on 1 Month and 1 Year, then on Lifetime. | "Start N Days Free" where N is the trial length set in the store (3 or 7). On Lifetime: "Unlock Lifetime Access". | | |
| F5 | 2238 | Leave the reminder switch on and start a trial. | One reminder is scheduled exactly 24 hours before the trial ends. | | |
| F6 | 2238 | With a new sandbox account, switch the reminder off and start a trial. | No reminder is scheduled. | | |
| F7 | — | On the one-time paywall tap 6 Months, 1 Year and Lifetime. | The green line under the button changes with the plan. "No subscription · Never auto-renews" shows. All three boxes are the same size. | | |
| F8 | 2240 | On the auto-renewing paywall tap the main button. | The loader is a bottom sheet with the app icon and 3 dots, not the centre spinner. | | |
| F9 | 2242 | Open the paywall, close it, and open it several more times without closing the app. | After the first time, prices show at once. | | |
| F10 | — | Tap "Continue with Limited Access", Restore Purchases, Terms and Privacy. | Each one works. | | |

## G. Exit offers (sandbox account)

| # | Card | Steps | Expected | Pass / Fail | Notes |
|---|---|---|---|---|---|
| G1 | 2232 | Ask or Pray intent. Close the paywall with "×". | The pop-up "Wait, take N% off your first year." shows once. The offer text is not repeated. | | |
| G2 | 2232 | Study or All intent. Close the paywall. | The pop-up "Wait, take N% off Lifetime Access." shows once, with "Includes 5,000 AI credits". | | |
| G3 | 2232 | On each pop-up tap "×". On a fresh install tap "No thanks, I'll continue with limited access". | Both go to the free app. | | |
| G4 | 2232 | After G3, open the paywall again and close it. | No pop-up this time. Straight to the app. | | |
| G5 | — | Use a sandbox account that already used the free trial. Ask intent, close the paywall. | The first-year pop-up is skipped. Straight to the app. | | |
| G6 | 2244 | Yearly pop-up: tap the button and confirm with Apple. Wait 10 seconds or more at each Apple step. | A loader stays on screen from Apple's sheet closing until the reading screen opens. | | |
| G7 | 2245 | Continue G6. Tap OK on Apple's success message and do not touch anything else. | The reading screen opens with the Premium Unlocked pop-up. No second tap on the button is needed. | | |
| G8 | — | Continue G7. Read the success message. | "Your first year of Premium has started at [price]. It renews at [price]/year. Cancel anytime in Settings." | | |
| G9 | 2244 / 2245 | Lifetime pop-up: repeat G6 and G7. | Same result: loader stays, reading screen opens with Premium Unlocked, no second tap. | | |
| G10 | — | After G9 open the wallet. Then delete the app, install, and tap Restore Purchases. | 5,000 credits were added once. Restore brings Lifetime back and does not add the credits again. | | |
| G11 | — | On each pop-up tap the button, then cancel on Apple's sheet. | The loader goes within 8 seconds or on a tap. The button works again. Nothing is purchased. | | |

## H. Other purchases (sandbox account)

| # | Card | Steps | Expected | Pass / Fail | Notes |
|---|---|---|---|---|---|
| H1 | 2243 | Make 10 AI prayers or 50 chats until the paywall shows. Buy a plan. | After Apple's success message, "Processing" does not stay. Premium is active. | | |
| H2 | 2235 | Clear the sandbox purchase history. Buy One Year. | The purchase goes through. It does not say the account already has Lifetime. If it does, send the console line starting with the paywall log to the developer. | | |
| H3 | 2245 | On the one-time paywall tap a normal plan and wait more than 6 seconds on Apple's sheet before confirming. | The purchase applies the first time. | | |
| H4 | — | Buy 1 Month and, on a new account, 1 Year from the auto-renewing paywall. | Each applies, the reading screen opens, Premium Unlocked shows. | | |

## I. Settings (card 2255)

| # | Steps | Expected | Pass / Fail | Notes |
|---|---|---|---|---|
| I1 | Open Settings and look at the Notification section. | Four flat rows with a thin line between them: Morning, Afternoon, Evening, Prayer Wall. Gold icons, time as plain text with a small arrow, green switches without ON / OFF text. No boxes. | | |
| I2 | Read the Prayer Wall row. | Subtitle: "Prayers from people you follow and comments". Note that the icon is a painted praying-hands picture, not a line icon. | | |
| I3 | Turn each of the four switches off and on. Leave Settings and come back. | Each switch keeps its position. | | |
| I4 | Tap the time on Morning, Afternoon and Evening. Change each one. | The time picker opens. The new time shows in the row and the reminder arrives at that time. | | |

## J. Existing users (update test)

| # | Steps | Expected | Pass / Fail | Notes |
|---|---|---|---|---|
| J1 | Install the current App Store version. Add bookmarks, highlights, notes, My Library items, build a streak and note the wallet coins. | — | | |
| J2 | Install the new build over it (do not delete the app). | All bookmarks, highlights, notes, My Library items, the streak and the wallet coins are still there. | | |
| J3 | With a premium account, repeat J1 and J2. | Premium is still active after the update. | | |

---

## Summary

| Section | Total | Pass | Fail |
|---|---|---|---|
| A. Reading screen | 7 | | |
| B. Chat and Prayer | 9 | | |
| C. Faith Journey and Streak | 11 | | |
| D. Give Your Worries to God | 8 | | |
| E. Onboarding | 4 | | |
| F. Paywalls | 10 | | |
| G. Exit offers | 11 | | |
| H. Other purchases | 4 | | |
| I. Settings | 4 | | |
| J. Existing users | 3 | | |
| **Total** | **71** | | |
