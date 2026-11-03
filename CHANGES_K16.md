# Lock Screen widgets not updating in real time — fix summary

## Root causes

1. **Huckleberry kid's widgets never had Huckleberry data.** `JackNativeLogStore.refreshWidgetSnapshots()`
   only ever read `NativeLogEntry` (BrightDoor's own native log) to build each kid's snapshot. The Kids
   tab's "`<Name>` now" card (`HearthNowCard`) shows the Huckleberry kid's feed/diaper/sleep from
   `JackStore.feedEvents`/`diaperEvents` (Huckleberry merged with native), but the widget snapshot builder
   had no way to see that merged data — so a family tracking entirely through Huckleberry (not BrightDoor's
   own quick-log buttons) saw an empty/stale widget no matter how recently they fed or changed the baby.
2. **A partner's CloudKit sync never touched the widget.** `FamilySyncStore.$records` updates (from
   `fetchAll()`, which `ReminderStore.refresh()` already calls every foreground) only refreshed
   `JackNativeLogStore.entries`. Nothing downstream of that ever called `refreshWidgetSnapshots()` or
   reloaded a timeline, so a feed Jordyn logged on her phone wouldn't reach Ben's Lock Screen widget until
   some unrelated code path happened to call it (e.g. he logged something himself). There's also no silent
   push: the app has no `aps-environment` entitlement, so a background sync landing while the app is
   suspended never wakes it at all today.
3. **Widget-queued logs reloaded once per item during a drain.** `drainPendingWidgetLogs()` called the
   same `save(_:)` used by the app UI once per queued log, and `save(_:)` did a full
   `WidgetCenter.reloadAllTimelines()` every time — so a sleep started and stopped from the widget while
   the app wasn't running (both queued, drained together on next launch) reloaded every widget twice in a
   row instead of once.
4. **Single-entry timelines with a 15-minute `.after` policy.** Not wrong on its own (the "time since"
   text ticks on its own via `Text(_:style:)`), but it meant a missed reload call had no fallback: once
   WidgetKit evaluates one entry and waits for the next `.after` date, there's nothing in between re-polling
   the app-group snapshot.

Items 5–7 from the brief (going to background, each widget reading its configured kid with a fallback,
`.relative`/`.timer` for every "time since") were already correct and needed no changes — see "Already
correct, verified" below.

## Changes

### Data correctness
- **`JackNativeLogStore.swift`** — added `huckleberryFeedDiaperProvider`, a closure `AppGraph` wires to
  return `(jack.feedEvents, jack.diaperEvents)` when the kid being snapshotted is the Huckleberry kid and
  `jack.isSignedIn`. `refreshWidgetSnapshots()` now prefers that merged data over native-only entries,
  mirroring `HearthNowCard.usesHuckleberryData`'s exact split. `feedAmountText` now takes a `JackFeedEvent`
  instead of a `NativeLogEntry` so both the native and Huckleberry-merged paths share one code path.
- **`JackStore.swift`** — added `onDataChanged: (() -> Void)?`, called at the end of every `apply()`
  (covers `refresh()`, the live Firebase listener, and `recomputeFromCache()`) and once more from
  `signOut()` (so the Huckleberry kid's widget correctly falls back to native-only the moment Huckleberry
  is disconnected).
- **`ErdahlFamilyHubApp.swift`** (`AppGraph.init`) — wires `jack.onDataChanged` to
  `nativeLog.scheduleWidgetSnapshotRefresh()` and `nativeLog.huckleberryFeedDiaperProvider` to pull from
  `jack`, right next to the existing `jack.native*Provider` wiring that already goes the other direction.

### CloudKit / remote sync staleness
- **`JackNativeLogStore.swift`** — the `familySync.$records` Combine sink now also calls the new
  `scheduleWidgetSnapshotRefresh()` (debounced ~300ms) on every change, not just `entries`. This is what
  actually closes the gap for a partner's sync: `fetchAll()` → `records` changes → debounced
  `refreshWidgetSnapshots()` + reload, with no dependency on some other code path happening to call it.
