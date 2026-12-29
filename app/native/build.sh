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
<key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
<key>CFBundleLocalizations</key><array><string>zh-Hans</string><string>en</string></array>
<key>CFBundleExecutable</key><string>Tai</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>115</string>
<key>CFBundleShortVersionString</key><string>0.7.020</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleIconFile</key><string>TiDoctor.icns</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
XML
edition="${TIDOCTOR_EDITION:-community}"
case "$edition" in community|standard) ;; *) echo "Invalid edition" >&2; exit 1;; esac
/usr/libexec/PlistBuddy -c "Add :TiDoctorEdition string $edition" "$base/Contents/Info.plist"
if [[ "$edition" == standard ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier local.taiyiyuan.standard" "$base/Contents/Info.plist"
    if [[ -n "${TIDOCTOR_RELAY_URL:-}" ]]; then
        python3 -c 'import sys,urllib.parse as u; p=u.urlparse(sys.argv[1]); assert p.scheme=="https" and p.hostname and not p.username and not p.password' "$TIDOCTOR_RELAY_URL"
        /usr/libexec/PlistBuddy -c "Add :TiDoctorRelayURL string $TIDOCTOR_RELAY_URL" "$base/Contents/Info.plist"
    fi
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
. ../swift-env.sh
compile() {
    local output="$1"
    shift
    local targetArgs=("$@")
    swiftc "${targetArgs[@]}" ${overlay[@]+"${overlay[@]}"} -module-cache-path /private/tmp/tai-swift-cache -parse-as-library Tai.swift Localization.swift ReadableAnswer.swift RuntimeLog.swift Skills.swift RepairWorkflow.swift MaintenanceActions.swift RecipeManager.swift StartupConfirmation.swift Media.swift Monitor.swift Settings.swift ../core/*.swift MacDiagnostics.swift MacMaintenance.swift MacHealth.swift MacPulse.swift Disk.swift History.swift Checks.swift ../skills/startup_items/*.swift ../skills/security_status/*.swift ../skills/app_uninstall/*.swift Edition.swift Qwen.swift QwenStream.swift -o "$output"
}
if [[ "${TIDOCTOR_ARCH:-native}" == universal ]]; then
    compile "$work/Tai-x86" -target x86_64-apple-macosx14.0
    compile "$work/Tai-arm" -target arm64-apple-macosx14.0
    lipo -create "$work/Tai-x86" "$work/Tai-arm" -output "$base/Contents/MacOS/Tai"
elif [[ "${TIDOCTOR_ARCH:-native}" == x86_64 ]]; then
    compile "$base/Contents/MacOS/Tai" -target x86_64-apple-macosx14.0
else
    compile "$base/Contents/MacOS/Tai"
fi
mkdir -p "$base/Contents/Resources/skills"
cp -R ../skills/. "$base/Contents/Resources/skills/"
mkdir -p "$base/Contents/Resources/recipes"
cp ../recipes/*.json "$base/Contents/Resources/recipes/"
cp -R ../localization/*.lproj "$base/Contents/Resources/"
cp ../designs/{logo,taiyi,gourd,MenuTemplate,MenuTemplate@2x,feedback-wechat}.png "$base/Contents/Resources/"
if [[ -n "${TIDOCTOR_ICON_SOURCE:-}" ]]; then
    cp "$TIDOCTOR_ICON_SOURCE" "$base/Contents/Resources/TiDoctor.icns"
else
    icons="$work/Tai.iconset"
    swift ${overlay[@]+"${overlay[@]}"} -module-cache-path /private/tmp/tai-swift-cache Icon.swift "$icons" "$base/Contents/Resources"
    iconutil -c icns "$icons" -o "$base/Contents/Resources/TiDoctor.icns"
    cp "$icons/icon_256x256.png" app-icon.png
fi
codesign --force -s - "$base"
touch "$base"
# Only development builds prune local versioned applications after signing.
if [[ "${TIDOCTOR_DEV_BUILD:-0}" == 1 ]]; then
    python3 ../../scripts/prune-macos-dev-builds.py
fi
