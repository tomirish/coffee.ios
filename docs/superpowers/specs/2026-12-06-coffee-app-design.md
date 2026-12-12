# Coffee app design

Duet's design from the 2026-12-04/05 coffee app talks with Tom, relayed to ISAC on 2026-12-06.
The keeper's side of it is designed with the keeper, which is not in this repository.

## Why

Tom wants to learn iOS development, and coffee is the first project. The app is how Tom and Julie
make coffee, see it is hot, and set tomorrow's, without the website.

## The design (Duet)

**Look.** Apple light/dark, The Network orange as the one accent (real Grafana orange). Plain
words. Greet by name and time ("Good morning, Julie"). Icon: the cup. The website matches the app.

**Main screen.** The ring is the control (tap to make coffee or turn off), plus a labeled button
under it ("Make coffee"/"Turn off"), haptic; the ring fills orange while brewing. "Turns off at"
with -/+ 10 min whenever on; a hand-started pot defaults to 100 min; a scheduled pot is
extendable that day only. Today: on/off times only, including "Turned off at the machine"; the
full log goes to ECHO and Grafana COFFEE. Tomorrow: "Coffee tomorrow" toggle, start time, "Stays
warm until" (tomorrow only). Usual: Weekdays 4:45-8:30 AM, Weekends off. No watts in the app or
the site.

**States** (the MSS315 power plug, 10.100.10.100): Brewing, Warming, Waiting (plug on, machine
switched off at the pot; caption "Switch on the machine to brew"), Off (plug off). Keep-warm:
while drawing power, toggle the plug every 60 min to reset the machine's 100-minute hot-plate
timer; if it is switched off at the pot, stop toggling, keep the plug on, show Waiting, log it.
Open: how long the plug stays on in Waiting.

**Surfaces.** One notification, "Coffee's ready", to Tom and Julie; problems go to Tom via ECHO.
Live Activity while brewing: ready time, progress, Turn off, "10 min more" for a hand-started
pot. Tomorrow widget. Control Center "Make coffee".

**Duo.** One ArrangementView split: ring and timer primary, today and schedule secondary; check
sizes in the Duo simulator.

**Sign-in.** Sign in with Apple only, app and site; allow list Tom and Julie. Sign in once, stay
signed in, no Face ID. Account screen: each person sees and can sign out their own devices, not
each other's (2026-12-11, `docs/superpowers/plans/2026-12-11-sign-out-per-device.md`). Away from
home via Cloudflare Tunnel, no Tailscale for Julie. Later: a Cloudflare sign-in button. Apple
Developer Program active, team "Tom Irish".

## Order

1. The keeper on Duet's model (done 2026-12-06).
2. **This version:** the main screen on Tom's phone over Tailscale.
3. coffee.tomirish.net restyled to match.
4. Sign in with Apple and Julie's access through Cloudflare, with its own design and security
   review.
5. The notification, Live Activity, widget and Control Center button.

## Version 1 (2026-12-06)

The main screen: ring and button, Turns off at -/+10, Today, Tomorrow, Usual, live over the
keeper's event stream, light and dark, the house orange `#FF6D10` as the accent, the cup icon.
Calls ISAC made, open to change:

- **SwiftUI, XcodeGen.** The Xcode project is generated from `project.yml`, so the repo holds
  readable text and no project file merges.
- **Greeting without a name** until Sign in with Apple says who is holding the phone.
- **The Duo split is Apple's:** when the window is at least 640 points wide and wider than tall, a
  `UIArrangementViewController` split (UIKit, iOS 27.1) hosts the ring half and the day half;
  SwiftUI has no arrangement view. The hand-built fold layout was dropped (Tom, 2026-12-09).
- **No sign-in, no secrets:** the keeper's name is tailnet-only for now, so the app needs
  Tailscale on the phone.
- **iOS 27.1 minimum** (Tom, 2026-12-09: "Drop the old code"), for the split. Every phone on
  TestFlight needs 27.1 or later.

## Distribution (Tom, 2026-12-06)

TestFlight internal testing only, never the App Store: "the goal is never to submit this just to
have this run on my phone and julie's phone". Internal builds need no Apple review. Tom and Julie
are members of the App Store Connect team (Julie with the lowest role), and the app's record there
is "Coffee Scheduler" (renamed 2026-12-09; the home screen shows "Coffee"). `scripts/testflight.sh` builds and uploads from the Mac. A build runs
90 days, so a new one goes up before that.
