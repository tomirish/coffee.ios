# Coffee

[![CI](https://github.com/tomirish/coffee.ios/actions/workflows/ci.yml/badge.svg)](https://github.com/tomirish/coffee.ios/actions/workflows/ci.yml)

An iPhone app for our kitchen coffee machine. The machine sits on a smart plug run by the coffee
keeper, a small service on our home server that makes the morning's coffee on schedule and keeps
it warm. The app talks to the keeper's `/api/v1`, the same API the coffee website uses.

- **The ring** is the control: tap to make coffee or turn it off. It shows Brewing, Warming,
  Waiting (the machine was switched off at the pot) or Off, live.
- **Turns off at**, 10 minutes earlier or later.
- **Today**: when it went on and off. **Tomorrow**: on or off, start time and how long it
  stays warm. **Usual**: the weekday times.

Light and dark, one orange accent. On the iPhone Duo opened wide and held sideways, the ring and the day sit side
by side, through Apple's split (`UIArrangementViewController`). Needs iOS 27.1 or later.

## Signing in

Sign in with Apple, once; the app stays signed in. Accounts are our family's own (a Supabase
project); which apps each person may use is set in their account, and the coffee Worker in front
of the keeper checks it on every request. The person button next to the greeting opens Account:
"This iPhone" signs out here, and "Other devices" lists your other sign-ins by name and the day
last used, each with Sign out, plus "Sign out of all other devices" for a lost phone. Each person
sees only their own devices; a device signed out from another stops working within the hour. The
list comes from the accounts' own functions in `supabase/`. No Tailscale is needed on the phone.

## Siri and Shortcuts

Three actions, ready with no setup, that do what the screen does:

- **"Make coffee in Coffee"**
- **"Turn off coffee in Coffee"**
- **"Coffee tomorrow in Coffee"**: Siri asks what time, and the usual end stays.

Siri answers with what happened, or the keeper's own words when it couldn't (for example
"Coffee is already on"). They use the app's sign-in, and work with the phone locked.

## Widget

A home screen widget, small or medium, shows the pot while it's on: Brewing or Warming, the
app's dial and Turns off at. When the pot is off it shows the next scheduled coffee. It never signs
in or fetches: it plans from a snapshot of the pot and the schedule that the app leaves in the
App Group `group.net.tomirish.coffee`. So the morning pot shows on time, and a pot started from
the other phone shows the next time Coffee runs on this one. Signing out clears it.

## Coffee's ready

Each phone chooses, on the Account screen, how a pot reaches it: a **Live Activity** (the
default: the card on the lock screen from brewing to the end), one silent **Notification** at
ready ("Good morning, Julie", "Coffee is ready"), or **Off**. "Only when I'm home", on by default,
keeps it to the phones at the house: with a Home set and location "Always", the app watches a
circle around Home and tells the keeper only whether the phone is away, never where it is. A phone
with no Home, or without "Always", counts as home.

## Build and run

Needs Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
The Xcode project is generated from `project.yml` and not committed.

```sh
xcodegen                     # writes Coffee.xcodeproj
open Coffee.xcodeproj        # run on a simulator or a plugged-in iPhone
```

Tests (Swift Testing), on a simulator:

```sh
xcodebuild test -project Coffee.xcodeproj -scheme Coffee -destination 'platform=iOS Simulator,name=iPhone Duo'
```

To put a new build on our phones: `scripts/testflight.sh` from a clean checkout. It goes to
TestFlight internal testing only; the app is never submitted to the App Store. Two tester groups
(2026-12-09): `beta` (Tom) gets every build at once; `julie` gets only a build added to it by hand,
once Tom has tried it, so a branch build can go to Tom's phone alone. No Xcode sign-in
is needed: it uploads with the App Store Connect API key in 1Password (`App Store Connect Write -
TestFlight upload key`) and signs with the Apple Distribution certificate in the Mac's keychain
and the `Coffee App Store` profile, both expiring 2027-12-09. Each successful upload writes
`~/.local/share/coffee/testflight-last-upload`, which the network's monitoring reads to warn at
75 days, before the build stops opening at 90, and 30 days before the signing expires. When that
alert fires, ask ISAC for a new upload: the build number is the upload time, so the same commit
can go up again.

## Layout

| Path | What |
|---|---|
| `Coffee/API.swift` | The keeper's API: requests, the live event stream |
| `Coffee/Store.swift` | The app's state and actions; leaves the widget its snapshot |
| `Shared/` | Built into the app and the widget: the models, time formatting, the dial's fill, the snapshot and the widget's timeline |
| `CoffeeWidgets/` | The home screen widget |
| `Coffee/ContentView.swift` | The screen |
| `Coffee/Account.swift` | Who is signed in: the session, its renewal, the Keychain |
| `Coffee/SignInView.swift`, `Coffee/AccountView.swift` | Sign in with Apple; Coffee's ready, the places, signing out here or on your other devices |
| `Coffee/Sessions.swift` | Your sign-ins: list, name and end them |
| `supabase/` | The accounts' own-sessions functions: the migration and its SQL test |
| `Coffee/Intents.swift` | Siri and Shortcuts |
| `Coffee/Ready.swift` | Coffee's ready: this phone's choice, "Only when I'm home", when it counts as away |
| `Coffee/PlaceWatcher.swift` | Watches the office and home circles (leaving the office, home or away) |
| `CoffeeTests/` | Tests |
| `docs/superpowers/specs/` | Design |
