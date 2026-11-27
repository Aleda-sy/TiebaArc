#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DEVICE_ID="$(xcrun simctl list devices available --json | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
iphones = [d for runtime, entries in devices.items() for d in entries
           if d.get("isAvailable") and "iPhone" in d.get("name", "")]
if not iphones:
    raise SystemExit("No available iPhone Simulator found")
booted = next((d for d in iphones if d.get("state") == "Booted"), None)
print((booted or iphones[0])["udid"])
')"

DEVICE_STATE="$(xcrun simctl list devices available --json | DEVICE_ID="$DEVICE_ID" python3 -c '
import json, os, sys
udid = os.environ["DEVICE_ID"]
for entries in json.load(sys.stdin)["devices"].values():
    for device in entries:
        if device.get("udid") == udid:
            print(device.get("state", ""))
            raise SystemExit
raise SystemExit("Selected Simulator disappeared from available devices")
')"

if [[ "$DEVICE_STATE" != "Booted" ]]; then
  xcrun simctl boot "$DEVICE_ID"
fi
xcrun simctl bootstatus "$DEVICE_ID" -b

echo "Running offline XCTest on dynamically selected iPhone Simulator $DEVICE_ID"
xcodebuild \
  -project TiebaArc.xcodeproj \
  -scheme TiebaArc \
  -quiet \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" \
  -parallel-testing-enabled NO \
  -skip-testing:TiebaArcTests/NetworkSmokeTests \
  CODE_SIGNING_ALLOWED=NO \
  test
