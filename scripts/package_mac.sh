#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
swift build
app_dir=".build/亲友斗地主.app"
mkdir -p "$app_dir/Contents/MacOS"
mkdir -p "$app_dir/Contents/Resources"
cp -R Sources/DoudizhuApp/Resources/art "$app_dir/Contents/Resources/"
if [ -d ".build/debug/CardTableKit_CardTableKit.bundle" ]; then
    cp -R ".build/debug/CardTableKit_CardTableKit.bundle" "$app_dir/Contents/Resources/"
fi
iconset_dir=".build/AppIcon.iconset"
mkdir -p "$iconset_dir"
icon_source=".build/AppIcon-rounded.png"
swift scripts/rounded_mac_icon.swift Assets/Assets.xcassets/AppIcon.appiconset/AppIcon.png "$icon_source"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$icon_source" --out "$iconset_dir/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$icon_source" --out "$iconset_dir/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset_dir" -o "$app_dir/Contents/Resources/AppIcon.icns"
cp .build/debug/DoudizhuApp "$app_dir/Contents/MacOS/DoudizhuApp"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.family.doudizhu.mac</string>
<key>CFBundleName</key><string>亲友斗地主</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleExecutable</key><string>DoudizhuApp</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app_dir"
printf '%s\n' "Mac app: $app_dir"
