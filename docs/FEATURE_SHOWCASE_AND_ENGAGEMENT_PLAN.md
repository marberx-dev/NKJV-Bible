# Feature showcase and engagement plan

Written 2026-12-06 from a read of the code in `lib/`. Nothing here was measured on a device or checked against live analytics. File references are relative to `lib/`.

Note: the folder is named NKJV, but the build config says "NLT Bible" (`view/screens/dashboard/constants.dart:9`).

---

## 1. Verdict

The app has many good features, but they sit side by side instead of leading into each other.

- **The connection check-in is collected and then barely used.** It only picks the day's verse, devotional and prayer. It never suggests Find Peace, the Prayer Wall or chat.
- **The main daily invitation shows once per install.** The "Continue Today's Journey" sheet sets a lifetime flag on its first close (`streak_flow/streak_flow_screens.dart:1993-2015`), so it never returns.
- **Rating prompts are not coordinated.** There are five live prompts with separate flags, only one checks how the user feels first, and one fires in the middle of reading.
- **Paywall and ad triggers have no shared limit.** A free user can meet several interruptions in a row, and the first paywall comes before any reading.
- **Several built features cannot be reached at all** (Study Plans, Reading Plans).

---

## 2. Feature showcase

There is no bottom navigation. Home is the Bible reader, and the drawer is the menu.

### Read
| Feature | What it does | How the user reaches it | Cost |
|---|---|---|---|
| Bible reader | Read by book and chapter, themes, fonts, Mark as Read | Home | Free |
| Audio Bible | Chapter audio or text-to-speech, speed control | Floating button on Home | Free |
| Search | Full-text search, links to topics and Ask | Reader app bar | Free |
| Verse actions | Highlight, bookmark, underline, note, verse image, copy, share, Ask | Tap a verse | Free |
| Verse for You | Personalised daily verses by chosen topics | Drawer, daily sheet | Free |
| Verses by Topic | Verses grouped by topic | Drawer, Search | Free |
| Reading Progress | Percent of Bible read, recent activity | Drawer only | Free |

### Daily habit
| Feature | What it does | How the user reaches it | Cost |
|---|---|---|---|
| Faith Journey (streak) | Four daily steps: Connect, Verse, Devotional, Prayer | Streak icon, drawer, notification | Free. +20 credits a day, +100 at 7 days |
| Connection check-in | "How is your connection with God today?" slider, Very Far to Very Close | Step 1 of Faith Journey | Free |
| Connection Insights | 7, 30 and 90 day view of check-ins, calendar | Drawer only | Free |
| Connection Paths | Multi-day guided paths, one day unlocks per day | Drawer only | Free |
| Milestones | Badges for streak days, paths and prayers | Drawer, unlock pop-ups | Free |
| Streak restore | Restore a missed day within 24 hours | Shown at launch after a miss | 50 credits |

### Pray and find peace
| Feature | What it does | How the user reaches it | Cost |
|---|---|---|---|
| Find Peace ("Give It to God") | Write a worry, 5 guided breaths, a matched prayer, 1 Peter 5:7 | Daily Journey card, Prayer Guidance banner | Free |
| Prayer Guidance | AI-written prayers by category or own request | Chat bubble, drawer, widget | 20/50/100 credits |
| Prayer Wall | Post a prayer, pray for others, comment, follow, share, update status | Drawer, Prayer Guidance card, notification | Free, login to post |

### Ask
| Feature | What it does | How the user reaches it | Cost |
|---|---|---|---|
| Ask Anything (AI chat) | Bible questions, three answer lengths, follow-ups, history | Chat bubble, drawer, "Ask" on any verse | 20/50/100 credits |

### Keep and share
| Feature | What it does | How the user reaches it | Cost |
|---|---|---|---|
| My Library | Bookmarks, highlights, underlines, notes, images, wallpapers, quotes | Drawer, Profile | Free |
| Backup & Sync | Encrypted file export and import, cloud backup | Drawer, Profile | Free, login for cloud |
| Wallpapers and Quotes | Image categories, download and share | Drawer | Free |
| Calendar | Personal events and church calendar | Drawer only | Free |
| Home-screen widgets | 9 widgets, including verse, streak, prayer and chat | Drawer, inline prompts | Free |
| Live Activities (iOS) | Streak, Continue Reading or Memory Verse on the lock screen | Automatic | Free |
| Invite Friends | Referral code, 100 credits each side | Drawer, sign-up, Profile | Login |

