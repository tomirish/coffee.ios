# Coffee's Ready, Stage 3 (choice, notification, home only) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Each phone chooses Live Activity, Notification or Off for the pot, with "Only when I'm
home" on by default, so a pot greets only the phones that want it and are at the house.

**Architecture:** The phone tells the keeper its choice and a single away flag on the registration
it already sends (`PUT /api/v1/devices/{id}`); the keeper filters its existing pot pushes by them
and sends one alert at ready to the Notification phones, through the Worker's existing
`POST /push` (`type: "alert"`). The home circle (`PlaceStore.home`, set with `PlacePicker`) joins
the office circles in the app's one `CLMonitor`; crossing it re-registers. The Worker does not
change.

**Tech Stack:** Python 3 stdlib (keeper, dev.tools `apps/coffee/`), SwiftUI / ActivityKit /
CoreLocation / UserNotifications, Swift Testing (coffee.ios), Grafana rule YAML (dev.tools
`apps/observability/`).

**Spec:** `coffee.ios` `docs/superpowers/specs/2026-12-09-coffee-ready-design.md` (stage 3: the
per-person choice, the notification, home only).

## Where the work starts

- **coffee.ios:** branch `coffee-ready` cut from `leaving` (which holds `live-activity`). If
  `leaving` has been merged to `main` by then, cut from `main` instead. Nothing here needs the
  leaving feature except `PlaceStore.home` and the shared `CLMonitor`, both on `leaving`.
- **dev.tools:** `main`, as stage 2 and leaving were. Pushing dev.tools deploys the Worker through
  CI; this plan does not change the Worker, so that run is a no-op for it.

## Changes to the design, already decided since it was written

The spec predates stage 2. Built and approved since (decisions.md 2026-12-10), and kept here:
- Phones' tokens live in the keeper's state on the NAS, not a Worker KV. So the choice and the
  away flag live there too, on the same device record, and the Worker stays a sender only.
- The −10 / +10 buttons run in the app's process (no shared sign-in). Unchanged here.
- Home is set by `PlacePicker` (search, pin, circle size), not "from the phone at home"
  (decisions.md 2026-12-11). Stage 3 uses that same Home place; nothing new to set.

## Global Constraints

- Choices, exact wire values: `"activity"` (Live Activity, the default), `"notify"`
  (Notification), `"off"`. Labels on the Account screen: "Live Activity", "Notification", "Off".
- "Only when I'm home": on by default, per phone, kept on the phone (UserDefaults).
- A phone counts as **away only** when all hold: home-only is on, a Home is set, location is
  "Always", and the monitor last said the phone is outside the Home circle. Anything else counts
  as home (spec: "a missed greeting is worse than an extra one").
- The only location fact that leaves the phone is `away: true|false`. The keeper stores it with
  the time it last changed (`away_changed`, Unix seconds). Never coordinates, never in logs, the
  repo or metrics.
- An old build that sends neither field is stored as `choice: "activity"`, `away: false` (today's
  behaviour), so Tom's and Julie's current builds keep working.
- Keeper filters, per phone:
  - pot on (push-to-start): only `choice == "activity"` and not away.
  - ready / Turns off / end updates: only `choice == "activity"` (a card already running keeps
    getting its updates and its end even if the phone left home: my call, so no card is left
    stale on a lock screen).
  - ready, Notification: one alert to each `choice == "notify"`, not-away phone's
    `notify_token`. Title the greeting, body "Coffee is ready":
    `{"aps": {"alert": {"title": "Good morning, Julie", "body": "Coffee is ready"}}}`, greeting by
    the keeper's local hour exactly as `Shared/Clock.swift` (4-11 morning, 12-16 afternoon, else
    evening). **No `sound` key** (a pot ready at 4:52 must not ring a bedroom; the card makes no
    sound either). Nothing at brewing.
  - `"off"`: nothing for the pot. The leaving-the-office notification is not affected by the choice.
- One buzz per pot per phone at most: the `pushed` record already makes ready once per pot and
  survives restarts; the alert rides the same `ready` moment.
- Switching away from Live Activity on the phone ends its running pot card at once (the app ends
  it locally) and stops sending that card's token.
- Monitoring ships with it: event `greeting` in `coffee_push_total{event,result}`;
  `coffee-push-failing` widened to `on|ready|greeting|leaving`. A Notification phone with no
  notify token counts `("greeting", "failed")` (the leaving precedent), so a broken greeting alerts.
