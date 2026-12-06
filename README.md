# Coffee

[![CI](https://github.com/tomirish/coffee.ios/actions/workflows/ci.yml/badge.svg)](https://github.com/tomirish/coffee.ios/actions/workflows/ci.yml)

An iPhone app for our kitchen coffee machine. The machine sits on a smart plug run by the coffee
keeper (in `tomirish/dev.tools`, `apps/coffee`), which makes the morning's coffee on schedule and
keeps it warm. The app talks to the keeper's `/api/v1`, the same API the website uses.

- **The ring** is the control: tap to make coffee or turn it off. It shows Brewing, Warming,
  Waiting (the machine was switched off at the pot) or Off, live.
- **Turns off at**, 10 minutes earlier or later.
- **Today**: when it went on and off. **Tomorrow**: on or off, start time and how long it
  stays warm. **Usual**: the weekday times.

Light and dark, one orange accent. On the iPhone Duo opened wide, the ring and the day sit side
by side.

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

To put a new build on our phones: `scripts/testflight.sh` from a clean `main`. It goes to
TestFlight internal testing only; the app is never submitted to the App Store.

For now the app reaches the keeper at `https://coffee.tomirish.net` over Tailscale. Sign in
with Apple and access from anywhere come later.

## Layout

| Path | What |
|---|---|
| `Coffee/API.swift` | The keeper's API: models, requests, the live event stream |
| `Coffee/Store.swift` | The app's state and actions; time formatting |
| `Coffee/ContentView.swift` | The screen |
| `CoffeeTests/` | Tests |
| `docs/superpowers/specs/` | Design |
