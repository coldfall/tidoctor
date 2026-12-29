#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
edition="${1:-Community}"
case "$edition" in Community|Standard) ;; *) echo "Usage: $0 Community|Standard" >&2; exit 2;; esac
if [[ "$edition" == Standard ]]; then
    python3 -c 'import os,urllib.parse as u; p=u.urlparse(os.environ.get("TIDOCTOR_RELAY_URL","")); assert p.scheme=="https" and p.hostname and not p.username and not p.password'
fi
version="$(python3 -c 'import sys,xml.etree.ElementTree as E; print(E.parse(sys.argv[1]).findtext(".//TiDoctorReleaseVersion"))' "$root/windows/Directory.Build.props")"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$root/dist/windows" "$stage/app"
properties=("-p:Edition=$edition")
if [[ -n "${TIDOCTOR_RELAY_URL:-}" ]]; then
    properties+=("-p:RelayUrl=$TIDOCTOR_RELAY_URL")
fi
if [[ -n "${TIDOCTOR_DOTNET_RUNTIME_VERSION:-}" ]]; then
    properties+=("-p:RuntimeFrameworkVersion=$TIDOCTOR_DOTNET_RUNTIME_VERSION")
fi
dotnet publish "$root/windows/TiDoctor/TiDoctor.csproj" -c Release -r win-x64 --self-contained true "${properties[@]}" -o "$stage/app"
(cd "$stage/app" && zip -q -r "$stage/payload.zip" .)
dotnet publish "$root/windows/Setup/Setup.csproj" -c Release -r win-x64 --self-contained true \
    "${properties[@]}" -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true \
    -p:EnableCompressionInSingleFile=true "-p:Payload=$stage/payload.zip" -o "$stage/setup"
cp "$stage/setup/TiDoctorSetup.exe" "$root/dist/windows/TiDoctor-$version-Windows-x64-$edition.exe"
echo "$root/dist/windows/TiDoctor-$version-Windows-x64-$edition.exe"
