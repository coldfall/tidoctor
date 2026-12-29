#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
edition="${1:-community}"
case "$edition" in community|standard) ;; *) echo "Usage: $0 community|standard" >&2; exit 2;; esac
if [[ "$edition" == standard && -z "${TIDOCTOR_RELAY_URL:-}" ]]; then
    echo "Standard requires TIDOCTOR_RELAY_URL (HTTPS)." >&2; exit 2
fi
out="${TIDOCTOR_OUTPUT:-$root/dist/macos}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
version="$(sed -nE 's/.*<key>CFBundleShortVersionString<\/key><string>([^<]+)<\/string>.*/\1/p' "$root/app/native/build.sh")"
[[ -n "$version" ]] || { echo "Cannot read app version" >&2; exit 1; }
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
export TIDOCTOR_ICON_SOURCE="$root/app/designs/TiDoctor.icns" TARGET="$stage/钛医院.app" TIDOCTOR_EDITION="$edition" TIDOCTOR_ARCH="${TIDOCTOR_ARCH:-universal}" TIDOCTOR_KEEP_VERSIONS=1
bash "$root/app/native/build.sh"
"$root/packaging/create-macos-dmg.sh" "$stage/钛医院.app" "$out/TiDoctor-$version-macOS-$edition.dmg" "钛医院 $edition"
