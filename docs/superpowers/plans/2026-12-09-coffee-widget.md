# Coffee widget (stage 1 of "Coffee's ready") Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A home screen widget that shows the pot while it is on (Brewing or Warming, the dial,
Turns off at) and is quiet otherwise, built from a snapshot the app leaves it.

**Architecture:** The widget never signs in (Supabase refresh tokens are single use: two
processes refreshing can sign the phone out). The app writes a snapshot (session and days) to an
App Group whenever they change and asks WidgetKit to reload; the widget's timeline provider plans
entries from that snapshot alone: the pot that is on now, and the next scheduled pot. Shared code
(models, `Clock`, the dial's arithmetic) moves to `Shared/`, compiled into both targets.

**Tech Stack:** SwiftUI, WidgetKit, Swift Testing, XcodeGen, iOS 27.1.

**Spec:** `docs/superpowers/specs/2026-12-09-coffee-ready-design.md` (Home screen widget), with
Tom's change of 2026-12-09: the widget works from the app's snapshot, not its own fetch ("Ok").

## Global Constraints

- iOS 27.1 minimum; Swift 6; `xcodegen` after every `project.yml` change.
- App Group: `group.net.tomirish.coffee`. Widget bundle id: `net.tomirish.coffee.widgets`.
- Families: `systemSmall` and `systemMedium` (the spec's call).
- Words: "Brewing", "Warming", "Turns off at <time>" (the app's). Quiet: "Next coffee <time>"
  when one is scheduled, else "Coffee", in secondary colour.
- The widget makes no network request and reads no keychain item.
- Public repo: no secrets, no addresses.
- Tests: `xcodebuild test -project Coffee.xcodeproj -scheme Coffee -destination 'platform=iOS Simulator,name=iPhone Duo' -derivedDataPath build -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO`.

## Review Focus

1. A stale snapshot: the pot was turned off from Julie's phone while this app was closed. The
   widget keeps showing it until the snapshot's own Turns off at, then goes quiet; it never shows
   a pot past its Turns off at (Task 2 test `stalePotEndsAtItsUntil`).
2. Signing out: the snapshot is deleted, so the widget shows nothing personal and no stale pot
   (Task 3 test `signOutClearsTheSnapshot`).
3. No snapshot yet (fresh install, never opened): the widget shows "Open Coffee", not a blank
   (Task 2 test `noSnapshotSaysOpenCoffee`).
4. A scheduled pot with no end in the days list: it ends 100 minutes after its start, the
   keeper's default (Task 2 test `scheduledPotWithoutEndRunsOneHundredMinutes`).
5. The widget reload budget: the app asks WidgetKit to reload only when the snapshot changed,
   not on every stream keepalive or identical event (Task 3 test `unchangedSnapshotDoesNotReload`).

---

### Task 1: Shared code and the App Group

**Files:**
- Create: `Shared/Models.swift` (move `Session`, `Day`, `Routine`, `TodayItem` out of `Coffee/API.swift`; `Session` and `Day` become `Codable`)
- Create: `Shared/Clock.swift` (move `Clock` out of `Coffee/Store.swift`)
- Create: `Shared/Dial.swift`
- Modify: `Coffee/ContentView.swift` (`Ring.progress(at:)` calls `Dial.progress`)
- Modify: `project.yml` (sources `[Coffee, Shared]`; `com.apple.security.application-groups: [group.net.tomirish.coffee]` in the app's entitlements)
- Test: `CoffeeTests/DialTests.swift`

**Interfaces:**
- Produces: `enum Dial { static func progress(state: String, start: Double?, until: Double?, at now: Double) -> Double }`,
  the Ring's existing rule unchanged (brewing fills over 360 s from 0.05; warming empties toward until; waiting 1; else 0).
- Produces: `enum Dial { static let brewSeconds: Double = 360 }`.

- [ ] **Step 1: Write the failing tests** in `DialTests.swift`: `brewingFillsOverSixMinutes`
  (start 0, at 180 → 0.5; at 0 → 0.05; at 999 → 1), `warmingEmptiesTowardUntil` (start 0,
  until 1000, at 250 → 0.75), `offIsEmpty` ("off" → 0), `waitingIsFull` → 1.
- [ ] **Step 2: Run the tests:** FAIL, `Dial` not defined.
- [ ] **Step 3: Move the files, add `Dial`, point `Ring` at it, update `project.yml`, `xcodegen`.**
- [ ] **Step 4: Run all tests:** PASS (the existing tests and the 4 new).
- [ ] **Step 5: Commit** `-- Shared Coffee CoffeeTests/DialTests.swift project.yml`.

### Task 2: The snapshot and the timeline plan

**Files:**
- Create: `Shared/Snapshot.swift`
- Test: `CoffeeTests/SnapshotTests.swift`

**Interfaces:**
- Produces: `struct Snapshot: Codable, Equatable, Sendable { var session: Session; var days: [Day] }`.
- Produces: `struct SnapshotStore: Sendable { init(defaults: UserDefaults); func load() -> Snapshot?; func save(_: Snapshot); func clear() }`,
  key `"snapshot"`, JSON; `static let shared = SnapshotStore(defaults: UserDefaults(suiteName: "group.net.tomirish.coffee")!)`.
- Produces: `struct PotEntry: Equatable, Sendable { var date: Date; var kind: Kind; var start: Double?; var until: Double?; var next: Double? }`,
  `enum Kind { case openCoffee, quiet, brewing, warming }`.
- Produces: `enum WidgetPlan { static func entries(_ snapshot: Snapshot?, now: Date, step: TimeInterval = 300) -> [PotEntry] }`.

Rules for `entries`, in order:
- No snapshot: one `.openCoffee` entry at `now`.
- A pot on now (`state` brewing or warming, `until > now`): entries every `step` from `now` to
  `until`; `.brewing` while `date < start + Dial.brewSeconds` and the state was brewing, else
  `.warming`; then one `.quiet` entry at `until` carrying `next`.
- Otherwise a `.quiet` entry at `now` carrying `session.next`.
- The next scheduled pot (`session.next` > the last entry so far): its end is the `Day` whose
  `start == next`, its `end`, or `next + 6000` when none; entries every `step` from `next`:
  `.brewing` for the first `Dial.brewSeconds`, then `.warming`; a `.quiet` entry at its end.
- Entries are sorted by date and never more than 200 (WidgetKit's practical limit), ending with
  a `.quiet` one.

- [ ] **Step 1: Write the failing tests:** `snapshotRoundTrips` (save then load equal; `clear` → nil),
  `noSnapshotSaysOpenCoffee`, `warmingPotRunsToUntilThenQuiet` (now 0, warming start -600,
  until 900, step 300 → dates 0, 300, 600, 900; kinds warming ×3, quiet),
  `brewingTurnsToWarmingAfterSixMinutes`, `stalePotEndsAtItsUntil` (until 100 < now 500 → one
  quiet entry), `nextScheduledPotIsPlanned` (off, next 3600, day start 3600 end 4800 → first
  brewing at 3600, quiet at 4800), `scheduledPotWithoutEndRunsOneHundredMinutes` (quiet at
  next + 6000), `entriesAreCapped` (a 24 h pot at step 60 → 200 entries, last quiet).
- [ ] **Step 2: Run:** FAIL, types not defined.
- [ ] **Step 3: Implement `Snapshot`, `SnapshotStore`, `PotEntry`, `WidgetPlan.entries`** by the rules above.
- [ ] **Step 4: Run:** PASS.
- [ ] **Step 5: Commit** `-- Shared/Snapshot.swift CoffeeTests/SnapshotTests.swift`.

### Task 3: The app writes the snapshot

**Files:**
- Modify: `Coffee/Store.swift` (after `apply` and `refresh` change `session` or `days`)
- Modify: `Coffee/Account.swift` (`signOut` clears it)
- Test: `CoffeeTests/SnapshotTests.swift`

**Interfaces:**
- Consumes: `SnapshotStore`, `Snapshot` (Task 2).
- Produces: `Store.init(api: CoffeeAPI, snapshots: SnapshotStore = .shared, reload: @escaping @Sendable () -> Void = { WidgetCenter.shared.reloadAllTimelines() })`.

- [ ] **Step 1: Write the failing tests** with a `SnapshotStore` on a throwaway
  `UserDefaults(suiteName: UUID().uuidString)` and a counting `reload`:
  `streamWritesTheSnapshot` (apply session and days → load equals them, reload 1),
  `unchangedSnapshotDoesNotReload` (the same session twice → reload 1),
  `noSessionNoSnapshot` (days alone → nil), `signOutClearsTheSnapshot`.
- [ ] **Step 2: Run:** FAIL.
- [ ] **Step 3: Implement:** `Store` saves `Snapshot(session:days:)` when both are known and it
  differs from the last saved, then calls `reload`; `Account.signOut` calls
  `SnapshotStore.shared.clear()` and `WidgetCenter.shared.reloadAllTimelines()`.
- [ ] **Step 4: Run:** PASS.
- [ ] **Step 5: Commit** `-- Coffee/Store.swift Coffee/Account.swift CoffeeTests/SnapshotTests.swift`.

### Task 4: The widget extension

**Files:**
- Create: `CoffeeWidgets/CoffeeWidgets.swift` (`@main WidgetBundle`, `StaticConfiguration`, provider)
- Create: `CoffeeWidgets/PotView.swift`
- Create: `CoffeeWidgets/CoffeeWidgets.entitlements`
- Modify: `project.yml` (target `CoffeeWidgets`, `type: app-extension`, sources
  `[CoffeeWidgets, Shared]`, `NSExtensionPointIdentifier: com.apple.widgetkit-extension`, the App
  Group entitlement, bundle id `net.tomirish.coffee.widgets`, embedded in `Coffee`)

**Interfaces:**
- Consumes: `SnapshotStore.shared.load()`, `WidgetPlan.entries`, `Dial.progress`, `Clock.time`.

- Provider: `placeholder` → a warming entry; `getSnapshot` → the first planned entry;
  `getTimeline` → `Timeline(entries: WidgetPlan.entries(load(), now: .now), policy: .atEnd)`.
- `PotView` small: the dial (ring as the app's, trimmed to `Dial.progress` at the entry's date)
  with "Brewing"/"Warming" and "Turns off at <time>" under it; medium: dial left, words right,
  plus "On since <time>". Quiet and Open Coffee: one line, secondary. Tapping opens the app (default).

- [ ] **Step 1: Build:** `xcodegen`, then `xcodebuild build` for the simulator: succeeds.
- [ ] **Step 2: Run all tests:** PASS.
- [ ] **Step 3: Look at it:** add the small and medium widget on the Duo simulator with a warming
  snapshot; screenshot both (`simctl io … screenshot --display=1`); send them to Tom.
- [ ] **Step 4: Commit** `-- CoffeeWidgets project.yml`.

### Task 5: On Tom's phone, then TestFlight

- [ ] **Step 1:** install the dev build on Tom's phone (CLAUDE.md), Tom adds the widget, checks
  the next morning pot shows on time.
- [ ] **Step 2 (Tom, admin):** in the Apple Developer account, add the App Group
  `group.net.tomirish.coffee` to `net.tomirish.coffee`, register `net.tomirish.coffee.widgets`
  with it, and make an App Store profile "Coffee Widgets App Store"; ISAC adds it to
  `scripts/export-options.plist` (`provisioningProfiles`) and the README's TestFlight section.
  **Blocker for the upload until done.**
- [ ] **Step 3:** `scripts/testflight.sh`; ECHO heads-up before (the upload timestamp jumps).

## Monitoring

Nothing new runs on a server: the widget is local to each phone. The existing TestFlight alert
covers the build's age. Stated here so its absence is a decision.

## Docs

- README: the widget, and that it shows what the app last saw (a pot started elsewhere appears
  when Coffee next runs).
- The spec's widget paragraph: "plans from the app's snapshot" (Tom, 2026-12-09).
- This plan is deleted once Task 5 is done.
