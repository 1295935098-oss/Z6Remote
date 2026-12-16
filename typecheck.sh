#!/bin/bash
set -euo pipefail
mkdir -p build/modules
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
for short in Core Media Motion Gyro CameraVocabulary Nikon; do
  m=OpenCine$short
  echo "Checking $m"
  find "OpenCine/Sources/$m" -name '*.swift' > build/files.txt
  xcrun swiftc -sdk "$sdk" -target arm64-apple-ios17.0 -swift-version 6 -I build/modules -parse-as-library -module-name "$m" -emit-module -emit-module-path "build/modules/$m.swiftmodule" @build/files.txt
done
xcrun swiftc -sdk "$sdk" -target arm64-apple-ios17.0 -swift-version 5 -I build/modules -typecheck -parse-as-library App/*.swift
