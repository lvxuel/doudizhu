#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
swift build
app_dir=".build/亲友斗地主.app"
mkdir -p "$app_dir/Contents/MacOS"
mkdir -p "$app_dir/Contents/Resources"
cp -R Sources/DoudizhuApp/Resources/gaming Sources/DoudizhuApp/Resources/cards Sources/DoudizhuApp/Resources/art "$app_dir/Contents/Resources/"
cp .build/debug/DoudizhuApp "$app_dir/Contents/MacOS/DoudizhuApp"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.family.doudizhu.mac</string>
<key>CFBundleName</key><string>亲友斗地主</string>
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
