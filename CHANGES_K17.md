# Ask "do-everything" upgrade — plain-English summary

Ask (the sparkles button) now does three new things on top of the existing
chat/cards redesign:

1. **A quick-log bar that's always there.** Opening Ask now shows a
   Feed / Diaper / Sleep row right at the top — no question needed, no card
   to tap into first. It writes to the same place every other logging
   button in the app does, so it shows up instantly in the Kids tab, the
   Lock Screen widgets, and the sleep Live Activity.
2. **Chat that can actually do things, not just answer.** "Log a feed",
   "start sleep", "add milk to groceries", "remind me to pump at 3", "add
   pediatrician Thursday 10am" all now *do* the thing, with a short
   confirmation, an Undo when one's possible, and an "Open <tab>" button to
   go look at it.
3. **A few more Hearth touches** — a cream, pill-shaped composer with a
   terracotta send button, a friendlier empty state, and a terracotta Undo
   button on the little "Logged a feed — Undo" banner that was already
   blue/system-tinted everywhere it appears.

Everything is still on-device and private: no new network calls, no new
third-party services, no CloudKit schema or entitlement changes.

## Part A — the quick-log bar

New file: `ErdahlFamilyHub/Views/Ask/AskQuickLogBar.swift`. Sits between
Ask's nav title and the chat transcript, so it's visible before you've
asked anything and still visible while scrolled through a long
conversation.

- **Feed** — tap opens the same compact amount sheet ("Quick Feed Amount")
  the Home tab's "<Name> now" card uses; long-press opens the full feed
  editor (bottle/breast/solids). **Diaper** — a menu for Wet/Dirty/Both logs
  instantly, with a chevron for the full editor. **Sleep** — one tap
  starts/stops a running sleep; long-press opens the manual editor.
- **Kid switcher** — only shown when the family has more than one kid.
  Defaults to (and switching changes) `FamilyProfileStore.selectedKid`, the
  same "currently selected kid" every other part of the app uses, so a log
  from this bar always lands on the kid everything else is currently
  showing.
- **Writes through `JackNativeLogStore.save`/`.delete`** — the exact path
  `FeedLogSection`/`DiaperLogSection`/`SleepLogSection` (Kids tab) and
  `HearthNowCard`'s quick actions (Home tab) already use. That store
  refreshes the widget snapshot and the sleep Live Activity on every
  save/delete on its own, so nothing extra had to be wired up here for
  widgets to pick up a log made from Ask.
- **Confirmation + Undo** — a brief "Logged a feed/diaper/Started sleep —
  Undo" banner, same pattern and 5-second auto-dismiss as `HearthNowCard`'s
  quick actions (`QuickLogUndo`/`QuickLogUndoBar`, shared, unchanged).
- **No pump button.** The app has no native pump data model — pumps only
  exist as Huckleberry-sourced read data (`JackPumpEvent`), never written
  from BrightDoor itself. Rather than invent one, the bar only covers
  Feed/Diaper/Sleep, matching the brief's "only if already modeled" rule.
  A chat reminder ("remind me to pump at 3") still works as a reminder,
  just not as a structured pump log.

## Part B — chat that does things

### New deterministic commands (`AskCommandParser.swift`)
Added `AskCommand` cases `logFeed`, `logDiaper`, `startSleep`, `stopSleep`,
`addReminder`, `addEvent`, each with simple prefix-based phrase matching
(`"log a feed"`, `"log a diaper"`, `"start sleep"`/`"stop sleep"`, `"remind
me to ..."`, `"add event ..."`/`"schedule ..."`), plus a fallback: a bare
`"add <title> <day/time>"` is read as a calendar event (not a grocery item)
whenever the phrase actually contains a specific clock time, so "add
pediatrician Thursday 10am" doesn't get swallowed by the grocery-add
pattern the way "add milk" correctly still does.

### New date/time parsing (`AskDateParser.swift`, new file)
Uses `NSDataDetector` (on-device, no network) to find a date/time phrase
inside free text ("tomorrow at 3pm", "Thursday 10am") and split it from the
rest of the sentence. Shared by the deterministic parser's reminder/event
commands and the on-device model's `add_reminder`/`add_event` tools, so a
date phrase resolves the same way on both paths. This is a best-effort
heuristic, not a full NL date grammar — see Limitations below.

### New `AskToolHost` methods (`AskActions.swift`)
`logFeed`, `logDiaper` (+ a `kindText:` overload for the model tool's free-
text kind), `startSleep`, `stopSleep`, `addReminder`, `addEvent` — each
resolves which kid by name (falling back to the selected kid), writes
through the same stores the rest of the app uses
(`JackNativeLogStore`/`ReminderStore`/`CalendarStore`), and sets a new
`lastActionResult` (see below) before returning its confirmation sentence.

