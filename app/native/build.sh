#!/bin/bash
set -eu
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
export MACOSX_DEPLOYMENT_TARGET=14.0
cd "$(dirname "$0")"
base="${TARGET:-../钛医院.app}"
mkdir -p "$base/Contents/"{MacOS,Resources}
cat > "$base/Contents/Info.plist" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>钛医院</string>
<key>CFBundleDisplayName</key><string>钛医院</string>
<key>CFBundleIdentifier</key><string>local.taiyiyuan.prototype</string>
<key>CFBundleExecutable</key><string>Tai</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>9</string>
<key>CFBundleShortVersionString</key><string>0.6</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleIconFile</key><string>TiDoctor.icns</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
XML
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
overlay=()
if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX14.4.sdk && "$SDKROOT" == /Library/Developer/CommandLineTools/* ]]; then
    export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX14.4.sdk
    touch "$work/empty.modulemap"
    printf '{"version":0,"roots":[{"type":"file","name":"/Library/Developer/CommandLineTools/usr/include/swift/module.modulemap","external-contents":"%s/empty.modulemap"}]}' "$work" > "$work/overlay.json"
    overlay=(-vfsoverlay "$work/overlay.json")
fi
swiftc ${overlay[@]+"${overlay[@]}"} -module-cache-path /private/tmp/tai-swift-cache -parse-as-library Tai.swift Media.swift Monitor.swift Settings.swift Consultation.swift Scope.swift Disk.swift History.swift Checks.swift Startup.swift Qwen.swift -o "$base/Contents/MacOS/Tai"
cp ../designs/{logo,taiyi,gourd}.png "$base/Contents/Resources/"
icons="$work/Tai.iconset"
swift ${overlay[@]+"${overlay[@]}"} -module-cache-path /private/tmp/tai-swift-cache Icon.swift "$icons" "$base/Contents/Resources"
iconutil -c icns "$icons" -o "$base/Contents/Resources/TiDoctor.icns"
cp "$icons/icon_256x256.png" app-icon.png
codesign --force -s - "$base"
touch "$base"
