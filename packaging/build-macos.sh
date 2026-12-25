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
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
export TIDOCTOR_ICON_SOURCE="$root/app/designs/TiDoctor.icns" TARGET="$stage/钛医院.app" TIDOCTOR_EDITION="$edition" TIDOCTOR_ARCH="${TIDOCTOR_ARCH:-x86_64}" TIDOCTOR_KEEP_VERSIONS=1
bash "$root/app/native/build.sh"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "钛医院 $edition" -srcfolder "$stage" -ov -format UDZO "$out/TiDoctor-0.6.077-macOS-$edition.dmg"
