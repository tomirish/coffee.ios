#!/bin/bash
# Builds the app and uploads it to TestFlight, signed through the Apple account Xcode is signed
# in to. The build number is the commit count on main, so every upload is higher than the last.
# Run from a clean checkout of main on the Mac: scripts/testflight.sh
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

if [ -n "$(git status --porcelain)" ]; then
  echo "testflight: commit first, so the build matches a commit" >&2
  exit 1
fi
build=$(git rev-list --count HEAD)
out=build/testflight
rm -rf "$out"

xcodegen -q
xcodebuild archive -project Coffee.xcodeproj -scheme Coffee -destination generic/platform=iOS \
  -archivePath "$out/Coffee.xcarchive" -allowProvisioningUpdates -disableAutomaticPackageResolution -quiet \
  CURRENT_PROJECT_VERSION="$build"
xcodebuild -exportArchive -archivePath "$out/Coffee.xcarchive" -exportPath "$out" \
  -exportOptionsPlist scripts/export-options.plist -allowProvisioningUpdates
echo "testflight: build $build uploaded; it reaches the TestFlight app once Apple has processed it"
