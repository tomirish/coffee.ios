# Leaving the Office (stage 1) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When Tom's phone leaves a marked office, a two-minute countdown card appears on his phone
(and CarPlay) and, unless he cancels, a Coffee notification tells the recipient his arrival time.

**Architecture:** Coffee watches office circles with `CLMonitor`; on an exit it gets the drive
time from `MKDirections` and calls the keeper (`POST /api/v1/leaving`). The keeper push-to-starts
a `LeavingActivityAttributes` card on the sender's phones, and at `send_at` (its 10 s tick) sends
an alert push to the recipients and updates the card. Pushes go through the Worker's keeper-signed
`POST /push`, which gains `type: "alert"`. Stage 2 (CarPlay) is a later plan.

**Tech Stack:** Python 3 stdlib (keeper, dev.tools `apps/coffee/`), Cloudflare Worker JS
(`apps/coffee/worker/`), SwiftUI / ActivityKit / CoreLocation / MapKit, Swift Testing (coffee.ios).

**Spec:** `coffee.ios` `docs/superpowers/specs/2026-12-10-leaving-the-office-design.md`

## Global Constraints

- Two repos: Tasks 1-4 commit to `dev.tools` main (pushing deploys the Worker; deploy only in
  Task 8); Tasks 5-7 to `coffee.ios` branch `leaving` cut from `live-activity` (or main once merged).
- Countdown: `LEAVING_DELAY = 120` s. A pending message older than `LEAVING_STALE = 600` s is
  dropped, never sent late. The card clears 300 s after sending.
- First test goes to the sender: `LEAVING_TO_SELF = True` in `keeper.py`; switching to Julie is a
  keeper commit + `deploy nas`, no app build.
- Copy: card "Telling <to> in <m:ss>" / "Home about <h:mm>"; after: "<to> knows" / "Home about
  <h:mm>"; notification title "Coffee", body "<From> left the office, home about <h:mm>"; failure
  notification on the sender's phone "Couldn't tell <to> you're leaving".
- Privacy: only `home_at` leaves the phone. Office and home circles stay in the app's
  UserDefaults; never in the keeper, the repo, or logs.
- Security: `/push` stays keeper-signed only; `type` is `liveactivity` or `alert`, nothing else.
  `/api/v1/leaving` is signed per person like every other route; a person messages only the
  recipients the keeper picks.
- Monitoring ships with it: `coffee_push_total{event="leaving"}` and `coffee-push-failing` widened
  to `on|ready|leaving`.
- Public repo (coffee.ios): no coordinates, addresses or personal data in code or tests (use
  made-up coordinates like 47.0, -122.0).

## Review Focus

1. Keeper restarts mid-countdown: the pending message is in the state file and still sends at
   `send_at` (or is dropped if past `LEAVING_STALE`). Test in Task 4.
2. A second office exit while one is pending (office to office): it replaces the pending one and
   starts a fresh card; the old card ends. Test in Task 4.
