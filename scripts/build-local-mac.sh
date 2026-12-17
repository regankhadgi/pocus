#!/bin/bash
set -euo pipefail

root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
build="$root/.build"
mkdir -p "$build"
work="$(mktemp -d "$build/Pocus-build.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT

app="$work/Pocus.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/Pocus.iconset"

xcrun swiftc -swift-version 5 -O -target "$(uname -m)-apple-macosx14.0" \
    -module-cache-path "$build/ModuleCache" "$root"/Pocus/*.swift \
    -o "$app/Contents/MacOS/Pocus"

icons="$root/Pocus/Assets.xcassets/AppIcon.appiconset"
cp "$root/Pocus/PhoneCompanion.html" "$app/Contents/Resources/"
cp -R "$root/Pocus/FocusSounds" "$app/Contents/Resources/"
cp "$icons/ios-1024.png" "$app/Contents/Resources/PhoneIcon.png"
for size in 16 32 128 256 512; do
    cp "$icons/mac-$size.png" "$work/Pocus.iconset/icon_${size}x${size}.png"
    cp "$icons/mac-$((size * 2)).png" "$work/Pocus.iconset/icon_${size}x${size}@2x.png"
done
iconutil -c icns "$work/Pocus.iconset" -o "$app/Contents/Resources/AppIcon.icns"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Pocus</string>
    <key>CFBundleIdentifier</key><string>com.pocusapp.timer.local</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleName</key><string>Pocus</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0.2</string>
    <key>CFBundleVersion</key><string>3</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSLocalNetworkUsageDescription</key><string>Pocus shares your focus timer and history with your iPhone over Wi-Fi when you enable syncing.</string>
    <key>PocusUseInAppPhaseAlerts</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$app"
rm -rf -- "$build/Pocus.app"
mv -- "$app" "$build/Pocus.app"
printf '%s\n' "$build/Pocus.app"