- **Background wake, no new capability** — `TaskNotificationScheduler` already registers a
  `BGAppRefreshTask` (Info.plist already has `UIBackgroundModes: fetch` and
  `BGTaskSchedulerPermittedIdentifiers`, no entitlement change needed). `handleBackgroundRefresh` now also
  drains pending widget logs and calls `refreshWidgetSnapshots()` after `reminders.refresh()` (which
  already triggers `familySync.fetchAll()`), so a background wake catches up the widget even without push.
- **True silent push still needs a capability Ben must add** — CloudKit silent push requires the Push
  Notifications capability (adds `com.apple.developer.aps-environment` to the app's entitlements) plus
  `remote-notification` in `UIBackgroundModes`, neither of which this change touches (entitlements/Info.plist
  capability edits were out of scope here). With that capability, `FamilyCloud` would need a `CKSubscription`
  on the family zone and `FamilyCloudAppDelegate` would need
  `application(_:didReceiveRemoteNotification:fetchCompletionHandler:)` to call `fetchAll()` +
  `refreshWidgetSnapshots()`. Until then, the `BGAppRefreshTask` above and the widget's own 15-minute
  timeline re-poll (see below) are the fallback.

### Reload-budget cleanup
- **`Shared/BrightDoorWidgetShared.swift`** — added `BrightDoorWidgetKind` (one source of truth for every
  widget kind string) and `BrightDoorWidgetReload` (`reload(_:)` for `reloadTimelines(ofKind:)`, `reloadAll()`
  for `reloadAllTimelines()`). `LogFeedIntent`, `LogDiaperIntent`, and `StartStopSleepIntent` now reload only
  the 3 kinds their own action actually affects (Status + their own kind + Quick Log) instead of every
  widget kind. `JackNativeLogStore.refreshWidgetSnapshots()` still calls `reloadAll()` since it genuinely
  rewrites every kid's every field.
- **`JackNativeLogStore.drainPendingWidgetLogs()`** — split `save(_:)` into `persist(_:)` (the CloudKit
  write) and `applyLiveActivity(for:)` (Live Activity start/end), so the drain loop persists every queued
  entry and applies Live Activity transitions per entry, but calls `refreshWidgetSnapshots()` exactly once
  after the loop instead of once per queued item.
- **`refreshWidgetSnapshots()`** now cancels any pending debounced refresh when it runs immediately, so an
  explicit call (save/delete/scenePhase/background task) never gets followed by a redundant debounced one.

### Lock Screen timeline resilience
- **`BrightDoorStatusWidget.swift` / `BrightDoorActionWidgets.swift`** — `timeline(for:)` now returns 17
  entries 15 minutes apart (`BrightDoorTimelineSchedule.entryDates()`, ~4 hours), all carrying the same
  snapshot, with `.after` set to the last entry's date instead of one entry 15 minutes out. The displayed
  "time since" text still ticks on its own via `Text(_:style:)`; this is a safety net so WidgetKit keeps
  re-polling the app-group snapshot every 15 minutes on its own even if an explicit reload was missed.

### App lifecycle
- **`RootTabView.swift`** — `scenePhase` handling is now a `switch`: `.active` keeps its existing
  drain+refresh+resync; added a `.background` case that drains and refreshes one more time right before
  the app suspends, so the widget has the freshest possible app-group snapshot heading into however long
  until its next 15-minute self-poll or the next foreground.

## Already correct, verified (no change needed)
- Every app-UI add/edit/delete (`FeedLogSection`, `DiaperLogSection`, `SleepLogSection`, `HearthNowCard`)
  goes through `JackNativeLogStore.save`/`delete`, which already refreshed snapshots — confirmed no bypass
  path exists.
- Widget `AppIntent`s (`LogFeedIntent`, `LogDiaperIntent`, `StartStopSleepIntent`) and the sleep Live
  Activity's Stop button all funnel through the same intents, which write the snapshot directly (for
  instant feedback before the app even runs) and queue into `BrightDoorPendingLogStore` for the app to
  persist later.
