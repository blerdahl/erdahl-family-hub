# K14: Invitees skip setup, merge-on-join, Leave Family, crash audit

## 1. Invitees never see onboarding

- `FamilyCloudAppDelegate.application(_:userDidAcceptCloudKitShareWith:)` now accepts the
  share (`FamilyCloud.acceptShare`) and immediately calls
  `FamilyProfileStore.handleShareAccepted(settings:)`, which the App now wires up via two new
  static hooks (`sharedFamilyProfile`, `sharedSettings`) set from `ErdahlFamilyHubApp.init()`.
- `FamilyProfileStore.prepareForLaunch` now checks `familyCloud.isParticipant` before deciding
  `needsOnboarding`: if this device already accepted an invite in a prior session but never
  finished syncing (killed mid-join, first fetch failed), it re-joins instead of treating the
  launch like a fresh install.
- New `isJoiningFamily` flag drives a Hearth-styled `LoadingState(title: "Joining your family…")`
  screen in `RootView`'s `fullScreenCover`, shown in place of (never underneath) `OnboardingView`
  while the shared profile is being pulled down. `joinSharedFamily` races the fetch against a
  12s timeout (`fetchSharedProfileWithTimeout`, `withTaskGroup`) and falls back to onboarding if
  the device still has no profile once it expires.
- The join fetch now calls `FamilySyncStore.fetchAll()` (not just a single-key fetch) so every
  shared record — growth, vaccines, teeth, memories, native log, not just `FamilyProfile` — is
  already warm in the local cache by the time Home and the Kids tab render.

## 2. Merge-on-join: owner's data always wins

- `FamilyProfileStore.adopt(sharedProfile:foldingLocal:settings:)` sets `profile` directly to the
  owner's shared `FamilyProfile` (kids, adults, `huckleberryKidID`) and discards this device's own
  onboarding-only profile if it had finished onboarding locally before the invite arrived. It never
  goes through `save()`, so a joiner's local profile can never be written back over the owner's data.
- "Who am I" is auto-resolved: the joiner's own onboarding name (its first local adult) is matched
  case-insensitively/trimmed against the shared adults (`[FamilyAdultProfile].named(_:)`, already
  used elsewhere for legacy-name resolution) and sets `householdPerson` to that match. No match
  leaves `householdPerson` unset, so the existing "Who uses this phone?" prompt on Home asks instead
  — no new UI needed for the "pick which adult you are" fallback.

## 3. Settings > Sharing: Leave Family

- `FamilyCloud.leaveFamily()` (new): for a participant, deletes this device's own copy of the
  zone-wide share record from the shared database (CloudKit's documented way to leave a share
  solo); for the owner, deletes the zone-wide share record from their private database, revoking
  every participant's access at once. Either way the zone and its records are left alone — unlike
  `deleteFamilyData()` ("Delete all my data"), which also wipes the zone itself.
- `FamilyProfileStore.resetAfterLeavingFamily()` (new): drops the cached profile and selected kid,
  flips `needsOnboarding = true`.
- `SettingsSharingView` gained a destructive "Leave Family" row with role-specific confirmation
  copy (participant: "you'll stop seeing this family's data… the family's data isn't deleted" vs.
  owner: "stops sharing with everyone you've invited… this phone's family data is cleared… can't
  be undone"). On confirm: `familyCloud.leaveFamily()`, then (on success) clears
  `FamilySyncStore`/`MilestonePhotoStore` local caches, clears `householdPerson`, and calls
  `resetAfterLeavingFamily()`. CloudKit failures surface in an alert instead of resetting local
  state, so a device never looks "left" while the owner's share is still intact server-side.

## Crash audit

**Root cause of the reported crash** (fresh install → finish onboarding → tap Done → crash once,
reopen worked): `RootView`'s `.fullScreenCover` that presents `OnboardingView` was declared
*after* the `.environment(...)` modifier chain in `ErdahlFamilyHubApp.swift`. A `fullScreenCover`'s
presented content only inherits environment values attached *above* it in the modifier chain (SwiftUI
wraps outward, so later modifiers wrap — and therefore also feed into — the cover). With the cover
below `.environment`, `OnboardingView`'s `@Environment(FamilyProfileStore.self)` (and the other
stores it reads) had nothing to resolve once the cover's content tried to read them, which traps.
Reopening worked because by then `needsOnboarding` was already `false`, so the cover never
presented and the broken path was never hit again. **This was fixed in a prior commit on this
branch** (`4709483`, "Fix launch crash on fresh installs: onboarding cover now inherits app
environment") by moving the `.fullScreenCover` above the `.environment` chain — already in place
before this session; see the comment at `ErdahlFamilyHubApp.swift:146-147`.

**Additional defensive fix in this change** (`FamilyProfileStore.swift`, `finishOnboarding`):
previously flipped `needsOnboarding = false` *before* `await save(profile)` returned. `save` sets
`self.profile` synchronously before its own `await`, so in practice the window was effectively
zero, but reordering removes any chance that a future refactor of `save` (e.g. adding a real
suspension point before `self.profile = profile`) could let `RootTabView`/`HomeView`'s first
render see `needsOnboarding == false` with `profile == nil`. Now `finishOnboarding` saves first,
then flips `needsOnboarding`.

**Swept and found already-defensive** (no changes needed): `FamilyProfileStore.selectedKid`
(guards `!kids.isEmpty` before `kids[0]`), `HomeView`, `RootTabView`, `HearthNowCard`,
`TonightPlanCard`, `MentalLoadBalanceCard`, `HandoffView`, `JackView` and siblings, widget reload
(`JackNativeLogStore.refreshWidgetSnapshots`/`drainPendingWidgetLogs`, both guard empty
arrays/collections before iterating), `LiveActivityManager`, `WeatherStore`, `JackHealthStore`,
and the `HomeSnapshotCache`/`JackLastFeed` UserDefaults JSON decoders (all use `try?` and optional
chaining, never force-unwrap). No `kids[0]`/`adults[0]`/`.first!`/`try!`/`as!` on family data
outside the one already-guarded spot. Nothing mutates `@Observable`/`@Published` state during a
view's `body` evaluation (all mutations happen in `.task`/`Task {}`/button actions).

## Risks

- `FamilyCloud.leaveFamily()` is untestable without a real second iCloud account and a live share,
  same constraint as the existing invite/accept flow — verified by careful reading against
  `createOrFetchShare`/`acceptShare`/`deleteFamilyData`'s existing patterns, not by running it.
- The 12s join timeout is a guess; a very slow network could still show "Joining your family…"
  for a while before falling back to onboarding (it does fall back, not hang forever).
- "Leave Family" clears `householdPerson` and the synced local caches but intentionally leaves
  Wi-Fi, appearance, notification, and Contacts-based "Family circle" settings untouched — those
  are treated as per-phone preferences, not family data, consistent with this app's existing
  "Who uses this phone, appearance, and Wi-Fi stay on this phone" messaging elsewhere in Settings.
