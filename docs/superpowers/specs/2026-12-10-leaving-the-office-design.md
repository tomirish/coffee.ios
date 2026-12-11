# Leaving the office: a push to Julie, not a text

Designed with Tom 2026-12-10. Decision log: `claude.agent` decisions.md, 2026-12-10, "Leaving the
office lives in Coffee".

## Why

When Tom leaves any of his four offices, an iOS Shortcut texts Julie "leaving the office now,
home at <ETA>". She wants to know when he is on his way home, but not by a daily text, and today
she gets false alerts: a lunch trip, or a day visiting several offices, texts her each time he
leaves one. Tom wants to tell her when he leaves (not when he is nearly home), see it on CarPlay,
and stop a wrong one without counting on Siri.

## What it does

1. **Tom leaves an office.** The Work Focus turns off; his Shortcut works out the drive home as
   today and, in place of Messages, runs Coffee's "Leaving" action with that arrival time.
2. **A card on Tom's phone, shown on CarPlay too.** "Telling Julie in 1:58 · home about 5:40",
   counting down two minutes, with **Cancel** and **Send now** on the phone's lock screen and
   Dynamic Island. CarPlay shows the same card without buttons (iOS disables them there).
3. **Doing nothing sends it.** At the end of the countdown Julie gets a Coffee notification:
   "Tom left the office, home about 5:40". The card changes to "Julie knows · home about 5:40" and
   clears itself after five minutes.
4. **Cancel stops it.** Nothing reaches Julie; the card goes. Send now sends at once.
5. **Stage 2, CarPlay app.** Coffee becomes a CarPlay "driving task" app: one screen with the
   countdown and real **Cancel** / **Send now** buttons on the car's display.

```
Phone lock screen                      CarPlay (stage 1)
┌───────────────────────────────┐      ┌──────────────────────────┐
│ Telling Julie in 1:58         │      │ Telling Julie in 1:58    │
│ Home about 5:40               │      │ Home about 5:40          │
│  [ Cancel ]      [ Send now ] │      └──────────────────────────┘
└───────────────────────────────┘
```

## Goals, non-goals, anti-goals

- Goal: Julie hears once when Tom is really on his way, with his arrival time, and no text.
- Goal: stopping a wrong one is one tap; on CarPlay (stage 2), a tap on the car's screen.
- Non-goals: an arrival time that updates during the drive; telling her on arrival or when he is
  close (Tom: "I want to tell her when I leave"); a time-of-day rule (Tom travels between offices
  at any hour); Siri as the way to cancel (Tom: "I don't love counting on Siri").
- Anti-goals: a message Tom did not let through (the countdown must be visible before it sends);
  any location leaving Tom's phone (only the arrival time does); a second app on two phones.

## Approaches considered

- **Keep Messages, change the Shortcut** (ask before texting): no app work, but still a text, and
  Shortcuts cannot time out a question, so "do nothing sends it" is not possible. Rejected.
- **A new family app:** clean name and icon on CarPlay, but rebuilds sign-in, push registration,
  keeper area and monitoring that Coffee has. Rejected for now (Tom: "Inside the coffee app is good
  for now"); a rename later is cheap.
- **Countdown cancelled by Siri / sent only on a time-of-day rule / sent on reaching a ring around
  home:** each rejected by Tom (above).
- **Picked: a Coffee Live Activity with a two-minute countdown, the keeper sending, then a CarPlay
  driving-task app.** Reuses tonight's push path (keeper → Worker `/push` → Apple).

## How it fits what exists

- Coffee's keeper (dev.tools `apps/coffee/`) already holds each phone's tokens per person
  (`PUT /api/v1/devices/{id}`) and sends through the Worker's keeper-signed `POST /push`; it ticks
  every 10 s, so a send lands within 10 s of its time.
- The app already registers Live Activity tokens (`Coffee/Pushes.swift`) and runs Live Activity
  buttons as App Intents in its own process with its own sign-in (`Shared/TimeIntents.swift`).

New pieces:

1. **App: "Leaving" App Intent** (a `LiveActivityIntent`, so it can start a card from the
   background), with one parameter: the arrival time (a date) from the Shortcut. It calls
   `POST /api/v1/leaving {"home_at": …}` and starts a local `LeavingActivityAttributes` card with
   the keeper's `send_at`, registering the card's push token like the pot card.
2. **Keeper: one pending message per sender.** `POST /api/v1/leaving` stores
   `{from, home_at, send_at = now + 120}` (a new one replaces an older one); `DELETE` cancels;
   `POST /api/v1/leaving/send` sends now. At `send_at` the tick sends an alert to every other
   person's phones, then updates the sender's card to "Julie knows" with a dismissal in 5 minutes.
   State survives a keeper restart (it lives in the state file like devices).
3. **Julie's phone: notifications.** The app asks for notification permission (once, after
   sign-in) and registers its APNs device token on the same devices route (`notify_token`).
4. **Worker: `/push` gains `type: "alert"`** (topic `net.tomirish.coffee`, `apns-push-type: alert`),
   still accepted only with the keeper's signature.
5. **Shortcut:** Tom swaps the Messages step for Coffee's "Leaving" action. Fallback: if the action
   fails (keeper unreachable), the Shortcut texts as today (my call: no worse than now).
6. **Stage 2, CarPlay:** the `com.apple.developer.carplay-driving-task` entitlement (Tom requests
   it); a `CPTemplateApplicationScene` showing one information screen: the pending message with
   Cancel / Send now, or "Nothing to send" when none is pending. Same App Intents underneath.

## Constraints

- **Security:** no new public path: `/api/v1/leaving` goes through the existing signed `/api/v1` on
  `coffee-api.tomirish.net`. Widening `/push` from Live Activity pushes to alerts needs Tom's
  explicit yes (the 2026-12-10 decision approved Live Activity pushes only); it stays keeper-signed.
  A person can only message the other people signed in to Coffee (today: Tom and Julie).
- **Privacy:** only the arrival time leaves Tom's phone; no office name, no location.
- **Monitoring ships with it:** `coffee_push_total{event="leaving"}`; `coffee-push-failing` widens
  to include it, so a message that cannot reach Apple alerts.
- **Apple:** a TestFlight build uses production APNs, as the pot card does. CarPlay needs the
  entitlement on Coffee's App ID and a regenerated profile.

## Left to the builder (my calls, marked)

- Two minutes for the countdown (Tom: "a minute or two"; my call: two).
- Any signed-in person can use "Leaving"; it goes to everyone else (my call: Julie may want it too).
- Card wording beyond the lines above; "Julie" is the recipient's first name from the keeper.
- A pending message older than 10 minutes is dropped (my call: a stuck one never sends late).
- Order: stage 1 (keeper, Worker, app, Tom's Shortcut, Julie's permission) shipped to Tom first,
  then Julie's build; stage 2 after Apple grants the entitlement.
