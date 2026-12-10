# Coffee's ready: Live Activity, notification and widget

Status: design, for Tom's review (2026-12-09).

## Why

When the morning pot is ready, each phone greets its owner the moment they pick it up: the
point is a small good start to the day, not a status readout (Tom, 2026-12-09). The timer and the
quick "more time" buttons come along because they are the same card.

## What it does

**Per person, a choice in the app (Account screen):** Live Activity, Notification, or Off, and an
"Only when I'm home" switch, on by default. Each phone keeps its own; both phones get it by
default (Live Activity), but a phone away from the house gets nothing, so a 9 am pot does not
light up a phone at work (Tom, 2026-12-09).

- **Live Activity.** Starts on its own when the pot turns on, for every pot: the scheduled
  morning one and one started by hand at 9 am. It shows:
  - Brewing: "☕ Brewing", Turns off at.
  - Ready (the first move from brewing to warming): "Good morning, Julie" (or Tom) and "Coffee is
    ready", time left warming, Turns off at.
  - −10 and +10 buttons the whole time, brewing included, the same moves as the app's buttons
    (the keeper's 10-minute steps; a hand-started pot defaults to 100 minutes). They work from the
    lock screen without opening the app.
  - It ends when the pot ends (plug off, or the machine switched off: Waiting).
- **Notification.** One banner at the ready moment, same words: "Good morning, Julie. Coffee is
  ready." Nothing at brewing.
- **Off.** Nothing.

```
 ☕ Brewing                     Turns off 7:55
 [ −10 ]                                [ +10 ]

 ☕ Good morning, Julie
    Coffee is ready · warm 1h 32m   Turns off 7:55
 [ −10 ]                                [ +10 ]
```

**Home screen widget.** Only while the pot is on: Brewing or Warming, and the dial with time left
(the app's dial). Quiet when off. No push and no sign-in: it plans its timeline from a snapshot
the app leaves it (the pot and the days), so the morning pot shows on time; a pot started
elsewhere shows when Coffee next runs on that phone (Tom, 2026-12-09: "Ok"; a widget refreshing
the sign-in could race the app and sign the phone out).

The greeting is the app's existing one (`Store.swift`: "Good morning, Julie", "Good evening, Tom"
by time of day), from the name the sign-in already carries (`app_metadata` person). Custom words can come later (Tom: "we can always tweak it later").

## Goals, non-goals, anti-goals

- Goal: Julie sees the greeting when she picks up her phone, without opening anything.
- Goal: adding time is one tap from the lock screen, any time the pot is on.
- Non-goals: a Control Center control (Tom: low priority; later at most an "open Coffee"
  button); custom greeting text; anything for the website.
- Anti-goals: more than one buzz per pot per person; a greeting for a pot nobody is drinking
  (an evening pot still counts: it is a pot); anything that adds a way to switch the plug on from
  outside the existing signed-in API.

## Approaches (Tom chose A, 2026-12-09)

- **A. The Worker sends the pushes.** The keeper tells the Worker when a pot turns on, becomes
  ready, changes its Turns off at, or ends; the Worker sends to Apple for each signed-in phone.
  The Apple push key is a Worker secret. Chosen: the Worker already knows who is signed in, and
  the key stays off the NAS.
- B. The keeper sends from the NAS: the key would live on the NAS, and Apple's push service
  needs HTTP/2, which the keeper's standard-library Python cannot speak.
- C. No push: the Live Activity starts only when the app is opened. Misses the point: at 6 am
  the phone is asleep and the app is not running.

## How it fits what exists

- The keeper already knows the states (`session_state`: brewing over 500 W, warming, waiting,
  off) and each pot's Turns off at, and serves `/api/v1` behind the Worker.
- The Worker (`dev.tools/apps/coffee/worker/`) verifies the app's Supabase token, names the
  person, and signs each request to the keeper (`X-Coffee-Auth`, HMAC with `KEEPER_SECRET`).
- The app keeps its Supabase session in the device keychain (`Account.swift`).

New pieces:

1. **App: register.** On sign-in and when iOS hands out new tokens, the app sends the Worker its
   choice and its tokens: the Live Activity push-to-start token, each running activity's update
   token, and the notification device token. New API route, signed in like the others.
2. **Worker: store and send.** A Cloudflare KV namespace keyed by person and device holds the
   choice and tokens. On a keeper event the Worker sends to every registered device of every
   person: push-to-start at pot on, an update at ready / Turns off change, an end at pot end; or
   one alert at ready for the Notification choice. It signs to Apple with the push key (ES256
   JWT, Web Crypto). A token Apple rejects as gone is deleted.
3. **Keeper: tell the Worker.** On the four events the keeper POSTs to a Worker route, signed with
   the same HMAC scheme in the other direction (its own label, so a keeper signature can never pass
   as a person's). Fire and forget with a short timeout; a failed send is a metric, never a
   stalled tick.
4. **App: home or away.** With "Only when I'm home" on, the app monitors one circle around the
   house with iOS region monitoring (`CLMonitor`). Crossing it wakes the app briefly; the app
   tells the Worker "home" or "away" on the same registration route. The circle stays on the
   phone; the Worker stores only home/away and when it changed, never a location. Needs location
   "Always" (one prompt). A phone never heard from, or with the permission off, counts as home:
   a missed greeting is worse than an extra one (my call).
5. **App: two extensions.** A widget extension holding the Live Activity and the home screen
   widget. Its −10 / +10 buttons are App Intents that call the existing API, which needs the
   sign-in shared with the extension through an App Group keychain.

## Constraints

- iOS 27.1 minimum (already). Push-to-start Live Activities and interactive buttons are available.
- The Apple push key is created by Tom in the Apple Developer account (admin), kept in 1Password,
  and set as a Worker secret by the deploy. A sandbox and a production environment: TestFlight
  builds use production.
- Privacy: the only location fact that leaves a phone is home or away.
- Security: no new way in. The keeper's new outbound call carries no command; the Worker's event
  route accepts only keeper-signed events and can only send pushes. Push tokens are not secrets
  but are kept per person and deleted on sign-out. The greeting carries a first name only.
- Monitoring ships with it (standing rule): the keeper counts event sends and failures; the
  Worker logs each push result; an alert when ready events fail to reach Apple.

## Left to the builder (my calls, marked)

- Ready = the first brewing → warming move held for a minute (a debounce, my call), once per pot.
- KV over a Supabase table for tokens (my call: the Worker owns it, nothing else reads it).
- Exact wording beyond the greeting; widget sizes (small and medium, my call).
- The circle's centre and radius: set from the phone at home in the app, radius about 150 m
  (my call; iOS needs at least ~100 m to be reliable).
- Order of work: widget first (no push, no key), then the sender and Live Activity, then the
  notification choice and home/away.