- `BrightDoorWidgetStore.read(childID:)`'s fallback chain (configured child → app's selected kid →
  any snapshot) already covers "sensible fallback" for every widget.
- Every "time since" display already uses `Text(_:style: .relative)` or `.timer` — no precomputed
  "X min ago" strings found anywhere in `BrightDoorWidgets`.

## Capability Ben needs to enable for true silent push (not done here)
To get CloudKit sync pushing to the widget the instant the other parent logs something (rather than on
the next foreground, 15-minute timeline poll, or background task wake):
1. Xcode → target **ErdahlFamilyHub** → Signing & Capabilities → add **Push Notifications** (adds
   `aps-environment` to `ErdahlFamilyHub.entitlements`).
2. Add **Background Modes → Remote notifications** (adds `remote-notification` to `UIBackgroundModes` in
   `Info.plist`, alongside the existing `fetch`).
3. Code work (not included in this change, since it needs the capability first): a `CKSubscription` on
   `FamilyCloud`'s private zone, and `application(_:didReceiveRemoteNotification:fetchCompletionHandler:)`
   in `FamilyCloudAppDelegate` calling `familySync.fetchAll()` then `jackNativeLog.refreshWidgetSnapshots()`.

## Test checklist
- [ ] Sign in to Huckleberry as the Huckleberry kid's account, log a feed/diaper in Huckleberry itself
      (not BrightDoor's quick-log). Within a minute (the live Firebase listener), the Status/Feed/Diaper
      Lock Screen widgets for that kid show the new feed/diaper — previously they'd stay on whatever was
      last logged natively, or empty.
- [ ] Turn off Settings → Integrations → Huckleberry import, confirm the widget falls back to native-only
      data for that kid (not stale Huckleberry data).
- [ ] With two devices signed into the same family: log a feed on device A, background the app on device
      B without opening it, then foreground device B — its widget updates (via the `.active` scenePhase
      path, unchanged from before).
- [ ] Same two-device setup, but put device B in the background for a while without foregrounding it —
      confirm a `BGAppRefreshTask` wake (force one in Xcode via Debug → Simulate Background App Refresh
      while attached to the backgrounded process) also updates the widget.
- [ ] Add a Lock Screen Sleep widget, tap Start, then Stop before ever opening the app (both actions
      queue). Open the app once: Kids tab shows exactly one sleep entry with the right start/end, not two
      or an orphaned one, and the widget reloaded once (watch for a single visible flicker, not two).
- [ ] Log a feed from the Home Screen Quick Log widget: Status, Feed, and Quick Log widgets update;
      Sleep and Diaper widgets are untouched (their timelines weren't reloaded — can verify via a
      breakpoint/log on `BrightDoorWidgetReload.reload`).
- [ ] Add/edit/delete a feed, diaper, and sleep entry from each of `FeedLogSection`/`DiaperLogSection`/
      `SleepLogSection` and `HearthNowCard`'s quick actions — widget reflects each change.
- [ ] Start a sleep from the app, confirm the Lock Screen Sleep widget's timer and the Live Activity both
      show the same running timer; end it from the Live Activity's Stop button, confirm the widget clears.
- [ ] Leave a Lock Screen widget untouched for 4+ hours with the app never foregrounded — confirm it still
      shows a sensible (if not perfectly live) state rather than visibly frozen/wrong, and doesn't crash
      or blank out once its 17-entry timeline runs out.
- [ ] Multi-kid family, second kid not the Huckleberry owner: confirm their widget only ever reflects
      BrightDoor's native log for them, never the Huckleberry kid's data.
- [ ] Run `python3 scripts/validate_pbxproj.py` — should report OK (no files added, no change expected,
      confirmed passing).
