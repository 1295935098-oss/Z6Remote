#!/bin/bash
set -euo pipefail
xcodebuild -version
if test -f Tests/main.swift; then
  swiftc App/Wire.swift Tests/main.swift -o /tmp/check-wire
  /tmp/check-wire
fi
rev=61b04db48166ca7b766f5a85b3ed38948c11d47b
if ! test -d OpenCine; then
  mkdir OpenCine
  curl -fsSL --retry 3 "https://codeload.github.com/erik-sutton95/OpenCine/tar.gz/$rev" | tar xz --strip-components=1 -C OpenCine
fi
target=OpenCine/Sources/OpenCineNikon/NativeCameraSession.swift
if ! grep -q z6Descriptor "$target"; then
  printf '\n' >> "$target"
  cat Bridge.swift >> "$target"
fi
swift Icon.swift
xcodegen generate
xcodebuild -scheme Z6Remote -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO -quiet build
mkdir -p Payload
ditto build/Build/Products/Release-iphoneos/Z6Remote.app Payload/Z6Remote.app
plutil -lint Payload/Z6Remote.app/Info.plist
lipo -verify_arch arm64 Payload/Z6Remote.app/Z6Remote
ditto -c -k --keepParent Payload Z6Remote.ipa
unzip -tq Z6Remote.ipa

