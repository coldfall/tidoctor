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
<key>CFBundleVersion</key><string>74</string>
<key>CFBundleShortVersionString</key><string>0.6.056</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleIconFile</key><string>TiDoctor.icns</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
XML
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
. ../swift-env.sh
swiftc ${overlay[@]+"${overlay[@]}"} -module-cache-path /private/tmp/tai-swift-cache -parse-as-library Tai.swift Localization.swift ReadableAnswer.swift RuntimeLog.swift Skills.swift StartupConfirmation.swift Media.swift Monitor.swift Settings.swift ../core/*.swift MacDiagnostics.swift MacHealth.swift MacPulse.swift Disk.swift History.swift Checks.swift ../skills/startup_items/*.swift ../skills/security_status/*.swift ../skills/app_uninstall/*.swift Qwen.swift QwenStream.swift -o "$base/Contents/MacOS/Tai"
mkdir -p "$base/Contents/Resources/skills"
cp -R ../skills/. "$base/Contents/Resources/skills/"
cp -R ../localization/*.lproj "$base/Contents/Resources/"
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
# Version directories keep the actual bundle name "钛医院.app" for Dock and Finder.
# Retain support for older version-named bundles.
versions=()
for candidate in ../TiDoctor-v[0-9]*; do
    name=${candidate##*/}
    if [[ "$name" =~ ^TiDoctor-v[0-9]+\.[0-9]+\.[0-9]+\.app$ && -d "$candidate/Contents" ]]; then
        versions+=("$candidate")
    elif [[ "$name" =~ ^TiDoctor-v[0-9]+\.[0-9]+\.[0-9]+$ && -d "$candidate/钛医院.app/Contents" && ! -L "$candidate" ]]; then
        versions+=("$candidate/钛医院.app")
    fi
done
if [[ "${TIDOCTOR_KEEP_VERSIONS:-0}" != 1 && ${#versions[@]} -gt 3 ]]; then
    ordered=()
    while IFS= read -r item; do ordered+=("$item"); done < <(
        printf '%s\n' "${versions[@]}" | awk -F'TiDoctor-v' '{split($2,a,"."); printf "%d %d %d %s\n",a[1]+0,a[2]+0,a[3]+0,$0}' | sort -n -k1,1 -k2,2 -k3,3 | cut -d' ' -f4-
    )
    for ((i=0; i<${#ordered[@]}-3; i++)); do
        rm -rf "${ordered[i]}"
        echo "已删除旧版本包: ${ordered[i]}"
        parent=$(dirname "${ordered[i]}")
        if [[ "$parent" != ".." ]]; then rmdir "$parent" 2>/dev/null || true; fi
    done
fi