### On-device tools (`AskModel.swift`)
Added matching `Tool`s — `log_feed`, `log_diaper`, `start_sleep`,
`stop_sleep`, `add_reminder`, `add_event` — registered alongside the
existing ones so Apple Intelligence can call them directly instead of just
describing what to do. The session's instructions now explicitly say to
use a tool for these and do them right away.

### Undo / "Open <tab>" for every mutating action
New `AskActionResult` (in `AskActions.swift`): an optional `undo` closure
and an optional `openTab`. `AskToolHost` now has `lastActionResult`,
set by any mutating method and read once, right after a reply finishes, by
`AskView` — this works identically whether the reply came from the
deterministic parser or an on-device tool call, since both write through
the same shared `AskToolHost.current`.

- `AskMessage` gained `actionResult`/`actionUndone`. `AskView` reads
  `host.consumeLastActionResult()` right after every reply (alongside the
  existing card-topic detection) and renders a new `AskActionResultRow`
  (new file, `Views/Ask/AskActionResultView.swift`) under the bubble.
- The row shows "Undo" when the action supports it, and "Open <tab>" only
  when the message has **no** answer card — a feed/diaper/grocery/to-do
  reply already gets its own "Open <tab>" button from the existing card
  (`AskQuickActionsView`), so this avoids showing two.
- Tapping Undo runs the stored closure, marks the message undone (so a
  second tap can't double-delete), and rebuilds the message's card (if it
  had one) from the now-reverted data, so a stale "2 feeds today" doesn't
  linger after undoing back to 1.
- **Wired onto the pre-existing `add_grocery`/`add_task` actions too** —
  these previously had no Undo/Open control. `ReminderStore.addGroceries`
  now returns the created items' ids (`GroceryAddResult.addedIDs`, new
  field, default `[]` so nothing else calling it had to change), and
  `ReminderStore.saveTodo`/`CalendarStore.save` now return the saved
  item's id (both `@discardableResult`, so none of their other callers —
  `HomeView`, `TodosView` ×2, `ScheduleView` — needed updating).

### Suggestion chips (`AskCardBuilder.swift`)
`AskSuggestions.starters`/`.followUps` now mix action phrases in with
question phrases — "Log a feed", "Start sleep", "Add milk to groceries",
"Remind me to pump at 3", "Add pediatrician Thursday 10am" — per the brief.

## Part C — visual polish

- Composer: pill-shaped cream text field, filled terracotta circular send
  button (was a plain `.ultraThinMaterial` bar with a hierarchical system
  icon).
- Empty state: added a one-line subtitle under the "Ask" headline pointing
  at the new quick-log bar, so first-time users notice it.
- `QuickLogUndoBar`'s "Undo" button (shared by `HearthNowCard`, the Kids
  tab's "Right now" cards, and the new `AskQuickLogBar`) is now tinted
  terracotta instead of the default system blue.
- `AskPillButtonStyle` (the small outlined chip style `AskQuickActionsView`
  already used for "Log a Feed"/"Open Kids Tab" etc.) is reused, unchanged
  visually, by the new `AskActionResultRow` — terracotta for Undo, sage for
  "Open <tab>".
- No changes to `NavigationStack`/`HubBackground()`, the paywall sheet, or
  the free-Ask-count footer.

## Files touched

New:
- `ErdahlFamilyHub/Views/Ask/AskQuickLogBar.swift`
- `ErdahlFamilyHub/Views/Ask/AskActionResultView.swift`
- `ErdahlFamilyHub/Services/AskDateParser.swift`

Changed:
- `ErdahlFamilyHub/Views/Ask/AskView.swift` — quick-log bar, action-result
  row, composer/empty-state restyle.
- `ErdahlFamilyHub/Services/AskCommandParser.swift` — new commands.
- `ErdahlFamilyHub/Services/AskActions.swift` — `AskActionResult`,
  `lastActionResult`, new mutating methods, Undo wired onto
  grocery/task adds.
- `ErdahlFamilyHub/Services/AskModel.swift` — new on-device tools.
- `ErdahlFamilyHub/Services/AskCardBuilder.swift` — chip phrases.
- `ErdahlFamilyHub/Views/Ask/AskAnswerCardViews.swift` — `AskPillButtonStyle`
  made non-private so the new action-result row can reuse it.
- `ErdahlFamilyHub/Services/ReminderStore.swift` — `addGroceries` returns
  added ids; `saveTodo` returns the saved id (`@discardableResult`).