### Wallet and plans
| Feature | What it does |
|---|---|
| Wallet | 100 starting credits, +20 claim every 15 minutes, +50 per rewarded ad (2 a day), coin packs |
| Auto-renew plans (1 month, 1 year) | No ads, and Chat and Prayer use no credits |
| Lifetime | No ads and +5,000 credits, but Chat and Prayer still use credits |
| Digital Products | Books unlocked for 500 credits |

### Built but not reachable
- **Study Plans** and **Reading Plans**: the screens exist, but nothing opens them.
- **Bible version switching**: hidden because only one version is configured.
- **Quizzes**: do not exist. A notification action `open_quiz` does nothing.
- **e-Products store**: switched off by a flag.

---

## 3. What is connected today

**Good links that already exist**
- "Ask" on a verse opens chat with that verse, from the reader, lists, search and library.
- Find Peace ends by opening Prayer Guidance.
- Prayer Guidance has a Find Peace banner and a Prayer Wall card.
- A custom prayer request can be posted to the Prayer Wall.
- Streak completion gives credits, milestones, a share card and a widget prompt.

**Missing links**
- The connection level never leads to Find Peace, the Prayer Wall or chat.
- Find Peace never offers the Prayer Wall directly, and it records nothing, so the app cannot tell whether anyone uses it.
- Streak completion suggests no next step.
- Connection Insights tells a user "This week has felt distant" but has no button to do anything about it.
- Milestones count prayers for others, but the milestone screens have no button to the Prayer Wall.
- Onboarding answers are mostly wasted. "What's weighing on you" is used only in the onboarding demo. "How often do you read" and "What helps you grow" are never read.
- A ready dialog that offers "Publish to the Prayer Wall or continue in chat" exists but is never shown (`view/screens/chat/prayer_guidance_screen.dart:1654`).

---

## 4. Plan: connect features by how the user feels

### 4.1 One "next step" after the check-in

After the slider and its encouragement card, show a single suggested step. Keep the normal Continue button so the suggestion is optional.

| Connection level | Suggested step | Why |
|---|---|---|
| Very Far, Far | **Find Peace**: "Take two minutes to give this to God" | The user needs calm before content |
| Growing | **Ask Anything**, with a starter based on their onboarding "weighing on you" answer, or a **Connection Path** | The user wants help moving forward |
| Close, Very Close | **Pray for someone**: open the current Hotspot prayer on the Prayer Wall | A full heart can give |

Rules:
- One suggestion per day, and never more than one at a time.
- If the user has felt Very Far or Far for 3 or more days running, vary the suggestion (Find Peace, then a Connection Path, then "Ask others to pray for you").
- On Very Far and Far days, show no rating prompt, no paywall offer and no ad after the journey.

### 4.2 Prayer Wall at the moments that matter

| Moment | Invitation |
|---|---|
| End of Find Peace, after "Amen" | "Would you like others to pray with you?" Opens Post Prayer with the worry text filled in. The user reviews before posting. |
| After a Prayer Guidance request | Show the existing unused "Publish or continue in chat" dialog |
| After the streak Prayer step on a Close or Very Close day | "Someone needs prayer right now" with one Hotspot prayer and a Pray button |
| Someone prayed for the user's request | Already notified. Add "Thank them by praying for someone else" on the wall |
| Streak milestones (7, 30, 100 days) | "Celebrate by praying for three people" |
| User's prayer period ends | The banner exists. Add "Share how God answered" as a share moment |

Privacy: the worry text in Find Peace is private today and is not saved. Posting it must stay an explicit choice.

### 4.3 Where to show the suggestions

