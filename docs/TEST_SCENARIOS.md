# BrightDoor Automated Test Scenarios

This document catalogs the scenario-level tests added in `ErdahlFamilyHubTests/` alongside the bugs they surfaced and fixed.

## Scenario Suites Added

1. **`ScenarioOnboardingHomeTodosTests.swift`**
   - **Fresh-install onboarding & family profile**: fresh `FamilyProfileStore` (`needsOnboarding == true` -> `finishOnboarding`), prior-data install auto-seed (`seededForExistingInstall`), 0 / 1 / multi-kid profiles, Unicode names, expected baby round-trip, and verification that current list defaults and seeded profiles contain no hardcoded family names.
   - **Home Today & Groceries & Home summary**: `TodayTimelineItem` chronological sorting, `isEarlier(now:)`, `isAllDayLike`, `ReminderStore.todos` isolation from groceries/pantry/milestones/custom lists, and `HomeGrocerySummary` across 0–500 items and negative `previewLimit`.
   - **To-dos, custom lists, & Reminders mapping**: `ReminderItem.isOverdue(at:calendar:)` and `isDueToday(at:calendar:)` across timed vs. date-only items, local midnight rollovers, DST transition days, and 4 time zones (`America/Chicago`, `UTC`, `Asia/Tokyo`, `Pacific/Auckland`); `ReminderStore` CRUD for House, Tasks, custom lists (rename, tombstone on delete, isolation from `todos`), built-in list rename/hide/reappear, `HouseholdCustomListPlanner.reservedNames`, and 1,000-item batch stress.

2. **`ScenarioGroceriesScheduleKidsTests.swift`**
   - **Groceries & Pantry summaries at scale**: `GroceryTripSummary` (all 10 aisles summing to 1.0) and `PantryGlanceSummary` up to 1,000 items.
   - **Trip details & Pantry restock**: `GroceryTripDetail` store route ordering & progress, `For:` meal grouping (case-insensitive, checked excluded, unmatched last), baby/household essentials callout, pantry low-stock deduplication against quantity-prefixed grocery items, 6-week history across year boundaries, `mostBought(since:)`, `weekDeltaCaption`, `GroceryPurchaseHistory` 500-record cap, `GroceryPurchaseHistorySeeder`, and `PantryRestockBook` ranking (expired > expiring > low).
   - **Schedule week strip & calendar merge**: `WeekCalendar` across all 52 weeks of 2026, leap day (`2024-02-29`), Sunday vs. Monday `firstWeekday`, multiple time zones; `ScheduleWeekSummary.nextUpText` across all states; `ScheduleEventMerger` & `ScheduleCalendarPolicy` matrix.
   - **Kids logging & feed-interval sanity**: `JackNativeLogStore` bottle oz/mL conversion, <60s nursing exclusion from tally, solids exclusion from milk tally, optional diaper details (`stoolColor` pediatrician flags, `consistency`, amounts, `hasRash`, `compactDetailsText`) and one-tap quick-log backward-compatible JSON decoding, active sleep start/stop/undo, overnight midnight-crossing sleep (`JackSleepPatternData`), `BreastManualEntry`, `WHOGrowthStandards`, multi-kid isolation, `JackSummary`/`JackDashboardData`, and `AskFeedStats` gap filtering across realistic feeding schedules.

3. **`ScenarioAskEntitlementsTimeTests.swift`**
   - **Ask instant answers & parser (150+ phrasings)**: `AskInstantAnswers.intent` across `.nextEvent`, `.todos`, `.groceries` (including `"Groceries and household goods"`), `.nextFeed` (including possessives like `"Lucas'"` and `"Zoë's"`), `.lastDiaper`, `.lastSleep`, plus fall-through `nil` verification for future horizons (`"what's next week"`, `"tomorrow"`, `"next month"`, `"what's next for dinner"`). `AskCommandParser` across groceries (including renamed `"Groceries and household goods"` tails), tasks, overdue, pantry, schedules, feed/diaper/sleep logging, curly quotes, whitespace, and punctuation.
   - **End-to-end `AskToolHost` execution & undo**: logging feeds/diapers/sleep, adding groceries with pantry cross-checks, adding tasks/reminders, querying overdue items, and undoing each mutation.
   - **Daily quota, midnight/DST rollover, & Premium lock states**: `AskUsageTracker` with injected clock across 3/day free limit, Premium bypass, midnight rollover while the app remains open, and Spring-Forward/Fall-Back DST transitions; `EntitlementStore` & `Entitlements` truth table for all 12 `Feature` cases, household share, `debugForceFreeTier`, and `freeHistoryCutoff` across leap day, DST, and 4 time zones.
   - **Empty & 2,000-entry stress datasets**: `AskDayTiles`, `JackSummary`, `JackDashboardData`, `JackSleepPatternData`, and `WeeklySummary`.

## Real Bugs Found & Fixed

- **`AskInstantAnswers`**: `"what's next"` / `"anything coming up"` used to run first as a broad substring match, intercepting `"What's next week?"`, `"What's next month?"`, `"What's next tomorrow?"`, `"What's next on the grocery list?"`, and `"What's next for dinner?"` as today's `.nextEvent`. Reordered intent checks, excluded non-today horizon phrases, restricted `"what's next"` to exact or today/schedule/calendar suffixes, and added `"\(name)' next feed"` support.
- **`AskCommandParser`**: `stripGroceryTail` now also strips `"to/on groceries and household goods (list)"` and `"shopping list"` tails so adding items to the renamed list does not keep the list name in the item title.
- **`AskUsageTracker`**: `remaining` and `hasReachedFreeLimit` now check whether the stored day rolled past midnight (`effectiveCountToday`), and `init` accepts an injectable `now` clock for deterministic midnight/DST testing.
- **`ReminderStore.rename(_:to:)`**: now delegates custom-list items to `renameCustomListItem`, matching `setCompleted`, `delete`, and `setAssignee`.
- **`HomeGrocerySummary`**: clamped `max(0, previewLimit)` so a negative limit cannot trap `prefix(_:)`.
- **`ReminderItem` & `FamilySyncStore`**: added clock/calendar-injectable `isOverdue(at:calendar:)` / `isDueToday(at:calendar:)` and optional `cacheURL` on `FamilySyncStore.init` for isolated store testing.
