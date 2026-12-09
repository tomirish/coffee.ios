# Plan: the Coffee app's open todo items

**Status:** plan, 2026-12-08, written in the todo review (Tom: "anything that does not have a spec
or a plan... work on one; blockers go in the plan"). The design behind all of them is
[`../specs/2026-12-06-coffee-app-design.md`](../specs/2026-12-06-coffee-app-design.md). Built the
same day, so not here: "say why when the Worker refuses" (d8db5c8) and the review's 429 sign-out
(531c601).

## 1. TestFlight builds never expire unnoticed

A TestFlight build stops opening 90 days after upload. Two halves:

- **Record each upload, alert on age (no credential needed). Built 2026-12-09:** dev.tools
  `coffee-testflight-stale` and `coffee-signing-expiring`, from `coffee_testflight_facts.py`.
  The original note: `scripts/testflight.sh` writes
  the upload time to `~/.local/share/coffee/testflight-last-upload` after a successful export. The
  Mac's textfile job (dev.tools `mac_disk_capacity.sh`) publishes it as
  `coffee_testflight_last_upload_timestamp_seconds`; a dev.tools rule fires when it is over 75 days
  old, and when the series is missing (never recorded). Reading Apple's own build list would need
  an App Store Connect API key; the local record needs nothing and is what matters (did *we*
  upload).
- **Keep a build current: re-plan, 2026-12-09, for review.** The age alert stays the trigger;
  ISAC uploads when it fires. No scheduled job.

  **What the docs say and what is true today (checked 2026-12-09):**
  - `scripts/testflight.sh` numbers a build by commit count (`git rev-list --count HEAD`, 29
    today). Re-uploading the same commit repeats the number, and App Store Connect refuses a
    duplicate, so a refresh with nothing new to ship cannot be uploaded today. This is the one
    real bug.
  - The upload needs `op` (the API key) and the login keychain (the distribution certificate).
    No Mac launch agent reads 1Password today: the Mac's service-account token lives only in
    Tom's shell config and Claude Code's settings (dev.tools `docs/gotchas/secrets.md`). A
    scheduled job would need that token in a third place, readable by launchd, and the Mac
    awake and logged in on the day.
  - `coffee-testflight-stale` fires at 75 days, 15 before the build stops opening, and its text
    already says to run `scripts/testflight.sh`. The latest upload (12-09 01:35) predates the Duo
    layout fix (35de213), so one upload is due anyway.

  **Why not the 60-day launch agent first planned:** it spreads a live secret to a new place,
  for a job that runs about six times a year and that ISAC can do on request in minutes, with
  15 days of warning. If missed alerts ever become the problem, revisit.

  **Change (coffee.ios):** `scripts/testflight.sh` numbers each build by its upload time,
  `date -u +%Y%m%d%H%M` (for example 202612091530). That is always higher than the last, including
  a re-upload of the same commit, and it beats today's 29, so the switch is safe once. It stays a
  single integer, as `CFBundleVersion` needs, but 12 digits is past 2^31, and whether App Store
  Connect allows that is not checked yet: if the upload refuses it, use `%y%m%d%H%M` (10 digits,
  2612091530, under 2^31). The comment and README describe the new number.

  **Change (dev.tools):** the rule's description (`network.yaml`, `coffee-testflight-stale`)
  becomes "Ask ISAC to upload a new build; or run scripts/testflight.sh from a clean main in
  coffee.ios". Comment-only for the receiver; it needs `deploy rpi --restart grafana`, done only
  when no alert is waiting for its RESOLVED.

  **Tests:** coffee.ios has no tests for scripts (none exist for `testflight.sh` or
  `screenshot.sh`), and the change is one line. The proof is the live upload. dev.tools: the
  rule suites (`test_alert_facts.py` and others) run in `checks.sh --scope`.

  **Live test (end to end):** run `scripts/testflight.sh` on main (with the Duo fix). It passes
  when the upload succeeds with a date build number, `testflight-last-upload` is updated, and
  the build shows in the TestFlight app on Tom's phone. **Cost: Apple emails Tom and Julie "ready
  to test"** unless they have turned that off first (the plan in
  `docs/superpowers/plans/2026-12-09-testflight-emails.md`). Tom says when.

  **ECHO:** heads-up before the upload. `coffee_testflight_last_upload_timestamp_seconds` jumps to
  now: expected, and no alert. The Grafana restart for the rule text is announced, timed, and has
  nothing waiting to resolve. Nothing to put in the ledger: no watched file changes on the RPi or
  NAS. "Done" afterward.

  **Docs:** README's TestFlight section (build number, and "ask ISAC when the alert fires"); the
  design spec if it names the build number; `testflight.sh`'s header comment; this section is
  pruned and the todo closed once the live test passes.

## 2. Xcode's "Update to recommended settings"

Done 2026-12-09: the five settings where the project differed from Xcode 27.2's new-project
template are in `project.yml` (`settings.base`), and `options.xcodeVersion: "27.2"` writes
`LastUpgradeCheck = 2720`. The build and all 26 tests pass. **Left:** Tom opens the project in
Xcode and checks the warning is gone; anything it still lists goes into `project.yml` the same way.

## 5. App extras: "Coffee's ready", Live Activity, Tomorrow widget, Control Center

Tom wants push notifications and Live Activities next, designed with him first (2026-12-06). What
the design has to settle:

- **Push needs a sender.** The keeper knows when coffee is ready; Apple push needs an APNs key
  (Apple Developer, admin) and a sender. The Worker is the natural sender (it already holds the
  app's identity); the keeper would tell the Worker, never Apple directly.
- **A Live Activity** for a brew in progress (started, ready at, off at) can be updated by push
  too, the same sender.
- **The widget and Control Center control** need no server: they read the API with the app's
  sign-in, which means sharing the session through an App Group keychain.

**Blocker:** the design session with Tom; the APNs key (Tom, Apple Developer).
