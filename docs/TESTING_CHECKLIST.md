# Testing checklist

Written 2026-12-06. For the testing team. Each section says what the problem was, what should happen now, and how to check it.

**Before you start**

- This build contains changes that were not run before hand-over. Report anything that looks wrong, even if it is not on this list.
- Use an iPhone with a sandbox Apple ID for the purchase tests.
- Some tests need a second account (Prayer Wall likes and comments).
- Some tests need a new day. Change the device date, or test over several days.
- "Fresh install" means delete the app, then install this build.
- "Update install" means install the current App Store build, use it, then install this build over it without deleting.

---

## 1. Most important: nothing is lost on update

**Why:** the launch code changed. Existing users must keep everything.

**Set up on the App Store build**

1. Add at least 20 bookmarks, 20 highlights in different colours, 10 underlines and 10 notes, across several books.
2. Mark several chapters as read.
3. Complete the daily journey on 2 or more days so there is a streak.
4. Note the wallet credit balance.
5. Add 2 personal calendar events.
6. Note the last chapter you were reading.

**Then install this build over it and check**

| # | Check | Expected |
|---|---|---|
| 1.1 | Open the app | Reaches the reading screen without a long wait |
| 1.2 | My Library | Every bookmark, highlight, underline and note is there |
| 1.3 | Reading screen, the verses you marked | Each verse shows its bookmark, highlight colour, underline and note |
| 1.4 | Reading Progress | Same chapters and percentage as before |
| 1.5 | Streak | Same streak number and same completed days in the calendar |
| 1.6 | Wallet | Same credit balance |
| 1.7 | Calendar | Your 2 events are there, each shown once |
| 1.8 | Last-read chapter | Opens where you left off |
| 1.9 | Subscription | A subscribed account is still subscribed, with no ads |

---

## 2. App stuck on the splash screen

**Previous problem:** some users waited minutes on the splash screen. It was worse for people with many bookmarks, highlights and notes, and it got worse with every launch.

**Now:** launch time should not grow with the size of the library.

| # | Steps | Expected |
|---|---|---|
| 2.1 | Use the update install from section 1. Close the app fully and open it 5 times. Time each launch. | Each launch reaches the reading screen quickly. The 5th is no slower than the 1st. |
| 2.2 | Add 100 or more library items, then close and reopen | No noticeable extra wait |
| 2.3 | Open the app in airplane mode | Still reaches the reading screen |
| 2.4 | Fresh install, first launch | First-time setup completes and the reading screen opens |
| 2.5 | Open the Calendar after several launches | Each event appears once, not repeated |
| 2.6 | Restore a backup file (Backup & Sync) | Library items return and marks show on the verses |

---

## 3. Paywall: loader keeps spinning, plans cannot be tapped

**Previous problem:** after tapping a plan and closing Apple's price sheet without buying, a loader kept spinning until you tapped outside it. Sometimes no other plan could be tapped.

**Now:** the loader clears by itself within about 3 seconds, and you can tap another plan straight away.

Repeat 3.1 to 3.3 for **each** plan: 1-month, 1-year, lifetime, 6-month, the one-time plans, and the exit offer.

| # | Steps | Expected |
|---|---|---|
| 3.1 | Tap the plan. When Apple's sheet opens, close it without buying. | Any loader disappears by itself in about 3 seconds. No "Something went wrong" message. |
| 3.2 | Straight after 3.1, tap a different plan | Apple's sheet opens for the new plan |
| 3.3 | Tap a plan, close Apple's sheet, then tap the paywall's close (X) | The paywall closes normally |
| 3.4 | Tap a plan and complete the purchase | Purchase succeeds, the app goes to Home, ads are gone, the plan shows as active |
| 3.5 | Cancel once, then buy the same plan | Purchase succeeds, charged once |
| 3.6 | Cancel plan A, then buy plan B | Plan B is active, not plan A |
| 3.7 | Tap Restore with an account that has a purchase | Purchase restored |
| 3.8 | Tap Restore with an account that has no purchase | A clear message, and the paywall still works |
| 3.9 | Turn on airplane mode, tap a plan | A message appears within a few seconds and the paywall still works |
| 3.10 | Yearly trial paywall: tap Start trial, close Apple's sheet | The button becomes usable again |
| 3.11 | Run out of credits in chat, tap a plan on the sheet, close Apple's sheet | Loader clears, and the sheet can be closed and used again |
| 3.12 | Open and close the paywall 10 times, then buy | One purchase, one success message |

