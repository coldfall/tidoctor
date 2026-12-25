#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
version="$(sed -nE 's/.*<key>CFBundleShortVersionString<\/key><string>([^<]+)<\/string>.*/\1/p' "$root/app/native/build.sh")"
if [[ -z "$version" ]]; then
    echo "Cannot read app version" >&2
    exit 1
fi
export TARGET="$root/TiDoctor-v$version/钛医院.app"
export TIDOCTOR_ICON_SOURCE="$root/app/designs/TiDoctor.icns"
export TIDOCTOR_ARCH="${TIDOCTOR_ARCH:-x86_64}"
export TIDOCTOR_DEV_BUILD=1
bash "$root/app/native/build.sh"
echo "$TARGET"
