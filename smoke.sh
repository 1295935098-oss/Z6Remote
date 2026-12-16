#!/bin/bash
set -euo pipefail
mkdir -p previews
failures=0
xcrun swiftc check-frame.swift -o /tmp/check-frame
xcrun simctl list devices available -j > /tmp/devices.json
xcodebuild -project OpenZCine/ios/Runner.xcodeproj -scheme Runner -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath "$PWD/dd" CODE_SIGNING_ALLOWED=NO ENABLE_USER_SCRIPT_SANDBOXING=NO ONLY_ACTIVE_ARCH=YES ARCHS="$(uname -m)" COMPILER_INDEX_STORE_ENABLE=NO SWIFT_COMPILATION_MODE=wholemodule SWIFT_OPTIMIZATION_LEVEL=-Onone build
for kind in iPhone iPad; do
  id=$(python3 -c 'import sys,json;print(next(d["udid"] for k,v in json.load(open("/tmp/devices.json"))["devices"].items() if "iOS-" in k for d in v if d["name"].startswith(sys.argv[1])))' "$kind")
  xcrun simctl boot "$id" || true
  xcrun simctl bootstatus "$id" -b
  xcrun simctl install "$id" dd/Build/Products/Debug-iphonesimulator/Runner.app
  for view in normal ZC_DEMO_CAMERA_LIST ZC_DEMO_AUTOSTART ZC_DEMO_OPEN_SETTINGS ZC_DEMO_SAVED_PATHS; do
    echo "Starting $kind $view"
    launch=$(env SIMCTL_CHILD_ZC_DEMO_CPU_FEED=1 "SIMCTL_CHILD_$view=1" xcrun simctl launch --terminate-running-process "$id" org.z6remote.openzcine.zh -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN)
    echo "$launch"
    pid="${launch##* }"
    ready=0
    for delay in 25 15 20 30 45; do
      sleep "$delay"
      xcrun simctl io "$id" screenshot "previews/$kind-$view.png"
      if ! kill -0 "$pid" 2>/dev/null; then
        echo "::error::$kind $view exited before inspection"
        find "$HOME/Library/Logs/DiagnosticReports" -name 'Runner*.ips' -exec head -c 6500 {} \; 2>/dev/null || true
        break
      fi
      # A blank launch frame with only the home bar compresses to 60–80 KB.
      # Also sample the middle of the display so the bar cannot pass the test.
      if /tmp/check-frame "previews/$kind-$view.png"; then
        sleep 3
        if kill -0 "$pid" 2>/dev/null; then ready=1; fi
        break
      fi
      echo "The simulator has not presented content yet. Waiting for another frame."
    done
    if [[ "$ready" != 1 ]]; then
      echo "::error::No running Chinese UI captured for $kind $view"
      failures=$((failures + 1))
    fi
  done
  xcrun simctl shutdown "$id"
done
test "$failures" -eq 0