**Known and accepted**

- On the out-of-credits sheet, after cancelling you may need to tap outside twice to close it.
- If Apple's sheet takes more than 6 seconds to appear, "The App Store is not responding. Please try again." may show first.
- Restore can show a loader for up to about 9 seconds.

---

## 4. "Continue Today's Journey" invitation

**Previous problem:** this sheet on the Home screen appeared once after install and never again.

**Now:** it appears once a day while today's journey is not started. It stops after you dismiss it 3 days in a row, and returns after you complete a journey.

| # | Steps | Expected |
|---|---|---|
| 4.1 | New day, journey not started, open the app | The sheet appears |
| 4.2 | Tap "Not now", close and reopen the app the same day | The sheet does not appear again that day |
| 4.3 | Tap "Continue" | The Connection Check-in opens |
| 4.4 | Dismiss it on 3 days in a row, then open on day 4 | The sheet does not appear |
| 4.5 | After 4.4, complete a journey from the streak icon, then open the app the next day | The sheet appears again |
| 4.6 | Update install where the sheet was dismissed in the old build | The sheet appears again |
| 4.7 | Open the app when today's journey is already done | The sheet does not appear |

---

## 5. Suggestion card on the Streak Completed screen

**Previous:** nothing was suggested after finishing the journey.

**Now:** a "Suggested for today" card appears above the "Continue My Journey" button. It depends on the slider answer in the Connection Check-in.

| # | Slider answer | Card shows | Tapping it opens |
|---|---|---|---|
| 5.1 | Very Far | Find Peace | Find Peace |
| 5.2 | Far | Find Peace | Find Peace |
| 5.3 | Growing | Ask Anything | Chat |
| 5.4 | Close | Pray for someone | Prayer Wall |
| 5.5 | Very Close | Pray for someone | Prayer Wall |

| # | Steps | Expected |
|---|---|---|
| 5.6 | Tap the card, then go back | You return to the Streak Completed screen |
| 5.7 | Then tap "Continue My Journey" | Works as before (rating screen on the first-ever completion, otherwise Home) |
| 5.8 | Check the streak and credits after 5.6 and 5.7 | Streak counted once, +20 credits once |
| 5.9 | Small iPhone | The card and button are reachable by scrolling, nothing is cut off |

---

## 6. Find Peace: "Ask others to pray with you"

**Previous:** Find Peace ended with only a Continue button.

**Now:** the "Well done!" screen also has an "Ask others to pray with you" link.

| # | Steps | Expected |
|---|---|---|
| 6.1 | Find Peace: type a worry, finish the breathing and prayer | "Well done!" shows Continue and the new link |
| 6.2 | Logged in: tap the link | Prayer Wall opens, then Post a Prayer opens with your worry text in the description |
| 6.3 | Edit the text and post | Prayer is posted and appears on the wall |
| 6.4 | Tap the link, then cancel Post a Prayer | Nothing is posted. You are on the Prayer Wall. |
| 6.5 | Logged out: tap the link | You are asked to log in first. After login, Post a Prayer opens with the text. |
| 6.6 | Logged out: tap the link, cancel the login | Nothing is posted |
| 6.7 | Tap Continue instead | Works as before (Home, then Prayer Guidance) |
| 6.8 | Tap the link with no internet | "No internet connection" message, no crash |

---

## 7. Rating

**Previous problems**

- In chat, the first time you shared an answer, a rating pop-up appeared before the share sheet and got in the way.
- Tapping "Rate Us" sometimes did nothing, or showed "review request not available".
- About → Rate Us could point to a different app.

| # | Steps | Expected |
|---|---|---|
| 7.1 | Fresh install. In chat, share an answer for the first time. | The share sheet opens first. The rating pop-up appears only after you close it. |
| 7.2 | Share a second time | No rating pop-up |
| 7.3 | Settings → Rate Us | Apple's rating sheet appears, or the App Store page for **this** app opens. Never nothing. |
| 7.4 | About → Rate Us | Same as 7.3, and it is this app's page |
| 7.5 | Tap Settings → Rate Us several times in one day | Each tap gives the sheet or the App Store page, never a "not available" message |
| 7.6 | Rate Us with no internet | A "no internet" message |

---

## 8. Invite a friend: referral code

**Previous problem:** the "Invite friend" button on the out-of-credits sheet, and the share button in About, sent a message without the referral code.

