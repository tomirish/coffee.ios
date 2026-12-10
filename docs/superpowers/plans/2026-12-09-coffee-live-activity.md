# Coffee Live Activity (stage 2 of "Coffee's ready") Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When a pot turns on, each signed-in phone gets a Live Activity on its own, with no app
open: "☕ Brewing", then "Good morning, <name>" / "Coffee is ready" with time left, −10 / +10
buttons the whole time, gone when the pot ends.

**Architecture:** The keeper (NAS) watches its own session and, on four events (on, ready, Turns
off at changed, ended), asks the coffee Worker to push. The Worker holds the Apple push key and
sends to Apple (APNs, ES256 JWT). The phones' push tokens live in the keeper's state, registered
through an ordinary signed API call, so the Worker stays stateless. The −10 / +10 buttons are
`LiveActivityIntent`s, which iOS runs inside the app's own process, so they use the app's one
sign-in: nothing is shared with the extension.

**Tech Stack:** Swift 6, ActivityKit, WidgetKit, App Intents (coffee.ios); Python stdlib
(dev.tools `apps/coffee/keeper.py`, `coffee_keeper.py`); Cloudflare Worker JS (`apps/coffee/worker/`).

**Spec:** `docs/superpowers/specs/2026-12-09-coffee-ready-design.md`. Stage 1 (widget) is on branch
`widget`; this plan builds on it.

## Changes to the spec (for Tom's review, marked as my calls)

- **Tokens in the keeper, not Worker KV.** Registration is one more signed `/api/v1` call, so the
  person comes from the existing check; the keeper already keeps state on the NAS. The Worker gets
  no storage and no new Cloudflare resource.
- **No shared sign-in for the extension.** `LiveActivityIntent` runs in the app's process (iOS
  launches it in the background), so spec piece 5's App Group keychain is not needed.
- **Live Activity for both phones, no per-person choice yet.** Notification, Off and home/away
  are stage 3. Until then a phone away from home also gets the Live Activity.

## Global Constraints

- iOS 27.1; the app's bundle id `net.tomirish.coffee`; push topic
  `net.tomirish.coffee.push-type.liveactivity`; production APNs (`api.push.apple.com`), TestFlight
  builds use production.
- Greeting: `Clock.greeting(hour:name:)` ("Good morning, Julie"); first name only in a payload.
- The keeper's 10-minute steps and the existing `PUT /api/v1/session {until}` are the only way the
  buttons change anything.
- No secret in the repo, argv or a file: the push key is a Worker secret from 1Password.
- Monitoring ships with it: keeper counters `coffee_push_total{event,result}`, an alert when ready
  pushes fail.
- Keeper tests: `~/.venvs/dev.tools/bin/pytest -q apps/coffee/tests`; Worker: `node apps/coffee/worker/*_test.js`;
  app: the coffee.ios `xcodebuild test` line in its CLAUDE.md.

## Review Focus

1. A push the Worker cannot deliver (token gone, Apple down): the keeper counts it and carries on;
   a 410 from Apple deletes that token (Task 3 test `goneTokenIsForgotten`).
2. Two quick changes of Turns off at (−10 tapped twice): the activity ends on the last value
   (Task 4 test `untilChangePushesTheNewEnd`).
3. The keeper restarts mid-pot: no second "on" push for a pot already announced
   (Task 4 test `restartDoesNotReannounce`).