- `ErdahlFamilyHub/Services/CalendarStore.swift` — `save(_:)` returns the
  saved event id (`@discardableResult`).
- `ErdahlFamilyHub/Services/IngredientParser.swift` — `GroceryAddResult`
  gained `addedIDs`.
- `ErdahlFamilyHub/Design/HubTheme.swift` — `QuickLogUndoBar`'s Undo button
  tinted terracotta.
- `ErdahlFamilyHub.xcodeproj/project.pbxproj` — registered the 3 new files
  in the app target; validated with `scripts/validate_pbxproj.py` (passes).

The widget extension (`BrightDoorWidgets`) was not touched — Ask's new
writes go through the same `JackNativeLogStore` the widgets already read
from, so no shared-code change was needed there.

## Limitations

- **Deterministic fallback date parsing is heuristic.** `AskDateParser`
  uses `NSDataDetector`, which is good at "tomorrow at 3pm" or "Thursday
  10am" but can miss a bare "at 3" with no am/pm. When that happens, the
  reminder/event still gets created — a reminder falls back to no due date
  (just the title "pump at 3"), and an ambiguous event phrase simply won't
  match the event pattern at all. The on-device model path (when Apple
  Intelligence is on) is more robust here since the model itself can
  normalize "3" before the tool ever runs `NSDataDetector` on a cleaner
  string.
- **Phrase matching is prefix-based, not fuzzy.** "Start sleep for Jack"
  works; "please start Jack's sleep" won't be recognized by the fallback
  parser (it will fall through to "I don't understand" rather than acting).
  This only affects devices without Apple Intelligence — the on-device
  model path doesn't have this limitation.
- **In-chat Undo doesn't auto-expire.** Unlike the quick-log bar's banner
  (5-second auto-dismiss, matching `HearthNowCard`), a message's Undo
  button stays available for as long as the message is on screen. This
  was a deliberate choice — a chat bubble is a persistent record, not a
  transient toast, so there's no reason to time it out; tapping it twice is
  prevented instead (button is replaced by "Undone").
- **Grocery/task/reminder Undo deletes by id**, so it's a real delete
  (`ReminderStore.delete`), not a soft toggle — consistent with how the
  rest of the app treats "undo" for these.

## Ben's TestFlight checklist

- [ ] Open Ask: see the Feed/Diaper/Sleep bar right under the title, above
      the chat, even with zero messages sent.
- [ ] Tap Feed on the bar → amount sheet → Log. Confirmation banner with
      Undo appears; tap Undo within 5s and the entry disappears from the
      Kids tab. Do it again and let the banner time out — entry stays.
- [ ] Tap Diaper's menu (Wet/Dirty/Both) → logs instantly with no sheet;
      the chevron next to it opens the full diaper editor.
- [ ] Tap Sleep → starts a running sleep (bar's button flips to "Wake");
      tap again → ends it. Long-press either for the manual sheet.
- [ ] With two kids on the family, the bar shows a kid switcher; switching
      kid there also updates the Kids tab's selected kid (same global
      selection).
- [ ] Type "log a feed" (no amount) → confirmation, Undo, and (since "feed"
      triggers the existing Feeds card) a Feeds card with an "Open Kids
      Tab" button.
- [ ] Type "start sleep" then "stop sleep" → each gets its own confirmation
      + Undo.
- [ ] Type "add milk to groceries" → confirmation; a Groceries card appears
      with the new item and an Open Groceries button; Undo removes it.
- [ ] Type "remind me to pump at 3" → confirmation naming a time (or, if
      Apple Intelligence can't resolve "3", a reminder titled "pump at 3"
      with no due date — either way, check it shows up in the To-Dos tab);
      tap "Open To-Dos" from the row under the reply.
- [ ] Type "add pediatrician Thursday 10am" → confirmation naming the
      resolved date/time; check the event lands on the Schedule tab at the
      right time; tap Undo and confirm it's removed from the calendar.
- [ ] Ask a plain question ("when did {kid} last eat?") — unchanged
      behavior: text + Feeds card, no Undo/Open row (not a mutation).
- [ ] Check the empty-state subtitle and the new pill-shaped composer with
      the terracotta send button look right in both Light and Dark mode.
- [ ] With Apple Intelligence off (or an older OS), repeat the "log a
      feed"/"start sleep"/"add milk"/"remind me"/"add pediatrician..."
      checks above — the deterministic parser should handle all of them
      the same way.
- [ ] Run `python3 scripts/validate_pbxproj.py` — should report OK (already
      confirmed passing here).
