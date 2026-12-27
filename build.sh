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
# Include a standalone 3x PNG too for tools reading the uncompiled icon files.
if [[ ! -f "$app/AppIcon60x60@3x.png" ]]; then
    sips -z 180 180 "$icons/Icon1024.png" --out "$app/AppIcon60x60@3x.png"
fi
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