3. No notify token for any recipient (Julie's phone never granted permission): nothing is sent,
   the push counts `result="failed"` once with event `leaving`, so the alert fires. Test in Task 4.
4. Leaving with no home marked, or Maps fails: no keeper call, the sender gets the failure
   notification. Test in Task 7.
5. Cancel after the keeper already sent: DELETE answers 200 and does nothing (idempotent); the card
   still clears. Test in Task 4.

---

### Task 1: Worker `/push` sends alerts too

**Files:**
- Modify: `dev.tools/apps/coffee/worker/push.js` (type check, topic and push-type per type)
- Test: `dev.tools/apps/coffee/worker/push_test.js`
- Modify: `dev.tools/apps/coffee/worker/README.md` (route line)

**Interfaces:**
- Produces: `POST /push {token, type: "liveactivity"|"alert", payload}`; `alert` uses
  `apns-topic: net.tomirish.coffee`, `apns-push-type: alert`, `apns-priority: 10`.

- [ ] **Step 1: Write the failing tests** in `push_test.js`, in the file's style:
  `alertPushUsesTheAppTopic` (signed body with `type:"alert"` → the fake `apns` sees
  `apns-topic` `net.tomirish.coffee` and `apns-push-type` `alert`), and
  `otherTypesStillRefused` (`type:"voip"` → 400 `{error:"bad type"}`).
- [ ] **Step 2: Run** `cd dev.tools/apps/coffee/worker && node push_test.js`. Expected: the alert test FAILS (400 bad type).
- [ ] **Step 3: Implement** a `TYPES = {liveactivity: {topic: "net.tomirish.coffee.push-type.liveactivity", pushType: "liveactivity"}, alert: {topic: "net.tomirish.coffee", pushType: "alert"}}` lookup in `handlePush`; unknown type → 400 as before.
- [ ] **Step 4: Run** `node auth_test.js && node push_test.js`. Expected: all pass.
- [ ] **Step 5: Commit** (dev.tools, explicit pathspec) `coffee worker: /push sends alert notifications too`.

### Task 2: The keeper's sender carries a push kind

**Files:**
- Modify: `dev.tools/apps/coffee/push.py` (`send`), `dev.tools/apps/coffee/keeper.py` (`_queue`, `flush_pushes`, `push` type), `dev.tools/apps/coffee/coffee_keeper.py` (the lambda in `main`)
- Test: `dev.tools/apps/coffee/tests/test_push.py`, `tests/test_keeper.py`

**Interfaces:**
- Produces: `push.send(token: str, payload: dict, secret: bytes, now, kind: str = "liveactivity", post=_post) -> int`; `Keeper(push: Callable[[str, dict, str], int] | None)`; `Keeper._queue(event: str, token: str, payload: dict, kind: str = "liveactivity")`; outbox entries are `(event, token, payload, kind)`.

- [ ] **Step 1: Write the failing tests:** `test_send_alert_kind` (`send(..., kind="alert")` posts a body whose JSON has `"type": "alert"`); in `test_keeper.py`, `test_flush_passes_kind` (a fake push records its third argument; a queued `("leaving", "aa"*8, {...}, "alert")` reaches it as `"alert"`; the existing pot events arrive as `"liveactivity"`).
- [ ] **Step 2: Run** `cd dev.tools && /opt/homebrew/bin/pytest apps/coffee/tests/test_push.py apps/coffee/tests/test_keeper.py -q`. Expected: the two new tests FAIL.
- [ ] **Step 3: Implement** the `kind` parameter through `send`, `_queue`, `flush_pushes` and the `main` lambda (`lambda token, payload, kind: push.send(token, payload, secret, time.time, kind)`). Update every existing fake push in the tests to take three arguments.
- [ ] **Step 4: Run** the same command. Expected: all pass. Then `bash checks.sh --scope`. Expected: clean.
- [ ] **Step 5: Commit** `coffee keeper: pushes carry their kind (liveactivity or alert)`.

### Task 3: Phones register the leaving and notification tokens

**Files:**
- Modify: `dev.tools/apps/coffee/coffee_keeper.py` (`_device`), `dev.tools/apps/coffee/keeper.py` (`register_device`, `_forget_token`)
- Test: `tests/test_coffee_keeper.py`, `tests/test_keeper.py`
- Modify: `dev.tools/apps/coffee/spec.md` (devices route body)

**Interfaces:**
- Produces: `PUT /api/v1/devices/{id}` body `{start_token, activity_token?, leaving_start_token?, leaving_token?, notify_token?}` (each a `PUSH_TOKEN` hex string or absent/null). `Keeper.register_device(person: str, device: str, tokens: dict[str, str | None]) -> None` stores exactly those five keys (missing → None). `_forget_token` sets a gone `leaving_start_token`/`leaving_token`/`notify_token` to None (a gone `start_token` still deletes the device).

- [ ] **Step 1: Write the failing tests:** `test_device_route_keeps_new_tokens` (PUT with all five → the state's device record has all five); `test_device_route_refuses_bad_notify_token` (`notify_token: "xyz"` → 400 `notify_token is a hex push token`); `test_gone_notify_token_cleared` (`_forget_token(notify)` leaves the device with `notify_token: None`).
- [ ] **Step 2: Run** `/opt/homebrew/bin/pytest apps/coffee/tests -q`. Expected: the three FAIL.
- [ ] **Step 3: Implement:** `_device` validates each optional token with one loop over the four optional names; `register_device` takes the dict.
- [ ] **Step 4: Run** the tests and `bash checks.sh --scope`. Expected: pass, clean.
- [ ] **Step 5: Commit** `coffee keeper: phones register leaving and notification tokens`.

### Task 4: The keeper's leaving message

**Files:**
- Modify: `dev.tools/apps/coffee/keeper.py` (state `leaving`, `leave`, `cancel_leaving`, `send_leaving_now`, `_leaving` called from `tick`, constants)
- Modify: `dev.tools/apps/coffee/coffee_keeper.py` (routes `("leaving", False): ("POST", "DELETE")`, `("leaving", True): ("POST",)` with rest `send` only)
- Modify: `dev.tools/apps/observability/rules/network.yaml` (`coffee-push-failing` expr `event=~"on|ready|leaving"`, title "Coffee's pushes are failing", description names the leaving message), then regenerate: `~/.venvs/dev.tools/bin/python apps/observability/dashboards/standard.py`, `generate_slots.py`, `generate_home.py`
- Modify: `dev.tools/apps/coffee/spec.md` (routes, `leaving` state, metric event)
- Test: `tests/test_keeper.py`, `tests/test_coffee_keeper.py`

**Interfaces:**
- Consumes: Task 2 `_queue(..., kind)`, Task 3 token keys.
- Produces:
  - `POST /api/v1/leaving {"home_at": <unix>}` → 200 `{"send_at": <unix>, "to": "Julie"}`; 400 `home_at is a Unix time` unless `now <= home_at <= now + 12*3600`.
  - `DELETE /api/v1/leaving` → 200 `{"ok": true}` always.
  - `POST /api/v1/leaving/send` → 200 `{"ok": true}`, 404 `nothing to send` when none pending.
  - `Keeper.leave(person: str, home_at: float) -> tuple[float, str]` (send_at, to-names).
  - Push payloads (`kind`):
    - start (liveactivity, to each sender phone's `leaving_start_token`): `aps = {timestamp, event: "start", "attributes-type": "LeavingActivityAttributes", attributes: {to}, "content-state": {phase: "counting", send_at, home_at}, alert: {title: "Coffee", body: "Telling <to> in 2 minutes"}}`
    - alert (to each recipient phone's `notify_token`): `{"aps": {"alert": {"title": "Coffee", "body": "<From> left the office, home about <clock(home_at)>"}}}`
    - sent (liveactivity, to `leaving_token`): `event: "update"`, content-state `phase: "sent"`, `dismissal-date: now + 300`
    - end (cancel, replace or stale): `event: "end"`, `dismissal-date: now`
  - Recipients: `LEAVING_TO_SELF = True` → `[person]`; else every person in `devices` but the sender. `to` = their names joined with " and ".
  - Metrics: events `leaving` (the alert) and `leaving-card` (card pushes) in `coffee_push_total`; `PUSH_EVENTS` gains both. No recipient notify token → count `("leaving", "failed")` once.

- [ ] **Step 1: Write the failing tests** (fake clock and fake push, as the pot tests do):
  - `test_leave_starts_card_and_sends_after_two_minutes`: `leave("Tom", t+1800)` → one `alert`-free start push with `phase: counting`, `send_at == t+120`; tick at t+119 sends nothing more; tick at t+120 sends one `alert` with body `"Tom left the office, home about " + clock(t+1800)` and one `sent` update.
  - `test_to_self_while_testing`: with `LEAVING_TO_SELF` True the alert goes to Tom's `notify_token`, not Julie's; with it patched False, to Julie's only, and `to == "Julie"`.
  - `test_cancel_sends_nothing`; `test_cancel_after_sent_is_harmless` (Review Focus 5).
  - `test_second_leave_replaces_first` (end for the old card, a new start, one alert in total) (Review Focus 2).
  - `test_pending_survives_restart` (new Keeper on the same state file sends at `send_at`) and `test_stale_pending_dropped` (restart at t+700: no alert, card ended, event logged) (Review Focus 1).
  - `test_no_notify_token_counts_failed` (Review Focus 3).
  - `test_leaving_routes` in `test_coffee_keeper.py`: POST good/bad `home_at`, DELETE, `POST /leaving/send` with and without a pending message, `POST /leaving/other` → 404.
- [ ] **Step 2: Run** `/opt/homebrew/bin/pytest apps/coffee/tests -q`. Expected: the new tests FAIL.
- [ ] **Step 3: Implement** in `keeper.py`: state `leaving: {person: {home_at, send_at, created}}` (setdefault in `_load`); `leave`, `cancel_leaving`, `send_leaving_now` under the lock, queueing pushes; `_leaving(now)` in `tick` after `_watch`; then the routes in `coffee_keeper.py`; `send_leaving_now` and `leave` call `flush_pushes` after releasing the lock, as `tick` does.
- [ ] **Step 4: Run** the tests. Expected: pass. Mutation-prove `test_leave_starts_card_and_sends_after_two_minutes` in a throwaway worktree (`LEAVING_DELAY = 0` → FAIL).
- [ ] **Step 5: Update the rule and regenerate** (files above); `/opt/homebrew/bin/pytest apps/observability/tests/test_alert_facts.py -q` and `bash checks.sh --scope`. Expected: pass, clean.
- [ ] **Step 6: Commit** `coffee keeper: leaving the office, a countdown then a notification`.

### Task 5: The countdown card and its buttons (coffee.ios)

**Files:**
- Create: `Shared/LeavingActivity.swift` (`LeavingActivityAttributes`, `LeavingText`)
- Create: `Shared/LeavingIntents.swift` (`CancelLeavingIntent`, `SendLeavingNowIntent`: `LiveActivityIntent`, `isDiscoverable = false`, work under `#if !WIDGETS`)
- Create: `Coffee/Leaving.swift` (`enum Leaving { leave(homeAt:_:), cancel(_:), sendNow(_:) }`)
- Create: `CoffeeWidgets/LeavingActivityView.swift`; Modify: `CoffeeWidgets/CoffeeWidgets.swift` (add to the bundle)
- Test: `CoffeeTests/LeavingTests.swift`

**Interfaces:**
- Consumes: Task 4's routes and content-state.
- Produces: `struct LeavingActivityAttributes: ActivityAttributes { let to: String; struct ContentState: Codable, Hashable { var phase: String; var sendAt: Double; var homeAt: Double } }` with coding keys `send_at`, `home_at`. `Leaving.leave(homeAt: Date, _ api: CoffeeAPI) async throws -> Date` (the keeper's `send_at`). `LeavingText.headline(phase:to:)` → "Telling Julie" / "Julie knows"; `LeavingText.home(_ date: Date)` → "Home about 5:40" (via `Clock.time`).

- [ ] **Step 1: Write the failing tests:** `contentStateDecodesTheKeepersPayload` (`{"phase":"counting","send_at":1796238120,"home_at":1796239800}`); `headlines` (counting/sent wording above); `leaveSendsHomeAt` (POST `/api/v1/leaving` body `{"home_at": 1796239800}`, returns `send_at` 1796238120); `cancelDeletes`; `sendNowPosts` (`POST /api/v1/leaving/send`). Use `Stub` and `FakeTokens` as `LiveActivityTests` does.
- [ ] **Step 2: Run** the coffee.ios test command (CLAUDE.md). Expected: build FAILS on the missing types.
- [ ] **Step 3: Implement** the types; the card view shows `LeavingText.headline`, `Text(timerInterval:)` to `sendAt` while counting, `LeavingText.home`, and `Button(intent:)` Cancel / Send now (hidden once sent); Dynamic Island compact shows the countdown. The intents call `Leaving.cancel`/`sendNow` with `.live` and end the local cards of this type on Cancel.
- [ ] **Step 4: Run** the tests. Expected: all pass, no warnings in our files.
- [ ] **Step 5: Commit** (coffee.ios, branch `leaving`) `Leaving: the countdown card and its buttons`.

### Task 6: Tokens and notification permission

**Files:**
- Modify: `Coffee/Pushes.swift` (`Pushes.register` takes all tokens; `PushTokens` follows `Activity<LeavingActivityAttributes>` start and card tokens and the notify token)
- Modify: `Coffee/CoffeeApp.swift` (`@UIApplicationDelegateAdaptor` with `didRegisterForRemoteNotificationsWithDeviceToken` → `PushTokens.shared.notify(_:)`; after sign-in, `UNUserNotificationCenter.requestAuthorization(options: [.alert])` then `registerForRemoteNotifications()`)
- Test: `CoffeeTests/LiveActivityTests.swift` (update the two register tests)

**Interfaces:**
- Consumes: Task 3's body keys.
- Produces: `struct PushTokenSet { var start: Data; var activity, leavingStart, leaving, notify: Data? }`; `Pushes.register(device: String, tokens: PushTokenSet, _ api: CoffeeAPI) async throws` sends only present keys, snake_case.

- [ ] **Step 1: Update the failing tests:** `registerSendsTokens` expects `["start_token":"ab01","activity_token":"0f","leaving_start_token":"0a","leaving_token":"0b","notify_token":"0c"]`; `registerWithoutAnActivitySendsTheStartTokenOnly` unchanged in meaning.
- [ ] **Step 2: Run** the tests. Expected: FAIL to build (signature).
- [ ] **Step 3: Implement** as in Interfaces; `PushTokens.send()` builds the set from what it holds.
- [ ] **Step 4: Run** the tests. Expected: pass. Mutation: drop the `notify_token` coding key → `registerSendsTokens` FAILS.
- [ ] **Step 5: Commit** `Leaving: register the card and notification tokens; ask for notifications`.

### Task 7: Offices, home and the exit (coffee.ios)

**Files:**
- Create: `Coffee/Places.swift` (`struct Place: Codable, Equatable { var latitude, longitude: Double }`, `final class PlaceStore` in UserDefaults key `places`: `offices: [Place]`, `home: Place?`)
- Create: `Coffee/LeaveWatcher.swift` (`@MainActor final class LeaveWatcher`: one `CLMonitor("coffee-places")`, a `CLCircularGeographicCondition` of radius 150 per office (ids `office-<n>`), started at launch in `CoffeeApp.init` when an office exists; on an `.unsatisfied` office event calls `onLeave`)
- Create: `Coffee/LeaveFlow.swift` (`enum LeaveFlow { static func run(store:, travel: (Place) async throws -> TimeInterval, api:, now:, notifyFailure: (String) -> Void) async }`)
- Modify: `Coffee/AccountView.swift` (section "Leaving the office": "This is an office" (adds the current location; asks for Always location the first time), "N offices" with swipe-to-delete, "This is home")
- Modify: `project.yml` (`INFOPLIST_KEY_NSLocationWhenInUseUsageDescription`, `INFOPLIST_KEY_NSLocationAlwaysAndWhenInUseUsageDescription`: "Coffee tells Julie when you leave the office. Your offices stay on this phone.")
- Test: `CoffeeTests/LeavingTests.swift`

**Interfaces:**
- Consumes: Task 5 `Leaving.leave(homeAt:_:)`.
- Produces: `LeaveFlow.run`: no home → `notifyFailure("Couldn't tell Julie you're leaving")`, no keeper call; travel error → same; else `Leaving.leave(homeAt: now + travel)`, a keeper error → same notification. The live `travel` uses `MKDirections` from `MKMapItem.forCurrentLocation()` to home, `expectedTravelTime`. The failure notification is a local `UNNotificationRequest`.

- [ ] **Step 1: Write the failing tests:** `placesPersist` (add two offices and a home to a `PlaceStore` on a test `UserDefaults` suite; a new store reads them back; delete one); `leaveFlowSendsArrival` (travel 1680 s, now 1796238000 → POST body `home_at` 1796239680); `leaveFlowWithoutHomeTellsTom` (no request; failure text as above) (Review Focus 4); `leaveFlowWhenMapsFailsTellsTom`; `leaveFlowWhenKeeperFailsTellsTom` (503).
- [ ] **Step 2: Run** the tests. Expected: build FAILS.
- [ ] **Step 3: Implement** the files; `LeaveWatcher` is thin glue (not unit-tested: CLMonitor needs a device) and calls `LeaveFlow.run` with the live pieces.
- [ ] **Step 4: Run** the tests. Expected: all pass, no warnings in our files.
- [ ] **Step 5: Commit** `Leaving: offices and home, and telling the keeper on an exit`.

### Task 8: Ship to Tom for tomorrow's test

- [ ] **Step 1:** SendMessage "ECHO - Ops" BEFORE any change: the push of dev.tools (Worker deploy), `deploy nas` (keeper restart), `deploy rpi --restart grafana` + `install_dispatch_rpi.sh` (rule change), the TestFlight upload, with real start times and the expected alerts (none).
- [ ] **Step 2:** Push dev.tools; check the Worker run once (it changes the Worker): unsigned `POST /push` → 401.
- [ ] **Step 3:** `deploy nas`, `deploy rpi --restart grafana`, `bash apps/observability/install/install_dispatch_rpi.sh`, `deploy all --check` → clean on all three.
- [ ] **Step 4:** `scripts/testflight.sh` from the `leaving` branch → build to `beta` only.
- [ ] **Step 5:** Tom: install, sign in, allow notifications and Always location, mark home, then each office as he visits it. The test: leave an office; the card appears; let it run out; Tom gets "Tom left the office, home about …". Then once with Cancel.
- [ ] **Step 6:** After Tom's yes: `LEAVING_TO_SELF = False`, commit, `deploy nas` (ECHO heads-up), and add the build to the `julie` group so her phone can grant notifications.
- [ ] **Step 7:** Tell ECHO it is done; update `claude.agent/todo.md`; prune this plan once shipped.
