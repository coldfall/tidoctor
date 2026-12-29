#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
app="${1:?Usage: create-macos-dmg.sh /path/to/钛医院.app /path/to/output.dmg [volume name]}"
output="${2:?Missing output path}"
volume="${3:-钛医院 社区版}"
[[ -d "$app/Contents" ]] || { echo "Invalid app bundle: $app" >&2; exit 1; }
mkdir -p "$(dirname "$output")"
outdir="$(cd "$(dirname "$output")" && pwd)"
output="$outdir/$(basename "$output")"
work="$(mktemp -d /private/tmp/tidoctor-dmg.XXXXXX)"
trap 'rm -rf "$work"' EXIT
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
. "$root/app/swift-env.sh"
swift ${overlay[@]+"${overlay[@]}"} -module-cache-path /private/tmp/tai-swift-cache \
    "$root/packaging/dmg-background.swift" "$work/background.png"
export PYTHONDONTWRITEBYTECODE=1
export PYTHONPATH="$root/packaging/vendor${PYTHONPATH:+:$PYTHONPATH}"
python3 "$root/packaging/create-macos-dmg.py" "$app" "$work/background.png" "$volume" "$work/final.dmg"
hdiutil verify -quiet "$work/final.dmg"
mv -f "$work/final.dmg" "$output"
echo "$output"
