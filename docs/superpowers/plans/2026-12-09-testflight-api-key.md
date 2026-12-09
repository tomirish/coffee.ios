# Plan: TestFlight uploads with an App Store Connect API key

Status: draft for review (2026-12-09). Todo: "TestFlight uploads stop needing Tom's Xcode sign-in".

## Why

`scripts/testflight.sh` uploads with the Apple account Xcode is signed in to. That sign-in
lapsed three times in five days (2026-12-05 to 12-09), and each time the upload failed with
"App Store Connect access for A5G72P85PQ is required" until Tom signed in again. An App Store
Connect API key does not expire until revoked, so uploads stop depending on that sign-in. It is
also the blocker for unattended re-uploads (backlog plan section 1).

## 1. Docs: how it is meant to work

- `README.md`: "`scripts/testflight.sh` from a clean `main`", internal testing only.
- `scripts/testflight.sh` header: signed "through the Apple account Xcode is signed in to".
- `scripts/export-options.plist`: `app-store-connect`, `upload`, automatic signing, team
  A5G72P85PQ.

## 2. Live check (read-only, done 2026-12-09)

- Archive and export both pass `-allowProvisioningUpdates` and nothing else, so both lean on the
  Xcode account: the archive for the development profile, the export for the distribution
  certificate (cloud-managed under automatic signing) and the upload.
- No API key exists in 1Password (`dev.tools/docs/vault_catalog.md` has no App Store Connect item).

## 3. The change

**Tom, once (it creates a credential):** App Store Connect → Users and Access → Integrations →
App Store Connect API → Team Keys → generate a key, role **App Manager**. Download the `.p8`
(Apple allows one download). Make a 1Password item in ISAC named
**`App Store Connect Write - TestFlight upload key`**: the `.p8` as a file attachment named
`AuthKey.p8`, plus fields `key id` and `issuer id`, and the usual ISAC section (what it can do:
upload builds and manage TestFlight for every app on the team; tier: Write; used by:
coffee.ios `scripts/testflight.sh`; expires: never, revoke in App Store Connect).

**ISAC, in `scripts/testflight.sh`:**
- Read the key id and issuer id with `op read`; write the `.p8` with `op read --out-file` into a
  `mktemp -d` folder (mode 700), removed by an `EXIT` trap. The key is on disk only for the
  minutes of the run.
- Pass `-authenticationKeyPath`, `-authenticationKeyID` and `-authenticationKeyIssuerID` to both
  `xcodebuild archive` and `xcodebuild -exportArchive`, next to `-allowProvisioningUpdates`.
- Put `/opt/homebrew/bin` on PATH inside the script (today the run needs it from the caller,
  for `xcodegen` and `op`).
- Fail early, with the item's name, if `op read` fails, before anything is built.

## 4. Tests

- `shellcheck scripts/testflight.sh`.
- The real test is the pending upload: Tom signs **out** of Xcode → Settings → Accounts first,
  so a pass proves the key alone did it. Then `scripts/testflight.sh`, and the build shows up in
  TestFlight for Julie's phone.
- Check the temp folder is gone after the run, and after a run stopped with Ctrl-C.

**Risk to check in that run:** cloud-managed distribution signing may refuse an App Manager key
(Apple ties it to the Admin role or a granted permission). If the export says so, the fallback
keeps the key at App Manager: Tom makes one Apple Distribution certificate in Xcode → Settings →
Accounts → Manage Certificates, which then lives in the Mac's keychain, and the key only uploads
and fetches profiles. An Admin-role key is the last resort, and would be stored outside ISAC as
an admin credential.

## 5. ECHO

Nothing ECHO watches changes: the script runs by hand on the Mac, and no unit, launch agent,
watched file or alert is added. No heads-up or ledger entry needed; the "done" is a one-line
note when the plan closes.

## 6. Docs cleanup

- `scripts/testflight.sh` header: say it signs with the API key from 1Password.
- `README.md`: name the 1Password item and that no Xcode sign-in is needed.
- `dev.tools/docs/vault_catalog.md`: a row for the new item.
- Backlog plan section 1: drop the "signing unattended" blocker, keep the launch-agent question
  (a launch agent may not reach `op` without the service account).
- Close this todo and the pending upload item; prune this plan.