- Public repo (coffee.ios): no coordinates, addresses or personal data in code or tests (made-up
  coordinates like 47.0, -122.0, as the leaving tests use).
- Commits: explicit pathspecs, both repos. Deploys only in Task 7, each after an ECHO heads-up.

## Review Focus

1. **A phone that never sent a choice** (Julie's current build, or a registration from before
   this change): it must still get the Live Activity exactly as today. Test in Task 1
   (`test_old_registration_still_gets_the_card`).
2. **Home-only on but no Home set, or location not "Always"**: the phone must count as home and
   get its greeting, never silently nothing. Test in Task 4 (`awayNeedsHomeAlwaysAndOutside`).
3. **Choice changed mid-pot** (Live Activity to Notification after the card started, before
   ready): the card ends on the phone, the keeper sends no more card updates to it, and at ready
   that phone gets the banner, once. Test in Task 1 (`test_switch_to_notify_mid_pot`).
4. **Keeper restart between "on" and "ready"**: no second start and no second greeting; the
   banner still goes at ready if it had not. Test in Task 2 (`test_greeting_once_across_restart`).
5. **Notification chosen but notifications denied** in Settings: the Account screen says so
   instead of looking set, and the keeper counts the miss as `greeting failed`. Tests in Task 2
   (`test_notify_without_token_counts_failed`) and Task 5 (`notificationsOffNote`).

---

### Task 1: The keeper stores each phone's choice and away, and filters the card by them

**Files:**
- Modify: `dev.tools/apps/coffee/keeper.py` (`CHOICES`, `register_device`, `_tell`)
- Modify: `dev.tools/apps/coffee/coffee_keeper.py` (`_device`: validate `choice`, `away`)
- Modify: `dev.tools/apps/coffee/spec.md` (rule 12, the devices route line)
- Test: `dev.tools/apps/coffee/tests/test_keeper.py`, `tests/test_coffee_keeper.py`

**Interfaces:**
- Produces:
  - `CHOICES = ("activity", "notify", "off")` in `keeper.py`.
  - `Keeper.register_device(person: str, device: str, tokens: dict[str, str | None], choice: str = "activity", away: bool = False) -> None`. The device record is the five `TOKENS` plus `choice`, `away`, `away_changed` (`now` when `away` differs from the stored value or the device is new; kept otherwise). With `choice != "activity"` the stored `activity_token` is None.
  - `PUT /api/v1/devices/{id}` body gains optional `choice` (one of `CHOICES`) and `away` (JSON boolean). Absent: `"activity"` / `false`. Anything else: 400 `choice is activity, notify or off` / `away is true or false`.
  - Records loaded from an older state file (no `choice`) read as `activity`, not away: `_load` fills them in.

