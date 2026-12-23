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
<key>CFBundleVersion</key><string>30</string>
<key>CFBundleShortVersionString</key><string>0.6.012</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleIconFile</key><string>TiDoctor.icns</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
XML
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
. ../swift-env.sh
swiftc ${overlay[@]+"${overlay[@]}"} -module-cache-path /private/tmp/tai-swift-cache -parse-as-library Tai.swift RuntimeLog.swift Skills.swift StartupConfirmation.swift Media.swift Monitor.swift Settings.swift ../core/*.swift MacDiagnostics.swift MacHealth.swift Disk.swift History.swift Checks.swift ../skills/startup_items/*.swift Qwen.swift QwenStream.swift -o "$base/Contents/MacOS/Tai"
mkdir -p "$base/Contents/Resources/skills"
cp -R ../skills/. "$base/Contents/Resources/skills/"
cp ../designs/{logo,taiyi,gourd}.png "$base/Contents/Resources/"
icons="$work/Tai.iconset"
swift ${overlay[@]+"${overlay[@]}"} -module-cache-path /private/tmp/tai-swift-cache Icon.swift "$icons" "$base/Contents/Resources"
if [[ -n "${TIDOCTOR_ICON_SOURCE:-}" ]]; then
    cp "$TIDOCTOR_ICON_SOURCE" "$base/Contents/Resources/TiDoctor.icns"
else
    iconutil -c icns "$icons" -o "$base/Contents/Resources/TiDoctor.icns"
fi
cp "$icons/icon_256x256.png" app-icon.png
codesign --force -s - "$base"
touch "$base"
