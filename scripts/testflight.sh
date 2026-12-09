#!/bin/bash
# Builds the app and uploads it to TestFlight with the App Store Connect API key in 1Password
# (ISAC vault), so no Xcode sign-in is needed. The build number is the upload time (UTC,
# yyyymmddHHMM), so every upload is higher than the last, a re-upload of the same commit included.
# Run from a clean checkout of main on the Mac: scripts/testflight.sh
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
export PATH="/opt/homebrew/bin:$PATH"
item="op://ISAC/App Store Connect Write - TestFlight upload key"

if [ -n "$(git status --porcelain)" ]; then
  echo "testflight: commit first, so the build matches a commit" >&2
  exit 1
fi
build=$(date -u +%Y%m%d%H%M)

keydir=$(mktemp -d)
trap 'rm -rf "$keydir"' EXIT
if ! key_id=$(op read "$item/key id") || ! issuer_id=$(op read "$item/issuer id") \
  || ! op read --out-file "$keydir/AuthKey.p8" "$item/AuthKey.p8" >/dev/null; then
  echo "testflight: cannot read \"${item#op://ISAC/}\" from 1Password" >&2
  exit 1
fi
auth=(-authenticationKeyPath "$keydir/AuthKey.p8" -authenticationKeyID "$key_id"
  -authenticationKeyIssuerID "$issuer_id")
out=build/testflight
rm -rf "$out"

xcodegen -q
xcodebuild archive -project Coffee.xcodeproj -scheme Coffee -destination generic/platform=iOS \
  -archivePath "$out/Coffee.xcarchive" -allowProvisioningUpdates "${auth[@]}" -disableAutomaticPackageResolution -quiet \
  CURRENT_PROJECT_VERSION="$build"
xcodebuild -exportArchive -archivePath "$out/Coffee.xcarchive" -exportPath "$out" \
  -exportOptionsPlist scripts/export-options.plist -allowProvisioningUpdates "${auth[@]}"
# The Mac's metrics job reads this: an alert fires 75 days on, before the build stops opening at 90.
mkdir -p "$HOME/.local/share/coffee"
date +%s > "$HOME/.local/share/coffee/testflight-last-upload"
echo "testflight: build $build uploaded; it reaches the TestFlight app once Apple has processed it"
