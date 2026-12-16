#!/bin/bash
set -euo pipefail
mkdir -p previews
xcrun simctl list devices available -j > /tmp/devices.json
xcodebuild -project OpenZCine/ios/Runner.xcodeproj -scheme Runner -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath "$PWD/dd" CODE_SIGNING_ALLOWED=NO ENABLE_USER_SCRIPT_SANDBOXING=NO ONLY_ACTIVE_ARCH=YES ARCHS="$(uname -m)" COMPILER_INDEX_STORE_ENABLE=NO SWIFT_COMPILATION_MODE=wholemodule SWIFT_OPTIMIZATION_LEVEL=-Onone build
for kind in iPhone iPad; do
  id=$(python3 -c 'import sys,json;print(next(d["udid"] for k,v in json.load(open("/tmp/devices.json"))["devices"].items() if "iOS-" in k for d in v if d["name"].startswith(sys.argv[1])))' "$kind")
  xcrun simctl boot "$id" || true
  xcrun simctl bootstatus "$id" -b
  xcrun simctl install "$id" dd/Build/Products/Debug-iphonesimulator/Runner.app
  for view in normal ZC_DEMO_CAMERA_LIST ZC_DEMO_AUTOSTART ZC_DEMO_SAVED_PATHS; do
    env SIMCTL_CHILD_ZC_DEMO_CPU_FEED=1 "SIMCTL_CHILD_$view=1" xcrun simctl launch --terminate-running-process "$id" org.z6remote.openzcine.zh -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN
    sleep 9
    xcrun simctl io "$id" screenshot "previews/$kind-$view.png"
  done
  xcrun simctl shutdown "$id"
done
