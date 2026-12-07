#!/bin/bash
# Screenshot the connected iPhone's lit screen into the given PNG.
# The Duo has two screens, and devicectl's default is the cover screen, which is
# off (a black image) while the phone is open; so pick the display whose backlight is on.
set -euo pipefail
out=${1:?usage: scripts/screenshot.sh <file.png>}
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
xcrun devicectl list devices --json-output "$tmp/devices.json" >/dev/null
device=$(python3 -I -c '
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    if d.get("hardwareProperties", {}).get("reality") == "physical" and d.get("connectionProperties", {}).get("tunnelState") == "connected":
        print(d["identifier"]); break
' "$tmp/devices.json")
[ -n "$device" ] || { echo "no connected iPhone" >&2; exit 1; }
xcrun devicectl device info displays --device "$device" --json-output "$tmp/displays.json" >/dev/null
display=$(python3 -I -c '
import json, sys
lit = [d["uniqueId"] for d in json.load(open(sys.argv[1]))["result"]["displays"]
       if d.get("backlightState") == "activeOn" and "integrated" in d.get("type", {})]
print(lit[0] if lit else "")
' "$tmp/displays.json")
[ -n "$display" ] || { echo "the screen is off: wake the phone" >&2; exit 1; }
xcrun devicectl device capture screenshot --device "$device" --display-unique-id "$display" --destination "$out" --quiet
echo "$out"