4. Ready only once per pot, after a minute of warming (Task 4 test `readyOncePerPotAfterAMinute`).
5. A forged push request at the Worker (bad or replayed signature, a person's signature):
   refused (Task 2 test `pushRefusesAPersonsSignature`).

---

### Task 0 (Tom, before anything is built)

- [ ] In the Apple Developer account: **Keys → +**, tick **Apple Push Notifications service
  (APNs)**, name it `Coffee push`, download the `.p8` once, save it in 1Password vault ISAC as
  `Apple Push - Coffee` with the file and a `key id` field.
- [ ] **Identifiers → net.tomirish.coffee → Push Notifications** ticked; then re-save the
  `Coffee App Store` profile.

### Task 1: Spike: the Worker can reach Apple

Prove the riskiest assumption first: a Worker `fetch` to `api.push.apple.com` (HTTP/2) works.
- [ ] Throwaway script in the scratchpad, run with `wrangler dev --remote`: send one alert push
  with the key to Tom's phone's device token (from a debug build that prints it).
- [ ] Expected: Apple answers 200 and the banner shows. If Workers cannot do it, stop and bring it
  to Tom (fallback: the keeper sends through a small HTTP/2 client on the Mac or RPi).

### Task 2: Worker `/push` route (dev.tools)

**Files:** `apps/coffee/worker/push.js` (new), `worker.js`, `push_test.js`, `README.md`.
**Interfaces:** `POST https://coffee-api.tomirish.net/push`, header `X-Coffee-Push:
<t>.<hex HMAC-SHA256(K, "push|t|sha256(body)")>` with `K = HMAC-SHA256(KEEPER_SECRET, "coffee push")`;
body `{"token": "<hex>", "type": "liveactivity", "payload": {...}}`; answers `{"apns": <status>}`.
- Tests: `pushSignsAValidJWT` (ES256 header kid/team, iat), `pushRefusesAPersonsSignature`,
  `pushRefusesStaleTime` (±60 s), `pushSendsToTheLiveActivityTopic`, `goneIsPassedBack` (410 → 410).
- Secrets: `APNS_KEY`, `APNS_KEY_ID`, `APNS_TEAM` = `A5G72P85PQ` (var).

### Task 3: Keeper: device registry and sender (dev.tools)

**Files:** `apps/coffee/keeper.py`, `coffee_keeper.py`, `apps/coffee/push.py` (new), tests, `spec.md`.
**Interfaces:** `PUT /api/v1/devices/{id}` `{start_token, activity_token?}` stores per person
(person from the signature); `DELETE` on sign-out. `push.send(token, type, payload) -> int` (POST
to the Worker, 5 s timeout, never raises).
- Tests: `registerStoresByPerson`, `signOutForgets`, `goneTokenIsForgotten`, `sendNeverRaises`,
  `pushCountsResults`.

### Task 4: Keeper: the four events (dev.tools)

**Files:** `apps/coffee/keeper.py` (a watcher called each tick), tests.
- on → push-to-start to each person's `start_token` with attributes `{name}` and content
  `{state: "brewing", until}`; ready (brewing → warming held 60 s, once per pot) → update
  `{state: "ready", until}`; until changed → update; ended → end event.
- Tests: `potOnStartsEveryPhone`, `readyOncePerPotAfterAMinute`, `untilChangePushesTheNewEnd`,
  `endEndsIt`, `restartDoesNotReannounce` (announced pot start saved in state).
- Monitoring: `coffee_push_total{event,result}`; rule `coffee-ready-push-failing` in
  `apps/observability/rules/network.yaml` with its registry claim (ECHO heads-up before deploy).

### Task 5: App: the Live Activity (coffee.ios)

**Files:** `Shared/CoffeeActivity.swift` (`ActivityAttributes`: `name`; `ContentState`: `state`,
`until`), `CoffeeWidgets/PotActivity.swift` (lock screen + Dynamic Island), `Coffee/Intents.swift`
(`MoreTimeIntent`/`LessTimeIntent: LiveActivityIntent`, calling `Store`'s 10-minute move),
`Coffee/Pushes.swift` (registers `Activity.pushToStartTokenUpdates` and each activity's
`pushTokenUpdates` through `PUT devices`), Info.plist `NSSupportsLiveActivities`.
- Tests: `contentStateDecodesTheKeepersPayload`, `greetingForReady`, `registerSendsTokens`,
  `moreTimeMovesUntilTenMinutes`.
- Look: screenshots of the lock screen card, brewing and ready, sent to Tom before TestFlight.

### Task 6: Ship

- [ ] Deploy the Worker (secrets first), `deploy nas` for the keeper, rule restart; ECHO heads-up.
- [ ] TestFlight to `beta` (Tom); Tom checks a pot; then the `julie` group.

## Docs

coffee.ios README (Live Activity), dev.tools `apps/coffee/spec.md` (devices, events, push route),
Worker README (secrets), the design spec's three calls above. Plan deleted when shipped.
