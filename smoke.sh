#!/bin/bash
set -euo pipefail
mkdir -p previews
xcrun simctl list devices available -j > /tmp/devices.json
xcodebuild -scheme Z6Remote -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath build CODE_SIGNING_ALLOWED=NO -quiet build
for kind in iPhone iPad; do
  id=$(python3 -c 'import sys,json;print(next(d["udid"] for k,v in json.load(open("/tmp/devices.json"))["devices"].items() if "iOS-" in k for d in v if d["name"].startswith(sys.argv[1])))' "$kind")
  xcrun simctl boot "$id" || true
  xcrun simctl bootstatus "$id" -b
  xcrun simctl install "$id" build/Build/Products/Debug-iphonesimulator/Z6Remote.app
  for tab in 0 1 3; do
    xcrun simctl launch --terminate-running-process "$id" org.z6remote.mobile -previewTab "$tab"
    sleep 4
    xcrun simctl io "$id" screenshot "previews/$kind-$tab.png"
  done
  xcrun simctl shutdown "$id"
done
