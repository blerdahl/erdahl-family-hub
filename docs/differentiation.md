# BrightDoor Differentiation Brief (v1, Oct 31 2026)
Source research: competitor scan, Oct 31 2026. Anything marked (unverified) has not been confirmed.

## (a) Positioning
**BrightDoor is the calm, private, ad-free iPhone/iPad app where two parents run the household *and* the baby from one place, with the load shared fairly and all data kept on their own devices.**

Top 5 differentiators
1. **Household and baby in one app.** Cozi, FamilyWall, and TimeTree have no baby log. Huckleberry, Glow, and Nighp have no groceries or chores. Parents today pay for and juggle two or more apps.
2. **Built for two partners.** Each parent uses their own Apple ID through CloudKit sharing, so no one shares a login (Huckleberry has everyone sign in to one account). The app hands off between parents and suggests a fair split of the load. It never keeps score.
3. **Private and on-device.** It needs no servers or account, has no ads, and runs its AI on the device with Apple Foundation Models. Cozi's free tier is ad-supported and got a Common Sense Privacy "Warning". Ohai and Cozi Max send email and photos to cloud AI.
4. **The daily habit is never paywalled.** Logging, lists, calendar range, and month view stay free. Cozi's 30-day calendar cap and paywalled month view, Glow's paid sharing, and Huckleberry's paid predictions are the opposite.
5. **Deep native Apple integration.** It uses Reminders as the list store, Siri and Shortcuts, Live Activities, widgets, and iPad. It is fair value at $39.99/yr, compared with Huckleberry Premium at $119.99/yr, Ohai Duo at $19.99/mo, and Skylight Plus at $79/yr on top of the hardware.

## (b) Product principles (apply to every feature)
DO
- Make every common log (feed, diaper, sleep, grocery item, to-do) take 3 taps or fewer from the Home tab, a widget, the Live Activity, or Siri.
- Treat both parents as equal owners. Every item shows who added it or did it, and handoff is a core feature.
- Use progressive disclosure: show today first, put detail one tap away, and keep advanced settings collapsed.
- Keep everything working offline, and let CloudKit sync resolve conflicts (last-writer-wins plus de-dupe).
- Let users export their data at any time (CSV, PDF, Reminders). Shutdowns at Maple, OurHome, and Milo prove lock-in hurts users.
- Write insights in a gentle, non-judgmental tone ("about 2h 40m since the last feed"). Never use guilt or streak shaming.
- Make Premium a set of additions: forecasts, recaps, the pediatrician PDF, AI planning, themes.
DON'T
- Never show ads or sponsored products, and never "suggest" brands in a list (Cozi did this).
- Never cap the calendar's range or views, the number of logs, or sharing with a partner behind the paywall.
- Never require an account, email, or third-party server, and never send child data off the device except through the user's own iCloud.
- Never make the user pick between separate "baby" and "home" modes. Use one Home tab and one timeline.
- Never send notification spam. Send at most 1 digest per day plus reminders the user opted into.
- Never turn the mental-load score into a leaderboard or blame tool.

## (c) Don't-copy list
- Cozi: a 30-day free calendar window, month view behind the paywall, ads inside lists, read-only external calendar feeds, a confusing family-plan purchase.
- Glow Baby: charging extra (a Family Plan, about $90/yr) to share with a partner.
- Huckleberry: one shared login for all caregivers, rigid schedules that cause stress ("It became a chore and a stressor"), a $120/yr AI tier.
- Nighp Baby Tracker: ads in the free tier, a dated and dense UI.
- TimeTree: disruptive ads, weak iPad support.
- FamilyWall: a kitchen-sink feature list (locator, budget, messaging, gallery) that adds clutter, and App Store prices higher than web prices.
- Skylight and Hearth: needing hardware plus a subscription before the product is useful.
- Ohai and Cozi Max: cloud email scanning, and per-seat pricing ($9.99–$29.99/mo).
- Maple, Milo, and OurHome: shutting down without a good export path. BrightDoor must always ship export.

## (d) Top 10 changes ranked by impact (each with a SwiftUI hint)
1. **Free-forever core plus a clear Premium boundary.** Hint: a single `Entitlements` enum with StoreKit 2 `Product.SubscriptionInfo`. Gate only forecasts, recaps, PDF, AI plan, and themes. Add a unit test asserting that logging, lists, calendar range, and month view are never gated.
2. **Partner invite through CloudKit sharing (no account).** Hint: `CKShare` plus `UICloudSharingController` wrapped in `UIViewControllerRepresentable`. Store `addedBy` with each record, using the CKUserIdentity name.
3. **Interactive widgets and a Live Activity for 1-tap logging.** Hint: `AppIntent`s (`LogFeedIntent`, `LogDiaperIntent`, `AddGroceryIntent`) reused across interactive widgets, Live Activity buttons, Siri, and Shortcuts.
4. **Parent handoff card.** Hint: a `HandoffSummary` built from the last N hours of logs plus open to-dos, shown as a sheet and a pushable Live Activity. On-device Foundation Models writes a 3-line summary, with a templated fallback.
5. **A unified "Today" timeline on Home** (baby events, chores, events, groceries due). Hint: one `TimelineItem` protocol with a merged `@Query` (SwiftData) sorted by date. Progressive disclosure through `DisclosureGroup`.
6. **The "Tonight" auto-plan with fair chore balancing.** Hint: a greedy assignment that weights each parent's 7-day completed load plus calendar busyness (EventKit). Show it as an editable list. The user confirms before Reminders are written.
7. **A gentle mental-load balance view.** Hint: compute a ratio of tasks noticed, planned, and done per parent. Show it with a neutral Swift Charts bar and no scores or ranks. Keep it private by default.
8. **Pediatrician PDF and data export** (Premium for the PDF; CSV export is always free). Hint: `ImageRenderer` of a SwiftUI report view to PDF, plus `ShareLink`. CSV through `Transferable`.
9. **Calm onboarding in under 60 seconds.** Hint: 3 screens (household name, baby birthdate, invite partner) with the option to skip. Request permissions (Reminders, Calendar, Notifications) just in time, at first use rather than up front.
10. **Store mode and pantry without clutter.** Hint: aisle grouping through an on-device classifier or keyword map. Store mode as a full-screen `List` with large swipe-to-check, `.sensoryFeedback`, and screen-awake via `UIApplication.isIdleTimerDisabled`.

## Naming risk
getfamwise.com is an existing "BrightDoor" family digital-safety and screen-time content site in an adjacent space. That creates trademark, SEO, and App Store confusion risk. Do a USPTO and App Store name search before launch, and consider a distinct suffix (for example "BrightDoor Home") or a rename. (Whether a registered trademark exists is unverified.)
