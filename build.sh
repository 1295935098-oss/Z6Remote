#!/bin/bash
set -euo pipefail
xcodebuild -project OpenZCine/ios/Runner.xcodeproj -scheme Runner -configuration Release -destination 'generic/platform=iOS' -derivedDataPath "$PWD/dd" CODE_SIGNING_ALLOWED=NO ENABLE_USER_SCRIPT_SANDBOXING=NO COMPILER_INDEX_STORE_ENABLE=NO SWIFT_COMPILATION_MODE=wholemodule SWIFT_OPTIMIZATION_LEVEL=-Osize build
mkdir -p Payload
ditto dd/Build/Products/Release-iphoneos/Runner.app Payload/Runner.app
lipo Payload/Runner.app/Runner -verify_arch arm64
plutil -lint Payload/Runner.app/Info.plist
python3 verify.py
ditto -c -k --keepParent Payload OpenZCine-ZH.ipa
unzip -tq OpenZCine-ZH.ipa
