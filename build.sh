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

# Let the iOS asset compiler generate device icons and their plist entries.
assets="$out/Assets.xcassets"
icons="$assets/AppIcon.appiconset"
mkdir -p "$icons"
echo '{"info":{"author":"xcode","version":1}}' > "$assets/Contents.json"
cat > "$icons/Contents.json" <<'JSON'
{
  "images": [
    {"filename":"Icon1024.png","idiom":"universal","platform":"ios","size":"1024x1024"}
  ],
  "info":{"author":"xcode","version":1}
}
JSON
sips -z 1024 1024 AppIcon.png --out "$icons/Icon1024.png"
xcrun --sdk iphoneos actool "$assets" --compile "$app" \
  --platform iphoneos --target-device iphone --minimum-deployment-target 17.0 \
  --app-icon AppIcon --output-partial-info-plist "$out/icons.plist" \
  --warnings --notices --output-format human-readable-text
/usr/libexec/PlistBuddy -c "Merge $out/icons.plist" "$app/Info.plist"
plutil -lint "$app/Info.plist"
(cd "$out" && /usr/bin/zip -qr SideRain.ipa Payload)
cp "$out/SideRain.ipa" build/SideRain.ipa
unzip -t build/SideRain.ipa

# Verify the serialized IPA itself, including its primary icon references.
unzip -q build/SideRain.ipa -d "$out/check"
bundle="$out/check/Payload/SideRain.app"
test -s "$bundle/Assets.car"
readkey() {
    /usr/libexec/PlistBuddy -c "Print :CFBundleIcons:CFBundlePrimaryIcon:$1" "$bundle/Info.plist"
}
test "$(readkey CFBundleIconName)" = AppIcon
icon=$(readkey CFBundleIconFiles:0)
test -n "$icon"
for scale in 2 3; do
    file="$bundle/$icon@${scale}x.png"
    test -s "$file"
    test "$(sips -g pixelWidth "$file" | awk '/pixelWidth:/ {print $2}')" = "$((60 * scale))"
    test "$(sips -g pixelHeight "$file" | awk '/pixelHeight:/ {print $2}')" = "$((60 * scale))"
done
echo "IPA verified: AppIcon, Assets.car, 120x120 and 180x180 icons"
