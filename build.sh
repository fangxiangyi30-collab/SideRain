#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
xcrun --sdk macosx swiftc Model.swift Tests/main.swift -o build/check
build/check
out=$(mktemp -d)
app="$out/Payload/SideRain.app"
mkdir -p "$app"
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
xcrun --sdk iphoneos swiftc -swift-version 5 -parse-as-library -target arm64-apple-ios17.0 -sdk "$sdk" -O Model.swift SideRain.swift Panel.swift -o "$app/SideRain"
cp Info.plist "$app/"
plutil -lint "$app/Info.plist"
(cd "$out" && /usr/bin/zip -qr SideRain.ipa Payload)
cp "$out/SideRain.ipa" build/SideRain.ipa
unzip -t build/SideRain.ipa