- [ ] **Step 1: Write the failing tests** (the file's `phones()` helper and fake clock):
  - `test_away_phone_gets_no_start`: Julie's phone registered `away=True` → at 04:45 only Tom's start is sent.
  - `test_choice_off_and_notify_get_no_card`: Julie `choice="off"`, Tom `choice="notify"` → no `start`, `update` or `end` liveactivity push all morning.
  - `test_old_registration_still_gets_the_card` (Review Focus 1): `register_device("Julie", "p1", {...})` with no choice → start, ready, end exactly as `test_pot_on_starts_every_phone` / `test_end_ends_it`; and a state file written without `choice`/`away` loads to the same.
  - `test_switch_to_notify_mid_pot` (Review Focus 3, card half): card started at 04:45, re-register `choice="notify"` at 04:48 → no `update` to `ACT` at ready, no `end` at 08:30.
  - `test_away_changed_only_on_change`: register away False at t, again False at t+60 → `away_changed == t`; True at t+120 → `t+120`.
  - In `test_coffee_keeper.py`: `test_device_route_keeps_choice_and_away` (PUT with `choice:"notify", away:true` → stored), `test_device_route_refuses_bad_choice` (`"loud"` → 400 with the text above), `test_device_route_refuses_non_bool_away` (`"yes"` → 400).
- [ ] **Step 2: Run** `cd ~/github/dev.tools && /opt/homebrew/bin/pytest apps/coffee/tests -q`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement** as in Interfaces. In `_tell`, skip a phone for `on` unless `choice == "activity" and not away`; for `ready`/`until`/`end` unless `choice == "activity"`. Log one line per skipped phone on `on` only: `push on: <person>'s phone <first 4 of device> skipped (away|notify|off)` (troubleshooting "why no card", no location).
- [ ] **Step 4: Run** the same command and `bash checks.sh --scope`. Expected: all pass, clean. Mutation: drop the `away` check in `_tell` → `test_away_phone_gets_no_start` FAILS.
- [ ] **Step 5: Update `spec.md`** rule 12 (the filters) and the devices route line (`choice?`, `away?`).
- [ ] **Step 6: Commit** (dev.tools) `coffee keeper: each phone's choice and away decide the pot card`.

### Task 2: The keeper's "Coffee is ready" notification

**Files:**
- Modify: `dev.tools/apps/coffee/keeper.py` (`greeting(hour)`, `PUSH_EVENTS` gains `"greeting"`, `_tell` on `ready`)
- Modify: `dev.tools/apps/observability/rules/network.yaml` (`coffee-push-failing`), then regenerate: `~/.venvs/dev.tools/bin/python apps/observability/dashboards/standard.py`, `generate_slots.py`, `generate_home.py`
- Modify: `dev.tools/apps/coffee/spec.md` (rule 12, Monitoring)
- Test: `dev.tools/apps/coffee/tests/test_keeper.py`

**Interfaces:**
- Consumes: Task 1's device record.
- Produces:
  - `greeting(hour: int) -> str` in `keeper.py`: `"Good morning"` for 4-11, `"Good afternoon"` for 12-16, else `"Good evening"` (the same table as `Clock.greeting(hour:)`).
  - At the `ready` moment, for each phone with `choice == "notify"`, not away: queue event `"greeting"`, kind `"alert"`, payload `{"aps": {"alert": {"title": f"{greeting(local hour)}, {person}", "body": "Coffee is ready"}}}`. No `notify_token`: count `("greeting", "failed")` once for that phone and log `greeting: <person>'s phone takes no notifications`.
  - `coffee-push-failing` expr: `event=~"on|ready|greeting|leaving"`; description adds "or a Coffee is ready notification".

- [ ] **Step 1: Write the failing tests:**
  - `test_notify_phone_gets_one_greeting_at_ready`: Julie `choice="notify"` with `notify_token` → exactly one `alert` push, at 04:52, payload `{"aps": {"alert": {"title": "Good morning, Julie", "body": "Coffee is ready"}}}` (no `sound`), and no liveactivity push to her phone all morning. The `phones()` helper's sender must accept `kind == "alert"` now.
  - `test_away_notify_phone_gets_nothing`: same with `away=True` → no push to her.
  - `test_evening_pot_says_good_evening`: a hand pot at 19:00 (rule 4: a night pot) ready → title `"Good evening, Julie"`.
  - `test_greeting_once_across_restart` (Review Focus 4): restart the Keeper on the same state file at 04:50 and at 05:00 → one greeting in total.
  - `test_notify_without_token_counts_failed` (Review Focus 5): `choice="notify"`, no `notify_token` → `k.pushes[("greeting", "failed")] == 1` after the morning, and the metrics text has the `greeting` line.
  - `test_switch_to_notify_mid_pot` gains: the banner arrives at ready (Review Focus 3, banner half).
- [ ] **Step 2: Run** `/opt/homebrew/bin/pytest apps/coffee/tests -q`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement** as in Interfaces. The local hour is `datetime.fromtimestamp(now).hour` (the keeper's time zone, as `clock()` uses).
- [ ] **Step 4: Run** the tests. Expected: pass. Mutation: send the greeting on `until` too → `test_notify_phone_gets_one_greeting_at_ready` FAILS.
- [ ] **Step 5: Update the rule and regenerate** (files above); `/opt/homebrew/bin/pytest apps/observability/tests/test_alert_facts.py -q` and `bash checks.sh --scope`. Expected: pass, clean.
- [ ] **Step 6: Commit** `coffee keeper: a Coffee is ready notification for phones that chose it`.

### Task 3: The phone registers its choice and away (coffee.ios)

**Files:**
- Create: `Coffee/Ready.swift` (`ReadyChoice`, `Delivery`, `ReadyStore`)
- Modify: `Coffee/Pushes.swift` (`Pushes.register` body; `PushTokens.deliver(_:)`)
- Test: `CoffeeTests/ReadyTests.swift` (new); `CoffeeTests/LiveActivityTests.swift` (the two register tests)

**Interfaces:**
- Produces:
  - `enum ReadyChoice: String, Codable, CaseIterable { case activity, notify, off }` with `var label: String` ("Live Activity", "Notification", "Off").
  - `struct Delivery: Equatable, Sendable { var choice: ReadyChoice; var away: Bool }`.
  - `final class ReadyStore { @MainActor static let shared; init(defaults: UserDefaults); var choice: ReadyChoice /* default .activity */; var homeOnly: Bool /* default true */; var inside: Bool? /* last home-circle state, nil = never heard */ }`, saved under UserDefaults key `ready`.
  - `ReadyStore.away(homeOnly: Bool, home: Place?, always: Bool, inside: Bool?) -> Bool` (static, pure): true only for `homeOnly && home != nil && always && inside == false`.
  - `Pushes.register(device: String, tokens: PushTokenSet, delivery: Delivery, _ api: CoffeeAPI) async throws`: body adds `"choice": delivery.choice.rawValue` and `"away": delivery.away` always.
  - `PushTokens.deliver(_ delivery: Delivery)`: stores it in what `send()` compares, so a change re-registers; with `choice != .activity` it ends every `Activity<CoffeeActivityAttributes>` (`.immediate`) and clears `pending.activity`. `send()` registers with the current delivery; `follow()` starts from `ReadyStore.shared`'s values.

- [ ] **Step 1: Write the failing tests:**
  - `LiveActivityTests.registerSendsTokens` and `registerWithoutAnActivitySendsTheStartTokenOnly`: compare the body as `NSDictionary`; expected gains `"choice": "activity", "away": false` (and a second case `Delivery(choice: .notify, away: true)` → `"notify"`, `true`).
  - `ReadyTests.defaults`: a fresh `ReadyStore` on a test suite → `.activity`, `homeOnly == true`, `inside == nil`; set all three, a new store reads them back.
  - `ReadyTests.choiceLabels`: `ReadyChoice.allCases.map(\.label) == ["Live Activity", "Notification", "Off"]`.
- [ ] **Step 2: Run** `cd <worktree> && xcodegen && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project Coffee.xcodeproj -scheme Coffee -destination 'platform=iOS Simulator,name=iPhone Duo' -derivedDataPath build -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO`. Expected: build FAILS (no `Delivery`).
- [ ] **Step 3: Implement** as in Interfaces.
- [ ] **Step 4: Run** the same command. Expected: all pass, no warnings in our files. Mutation: drop `"away"` from the body → `registerSendsTokens` FAILS.
- [ ] **Step 5: Commit** (coffee.ios, branch `coffee-ready`) `Ready: register this phone's choice and whether it is away`.

### Task 4: Watching the home circle (coffee.ios)

**Files:**
- Rename: `Coffee/LeaveWatcher.swift` → `Coffee/PlaceWatcher.swift`, class `LeaveWatcher` → `PlaceWatcher` (it now watches home too; `monitorName` stays `"CoffeePlaces"` so the circles already on Tom's phone are kept). Update callers: `CoffeeApp.swift`, `AccountView.swift`, `CoffeeTests/LeavingTests.swift`.
- Modify: `project.yml` (both location usage strings, below)
- Test: `CoffeeTests/ReadyTests.swift`, `CoffeeTests/LeavingTests.swift`

**Interfaces:**
- Consumes: Task 3 `ReadyStore`, `ReadyStore.away(...)`, `PushTokens.deliver(_:)`.
- Produces:
  - `PlaceWatcher.identifier(home: Place) -> String`: `"home-%.5f,%.5f,%.0f"` (same shape as the office one).
  - `PlaceWatcher.changes(watched: [String], wanted: [String: Place]) -> (remove: [String], add: [String])` replaces `changes(watched:offices:)` (sorted `add` for stable tests).
  - `static func wanted(offices: [Place], home: Place?, homeOnly: Bool, choice: ReadyChoice) -> [String: Place]`: every office by its identifier; the home circle only when `homeOnly`, `choice != .off` and a home is set.
  - `sync()` adds the home circle with `assuming: .satisfied` (counts as home until told otherwise). Events: `office-*` unsatisfied → leave (as now); `home-*` → `ReadyStore.shared.inside = (state == .satisfied)`, then `PlaceWatcher.shared.deliver()`.
  - `PlaceWatcher.deliver()`: builds `Delivery(choice:away:)` from `ReadyStore.shared`, `PlaceStore.shared.home` and `CLLocationManager().authorizationStatus == .authorizedAlways`, then `PushTokens.shared.deliver`. Called after `sync()` and on each home event. Nothing wanted: stop, `inside = nil`.
  - Location strings (both keys): "Coffee greets you only when you're home, and can say when you leave the office. Your places stay on this phone."

- [ ] **Step 1: Write the failing tests:**
  - `ReadyTests.awayNeedsHomeAlwaysAndOutside` (Review Focus 2): table over `away(homeOnly:home:always:inside:)`: only `(true, home, true, false)` is away; `home == nil`, `always == false`, `inside == nil`, `inside == true`, `homeOnly == false` each → false.
  - `ReadyTests.homeCircleOnlyWhenWanted`: `wanted(offices: [a], home: h, homeOnly: true, choice: .activity)` has `office-…` and `home-…`; `homeOnly: false` or `choice: .off` or `home: nil` → offices only.
  - `LeavingTests.watchedCirclesChangeOnlyWhenOfficesDo`: rewritten over `changes(watched:wanted:)`, same cases, plus a moved home replaces only the `home-…` id.
- [ ] **Step 2: Run** the xcodebuild test command (Task 3). Expected: build FAILS.
- [ ] **Step 3: Implement** the rename and the Interfaces; `PlaceWatcher` stays thin glue around the pure functions (CLMonitor needs a device).
- [ ] **Step 4: Run** the tests. Expected: all pass. Mutation: `assuming: .unsatisfied` for home is not unit-testable; mutate `away` to ignore `always` → `awayNeedsHomeAlwaysAndOutside` FAILS.
- [ ] **Step 5: Commit** `Ready: watch the home circle; away only when it says so`.

### Task 5: The choice on the Account screen (coffee.ios)

**Files:**
- Modify: `Coffee/AccountView.swift`
- Modify: `README.md` (a "Coffee's ready" paragraph under Widget; Layout row for `Coffee/Ready.swift`, `Coffee/PlaceWatcher.swift`)
- Test: `CoffeeTests/ReadyTests.swift`

**Interfaces:**
- Consumes: Task 3, Task 4.
- Produces: a section "Coffee's ready" above "Leaving the office":
  - Picker "When coffee is ready" over `ReadyChoice.allCases` (inline menu style, the iOS Settings norm for three options).
  - Toggle "Only when I'm home" (hidden when Off).
  - The Home row moves here from "Leaving the office" (home serves both; the leaving footer says "Home is set above.").
  - Footer, from `ReadyText.footer(choice:homeOnly:homeSet:always:notificationsAllowed:) -> String?` (pure, in `Coffee/Ready.swift`), first that applies:
    - notify and notifications not allowed: "Notifications for Coffee are off in Settings."
    - homeOnly, no home: "Set Home to get it only when you're home. Until then, it comes anywhere."
    - homeOnly, home set, not Always: "Allow location Always for Coffee to know when you're home. Until then, it comes anywhere."
    - else nil.
  - Changing the picker or toggle saves to `ReadyStore.shared`, calls `PlaceWatcher.shared.sync()` (which delivers). Picking Notification asks for notification permission if not determined (`PushTokens` already asks once at launch; this covers a later change).

- [ ] **Step 1: Write the failing tests:** `ReadyTests.notificationsOffNote` (Review Focus 5) and `ReadyTests.footerOrder`: each row of the table above, and nil for Live Activity, home set, Always.
- [ ] **Step 2: Run** the tests. Expected: build FAILS.
- [ ] **Step 3: Implement** the section and `ReadyText.footer`.
- [ ] **Step 4: Run** the tests. Expected: pass. Then build and screenshot the Account screen in the Duo simulator (`xcrun simctl io <sim> screenshot --display=1`) in light and dark; check the three choices and each footer by eye.
- [ ] **Step 5: Commit** `Ready: choose Live Activity, Notification or Off, and home only`.

### Task 6: Whole-branch checks

- [ ] **Step 1:** Full suites: dev.tools `/opt/homebrew/bin/pytest apps/coffee/tests apps/observability/tests -q` and `bash checks.sh`; coffee.ios the xcodebuild test command. Expected: all pass, clean.
- [ ] **Step 2:** `git grep -nE '[0-9]{2}\.[0-9]{4,}' -- Coffee CoffeeTests Shared` in coffee.ios: no real coordinates (only the made-up 47.0 / -122.0 style).
- [ ] **Step 3:** Code review of both diffs (superpowers:requesting-code-review), security section below in hand.

### Task 7: Ship to Tom's phone, then Julie's

- [ ] **Step 1:** SendMessage "ECHO - Ops" BEFORE any change, with real start times: the dev.tools push (CI; the Worker is unchanged), `deploy nas` (keeper restart: a pot on at the time is kept, `pushed` survives), `deploy rpi --restart grafana` + `bash apps/observability/install/install_dispatch_rpi.sh` (the widened `coffee-push-failing`), the TestFlight upload. Expected alerts: none.
- [ ] **Step 2:** Push dev.tools; `deploy nas`; `deploy rpi --restart grafana`; the dispatch install; `deploy all --check` → clean on all three.
- [ ] **Step 3:** `scripts/testflight.sh` from `coffee-ready` → `beta` (Tom) only. The `julie` group waits.
- [ ] **Step 4:** Tom's live test (needs Tom home, about 45 minutes, any time before 6 pm), each by a hand pot from the app:
  1. Live Activity, home: card at on, "Coffee is ready" at ready. Keeper log: no skip line for Tom.
  2. Notification: no card; one silent banner "Good morning, Tom" / "Coffee is ready" (or afternoon) at ready.
  3. Off: nothing; keeper log `skipped (off)`.
  4. Away, without leaving: set Home to a made-up place far away in `PlacePicker`, wait for the exit event (a minute or two), start a pot: nothing; log `skipped (away)`. Set Home back.
  Each run is checked on the keeper's journal and `coffee_push_total`, not only on the phone.
- [ ] **Step 5:** After Tom's yes: add the build to the `julie` group; on Julie's phone (with Tom): sign in, allow notifications and location Always, set Home. Her choice stays the default, Live Activity.
- [ ] **Step 6:** Tell ECHO it is done; update the "Coffee's ready" item in `claude.agent/todo.md` (stage 3 shipped, what is left); merge order stays `live-activity` → `leaving` → `coffee-ready` to `main`; prune this plan once merged.

## Security review

- **No new route, no new public path.** The Worker is untouched; `POST /push` stays keeper-signed
  only (`X-Coffee-Push`), and `type` is still `liveactivity` or `alert`. No exposure-rule decision
  is needed.
- **The registration route gains two fields**, signed per person like every route
  (`X-Coffee-Auth`). Both are validated to fixed values (`choice` from three strings, `away` a
  JSON boolean); anything else is 400. A device record lives under the signed person, so one
  person can change only their own phones' delivery, and a false `away` or `off` only silences
  their own greeting.
- **Privacy:** the only location fact sent is one boolean, which the spec allows. The keeper
  stores it and when it changed, never coordinates; logs name a skipped phone's reason ("away")
  only at pot on, at most once a pot. No presence in metrics (no per-person labels added).
  Home and office circles stay in UserDefaults on the phone.
- **Push content:** the notification carries a first name and a greeting, as the card already
  does; Apple sees it in transit, as today.
- **Location "Always" on Julie's phone** is new for her (stage 1 asked only Tom). It is
  needed for the home circle; the usage string says what it is for.
- **Public repo:** no coordinates, addresses or names beyond the existing "Julie"/"Tom" copy; tests
  use made-up coordinates; Task 6 greps for real ones.
- **Security is kept or improved:** no credential, token scope or secret changes.

## Questions for Tom

1. **Who sets Julie's Home?** "Only when I'm home" needs a Home on her phone and location
   "Always"; until both are set her phone counts as home everywhere, so a 9 am pot would greet
   her at work. My recommendation: you set it with her when her build goes on (Task 7 step 5),
   one prompt and one search; nothing on the server learns where home is.
2. **Coming home while a pot is on:** a phone that was away when the pot came on gets no card
   when it arrives home (a Notification phone home by ready still gets its banner). My
   recommendation: keep it so, one rule (the moment decides), and no surprise card when walking in
   the door to a pot someone else made. The alternative is to start the card on arrival.
