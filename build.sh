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
xcrun --sdk iphoneos swiftc -swift-version 5 -parse-as-library -target arm64-apple-ios17.0 -sdk "$sdk" -O Model.swift SideRain.swift Panel.swift Icons.swift -o "$app/SideRain"
sips -z 160 160 AppIcon.png --out "$app/RainBadge.png"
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
# Include a standalone 3x PNG too for tools reading the uncompiled icon files.
if [[ ! -f "$app/AppIcon60x60@3x.png" ]]; then
    sips -z 180 180 "$icons/Icon1024.png" --out "$app/AppIcon60x60@3x.png"
fi
ext="$app/PlugIns/RainWidget.appex"
mkdir -p "$ext"
xcrun --sdk iphoneos swiftc -swift-version 5 -application-extension -parse-as-library -target arm64-apple-ios17.0 -sdk "$sdk" -O Model.swift RainWidget.swift -o "$ext/RainWidget"
cat > "$ext/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.siderain.personal.widget</string>
<key>CFBundleDisplayName</key><string>SideRain</string>
<key>CFBundleName</key><string>RainWidget</string>
<key>CFBundleExecutable</key><string>RainWidget</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>MinimumOSVersion</key><string>17.0</string>
<key>NSExtension</key><dict>
<key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
</dict></dict></plist>
EOF
cat > "$out/shared.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>com.apple.security.application-groups</key><array><string>group.app.siderain.personal</string></array>
</dict></plist>
EOF
plutil -lint "$ext/Info.plist"
for target in "$ext" "$app"; do
    codesign --force --sign - --entitlements "$out/shared.plist" --generate-entitlement-der "$target"
done
(cd "$out" && /usr/bin/zip -qr SideRain.ipa Payload)
cp "$out/SideRain.ipa" build/SideRain.ipa
unzip -t build/SideRain.ipa

# Verify the serialized IPA itself, including its primary icon references.
unzip -q build/SideRain.ipa -d "$out/check"
bundle="$out/check/Payload/SideRain.app"
test -s "$bundle/Assets.car"
test -s "$bundle/PlugIns/RainWidget.appex/RainWidget"
for target in "$bundle" "$bundle/PlugIns/RainWidget.appex"; do
    codesign -d --entitlements - "$target" | grep -q group.app.siderain.personal
done
readkey() {
    /usr/libexec/PlistBuddy -c "Print :CFBundleIcons:CFBundlePrimaryIcon:$1" "$bundle/Info.plist"
}
test "$(readkey CFBundleIconName)" = AppIcon
icon=$(readkey CFBundleIconFiles:0)
test -n "$icon"
for scale in 2 3; do
    file="$bundle/$icon@${scale}x.png"
    test -s "$file"
    # Optimized iPhone PNGs can include a CgBI chunk before IHDR.
    python3 - "$file" "$scale" <<'PY'
import pathlib, struct, sys
data = pathlib.Path(sys.argv[1]).read_bytes()
size = int(sys.argv[2]) * 60
assert data.startswith(b"\x89PNG\r\n\x1a\n")
wh = struct.unpack_from(">II", data, data.index(b"IHDR")+4)
print(sys.argv[1], wh)
assert wh == (size, size)
PY
done
echo "IPA verified: AppIcon, Assets.car, 120x120 and 180x180 icons"
