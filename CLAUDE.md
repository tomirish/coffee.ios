# coffee.ios

SwiftUI iPhone app over the coffee keeper's `/api/v1` (dev.tools `apps/coffee/spec.md`). Design:
`docs/superpowers/specs/2026-12-06-coffee-app-design.md`.

- Xcode lives at `/Applications/Xcode.app`: set `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`
  for `xcodebuild`/`xcrun` (the command-line tools are the default).
- `xcodegen` after any change to `project.yml` or after adding a file; `Coffee.xcodeproj` is
  generated and gitignored, all but its `Package.resolved`.
- Package versions are pinned in `Coffee.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`,
  the one committed file under `Coffee.xcodeproj`; builds run with `-disableAutomaticPackageResolution`, so a
  missing or stale file fails the build. To update (the weekly Package watch run fails when Supabase has a
  new release): delete that file, `xcodebuild -resolvePackageDependencies -project Coffee.xcodeproj`, run the
  tests, commit the new file.
- Test: `xcodebuild test -project Coffee.xcodeproj -scheme Coffee -destination 'platform=iOS Simulator,name=iPhone Duo' -derivedDataPath build -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO`.
- Tom's phone is an iPhone Duo (iPhone19,4). Install: build with `-destination 'id=<udid>' -allowProvisioningUpdates`,
  then `xcrun devicectl device install app` and `device process launch`. Team "Tom Irish" is in `project.yml`.
- The Duo simulator has two displays: `xcrun simctl io <sim> screenshot --display=1 <file>`.
- Screenshot the phone: `scripts/screenshot.sh <file.png>`. It captures whichever screen is lit;
  devicectl's default is the cover screen, which is black while the Duo is open.
- Public repo: no secrets or personal data in the tree. The only hostnames are the app's own
  public endpoints: `coffee.tomirish.net`, `coffee-api.tomirish.net` and the accounts' Supabase
  URL (with its publishable key, public by design).