| # | Steps | Expected |
|---|---|---|
| 8.1 | Logged in with a referral code. Run out of credits, tap "Invite friend". | The message includes "Use my referral code when you sign up:" and your code |
| 8.2 | About → share | Same |
| 8.3 | Home menu → Invite | Same as before, code included |
| 8.4 | Logged out, repeat 8.1 | Message is sent without a code, no crash |
| 8.5 | A friend signs up with the code | Both accounts receive the referral credits |

---

## 9. Notifications

### 9a. Prayer Wall "new prayer" notification

**Previous problem:** everyone was notified of every new prayer, even people who never opened the Prayer Wall.

| # | Steps | Expected |
|---|---|---|
| 9.1 | Fresh install, never open the Prayer Wall. Post a prayer from a second account. | No "New prayer on the Prayer Wall" notification |
| 9.2 | Open the Prayer Wall once. Post another prayer from the second account. | The notification arrives |
| 9.3 | Post your own prayer. Like and comment on it from the second account. | You are notified of the like and the comment |

### 9b. Prayer Wall toggle in Settings (new)

Settings → Notification now has a "Prayer Wall" row under Morning, Afternoon and Evening. It is on by default.

| # | Steps | Expected |
|---|---|---|
| 9.4 | Open Settings | The Prayer Wall row is there and is on |
| 9.5 | Switch it off. From the second account, post a prayer, and like and comment on yours. | No Prayer Wall notifications |
| 9.6 | Switch it on. Like again from the second account. | The new like is notified. Activity from while it was off is not replayed. |
| 9.7 | Switch it off, close and reopen the app | It is still off |
| 9.8 | Check the row in dark mode and on a small iPhone | Readable, matches the rows above |

### 9c. Turning all reminders off

**Previous problem:** with Morning, Afternoon and Evening all switched off, a daily notification still arrived.

| # | Steps | Expected |
|---|---|---|
| 9.9 | Switch all three off. Wait a full day. | No daily notification |
| 9.10 | Switch Morning back on | The morning notification arrives at its time |
| 9.11 | Fresh install, do not touch the toggles | Notifications behave as before |

**Known and accepted:** if all three were already off before updating, switch any one on and off once for 9.9 to apply.

---

## 10. Your Faith Journey screen (new design)

Open it from the Daily Journey screen.

**Previous:** a calendar with lock icons, two streak cards and a "Total Days Walked" card.

**Now, top to bottom**

1. **Days Connected**: a number inside a gold wreath, a line of text, and a Bible picture.
2. **Current Streak and Best Streak** in one card.
3. **Calendar** with no lock icons.
4. **Today's Journey**: four circles (Connection Check-in, Verse, Devotion, Prayer).

| # | Check | Expected |
|---|---|---|
| 10.1 | Days Connected number | Equals the number of completed days |
| 10.2 | Days Connected at 0, 1, 10 and 100 or more | The number stays inside the wreath |
| 10.3 | Current and Best Streak | Same values as the old build |
| 10.4 | A completed day in the calendar | Filled dark circle |
| 10.5 | A day started but not finished | Orange ring |
| 10.6 | Today, not started | Ring around the number |
| 10.7 | A missed day after install | Dashed ring |
| 10.8 | Future days | Faded numbers, no lock icons |
| 10.9 | Month arrows | Previous and next months show the correct days |
| 10.10 | Themes: vintage, white, light brown, dark | Text and images are readable in each |
| 10.11 | Small iPhone and iPad | Nothing overlaps or is cut off |

**Tapping the steps in Today's Journey (new)**

| # | Steps | Expected |
|---|---|---|
| 10.12 | Nothing done today: tap any of the four steps | The Connection Check-in opens |
| 10.13 | Check-in done only: tap Verse | The Verse step opens |
| 10.14 | Some steps done: tap a step that is already done | That step opens |
| 10.15 | All four done: tap any step | A read-only view opens, and you can swipe between the four |
| 10.16 | Do a step, then come back | The circle is filled with a tick. The streak and calendar update when the journey is complete. |
| 10.17 | Finish the last step from here | The Streak Completed screen shows. Streak and credits are counted once. |
| 10.18 | Go back to Daily Journey after 10.16 | Its ticks match this screen |
| 10.19 | Tap a step twice quickly | It opens once |

---

## Reporting

For each failure, please give the test number, the device and iOS version, whether it was a fresh or update install, and a screen recording where possible.