1. The connection card, straight after the slider.
2. The Streak Completed screen: one "next step" card under the stats.
3. The Daily Journey hub: reorder "Seek His Presence" so the matching card is first and marked "Suggested for today".
4. Connection Insights: add an action button under each insight message.
5. Home: bring back a once-a-day journey invitation (see 4.4).
6. Notifications: add Find Peace and Prayer Wall categories (see section 7).

### 4.4 Fix the daily invitation

The "Continue Today's Journey" sheet should return daily, not once per install. Suggested rule: show once a day if the journey is not done, stop after 3 dismissals in a row, and start again when the user next completes a journey.

### 4.5 Use the onboarding answers

| Answer | Use |
|---|---|
| "Feeling distant from God" | Offer Find Peace or a Connection Path in the first session |
| "Life feels overwhelming" | Put Find Peace first in Daily Journey for the first week |
| "I struggle to pray regularly" | Offer the prayer reminder and the Prayer widget on day 1 |
| "Hard to find verses that speak to me" | Lead with Verses by Topic and Ask |
| "Sharing verses with friends" | Show the verse-image share early |
| "Daily reminders and devotions" | Ask for notification permission with that reason |
| Reading frequency | Set the tone and number of reminders |

### 4.6 Record what is used

Find Peace saves nothing today. Record starts, completions and the next action, so the suggestions can be judged and improved.

---

## 5. Rating, feedback and share

### 5.1 What exists

| Prompt | When | Problem |
|---|---|---|
| Full-screen rating | After the first-ever streak completion | Day 1 is too early, and it follows a milestone pop-up and the completion screen |
| "Enjoying the app?" | First share | In the chat menu it appears before the share and blocks it |
| "How are you enjoying the app?" (Love It / It's Good / Needs Improvement) | After 20 counted actions, signed-out users only, when the app is reopened on the reader | Fires in the middle of reading. It is the only prompt that checks sentiment first |
| Settings "Rate Us", About "Rate Us" | User taps | Nothing happens if Apple's sheet is unavailable |

Other problems:
- There is no single "already rated" flag, so one user can be asked by each prompt.
- Analytics records a 5-star rating on every tap, so rating numbers are not real.
- Most paths show nothing when Apple declines to show its sheet. Apple shows it at most three times a year per user.
- An old 5-star dialog remains in the code and could misbehave for upgraded users with old saved values.
- `about.dart:33` holds a different App Store ID from the app's own.

### 5.2 Proposed rule: one gate, happy moments only

Use one prompt manager for every rating request.

**Ask only at a happy moment:**
- Streak day 3 or day 7 completed, on a Close or Very Close day.
- The user just prayed for someone, or was told someone prayed for them.
- The user marked a prayer as answered.
- The user finished a Connection Path.
- The user saved or shared a verse image, after the share is finished.

**Never ask:**
- During reading, at launch, or within the first 3 days.
- On a Very Far or Far day, or after Find Peace.
- In the same session as a paywall, an ad, an error or an out-of-credits sheet.

**Flow:**
1. "Are you enjoying the app?" with Love It / It's Good / Needs Improvement.
2. Love It: Apple's review sheet, with the App Store page as a fallback.
3. The other two: the feedback form, and a thank-you.
4. One shared record of "asked" and "rated". Wait at least 60 days between asks, and stop after 3 asks or once rated.

### 5.3 Share

Sharing is almost entirely passive buttons today.

**Add share invitations at these moments:**
- Streak milestones (7, 30, 100 days): the share card exists.
- Prayer answered: "Share how God answered."
- After a verse is highlighted for the first time: "Send this verse to someone."
- After finishing a Connection Path.

**Fixes:**
- Add the referral code to every app-invite share. The out-of-credits "Invite friend" share has none, so the user earns nothing.
- Show "You both get 100 credits" where the invite is offered.
- Track every share. Only the drawer invite and the daily-verse sheet are tracked today.

---

## 6. Paywall, offers and ads

### 6.1 What exists

| Trigger | When | Limit |
|---|---|---|
| Onboarding paywall | End of onboarding, before any reading | Once |
| Exit offer on first close | Closing the onboarding paywall | Once |
| Drawer, Settings, Profile, Wallet | User taps | None needed |
| Out-of-credits sheet | Chat or prayer with too few credits | None |
| AI milestone offer | 50th chat answer or 10th prayer | Once each |
| Verse-action upsell | After a set number of verse actions | Once |
| Image download limit | Every 4th download | None |
| Lifetime card on reader | After 5 reading ads | Until dismissed |
| Trial reminder | After a trial purchase | Once per purchase |
| Ads | App open, chapter swipes, Mark as Read, after streak, lists | 2-minute gap, reset at each launch |

### 6.2 Problems

1. **Paywall before value.** The first paywall comes before the user has read a chapter or tried a feature.
2. **No session limit.** At launch a free user can meet an app-open ad, the streak-paused screen, a post-streak ad, the journey sheet, the daily verse sheet and an update alert. Nothing coordinates them.
3. **Chat hits the wall in the first session.** 100 credits is about five short answers. The out-of-credits sheet then appears on every attempt.
4. **The free claim undercuts the credit model.** +20 credits every 15 minutes with no daily limit is about 80 an hour.
5. **Lifetime buyers still pay credits for AI**, while monthly subscribers do not. This will feel unfair unless explained clearly on the paywall.
6. **The "Lifetime" milestone offer sells the annual plan**, behind a dialog that cannot be dismissed.
7. **An exit offer that never shows.** The gift exit on the multi-select paywall needs the onboarding intent, which is not passed in.
8. **Some paywall entries skip the "purchases enabled" check** (Settings, Profile, Wallet, prayer credit sheet).
9. **Unused code:** two paywall screens, the Home exit offer and its red dot, and the resume app-open ad.
10. **Analytics gaps:** the yearly trial paywall sends no events. The multi-select paywall reports the wrong type when opened in-app. `trial_started` can fire twice. The verse-action upsell is reported as onboarding.

### 6.3 Proposed structure

**One interruption coordinator.** Every full-screen interruption asks it first.
- At most one full-screen interruption per app open, and at most two per session.
- At least 3 minutes between any two.
- Priority: purchase or trial messages, streak paused, update alert, paywall offer, rating, ads.
- Nothing during the first 60 seconds of reading.
- The app-open ad counts toward the gap.

**Paywall at moments of value:**

| Moment | Offer |
|---|---|
| After the first completed Faith Journey | "Keep your journey ad-free" |
| After the first helpful AI answer (user copies, shares or asks a follow-up) | AI plan |
| Credits run out | Keep the sheet, but show it once per session, then a small inline note |
| Streak day 3 and day 7 | Annual plan with the trial |
| Streak restore without credits | Offer the plan as well as credits |
| Onboarding | Keep it, but test a softer version shown after the first chapter or first journey |

**Never on a hard day.** No paywall offer after a Very Far or Far check-in or after Find Peace.

**Credits:** put a daily limit on the free claim, or lengthen the wait. Decide what Lifetime includes for AI and state it on the paywall.

---

## 7. Notifications

All notifications are local. There is no server push.

**Problems**
- **Turning every toggle off does not stop notifications.** A "smart" daily notification takes over. This should be an explicit choice.
- **Everyone is told about every new Prayer Wall post**, including people who never opened the wall. There is no in-app toggle.
- **Content is frozen when scheduled.** If the app is not opened, yesterday's message repeats.
- **No notification suggests Find Peace or the Prayer Wall**, and none uses the connection level.
- A rules table for inactive users exists but is never called.
- `open_quiz` does nothing, and `open_images` opens the verse list.
- After a trial purchase, the app may ask for notification permission straight away.

**Proposals**
- Add Find Peace and "pray for someone" messages, chosen by the last check-in.
- Send Prayer Wall "new prayer" only to users who have used the wall. Add a toggle.
- Schedule several days of varied content in advance.
- Turn on the inactive-user rules: day 2, day 5 and day 10 messages with different tones.
- Respect "all off".

---

## 8. Other gaps

- **No bottom navigation.** Everything except reading, chat and audio is in the drawer. Consider four tabs: Read, Journey, Pray, Ask.
- **Find Peace is buried.** It has two entry points, both inside other features.
- **Study Plans and Reading Plans** are built but have no entry point. Either add them to the drawer or remove them.
- **Reading has no link to the daily journey.** Mark as Read could offer "Pray about what you read".
- **Milestones give no reward.** A small credit reward would give them weight.

---

## 9. Suggested order of work

**First: small and safe**
1. Bring back the daily journey invitation.
2. Add the "next step" card after the check-in, mapped by connection level.
3. Add the Prayer Wall invitation at the end of Find Peace, and show the existing "Publish or continue" dialog.
4. Record Find Peace usage and all share and rating events.
5. Fix rating analytics, add the store fallback, and stop the chat share being blocked.
6. Add the referral code to every invite share.
7. Stop notifying non-users about new Prayer Wall posts, and respect "all off".

**Second: medium**
8. One rating manager with the sentiment gate and happy-moment rules.
9. One interruption coordinator for paywalls, ads, rating and sheets.
10. Use the onboarding answers for the first week.
11. Action buttons in Connection Insights and Milestones.
12. Mood-aware notifications and the inactive-user rules.
13. Paywall analytics fixes and the missing exit offer.

**Third: larger**
14. Move the onboarding paywall to a moment of value, as an A/B test.
15. Bottom navigation.
16. Review the credit model: free claim limit and what Lifetime includes.
17. Decide on Study Plans and Reading Plans.

---

## 10. What to measure

| Question | Events to add |
|---|---|
| Do suggestions work? | suggestion shown, accepted, dismissed, with connection level and surface |
| Does Find Peace help? | started, completed, next action, next day's connection level |
| Is the Prayer Wall growing? | invited, posted, prayed, by source moment |
| Are rating asks well placed? | gate shown, answer chosen, review sheet shown, feedback sent |
| Are interruptions under control? | each interruption with its type, and the count per session |
| Which paywall moments convert? | paywall shown by moment, with purchases |

Compare day-1, day-7 and day-30 retention and streak length before and after each change.

---

## 11. Status of the first group (2026-12-06)

Edited in code, not yet compiled or run.

| Item | Status | Where |
|---|---|---|
| Daily journey invitation returns daily, pauses after 3 dismissals in a row, resumes after a completed journey | Done | `streak_flow/streak_flow_screens.dart` |
| Next-step card by connection level | Done, on the Streak Completed screen (not on the check-in screen, so it cannot pull a user out of an unfinished journey) | `streak_flow/streak_flow_screens.dart` |
| "Ask others to pray with you" at the end of Find Peace, worry text as a draft | Done | `streak_flow/take_moment_complete_screen.dart`, `view/screens/prayer_wall/prayer_wall_screen.dart` |
| Find Peace usage events (`find_peace_opened`, `_started`, `_completed`, `_next_action`) | Done | `streak_flow/` |
| Rating: `review_requested` replaces the false 5-star `app_rated`; App Store page fallback; chat share no longer blocked | Done | `home_screen.dart`, `setting_screen.dart`, `about.dart`, `chat_screen.dart`, `rating_dialog_helper.dart` |
| Referral code on every invite share | Done | `view/widget/credits_sheets.dart`, `view/screens/dashboard/about.dart` |
| Show the unused "Publish or continue in chat" dialog | Not done: it opens Post a Prayer without the login check | |
| "New prayer" notification only for people who have used the Prayer Wall | Done | `services/prayer_wall_activity_notifier.dart`, `prayer_wall_local_store.dart` |
| Switching all three daily reminders off also stops the smart notification | Done. Users who switched all off before this build must toggle once for it to apply | `services/smart_notification_helper.dart`, `setting_screen.dart` |
| Settings toggle for Prayer Wall notifications (new prayers, likes, comments), on by default | Done | `setting_screen.dart`, `services/prayer_wall_activity_notifier.dart` |
| "Your Faith Journey" screen rebuilt to the reference layout (Days Connected, streak row, calendar, Today's Journey) | Done | `streak_flow/your_faith_journey_screen.dart` |
