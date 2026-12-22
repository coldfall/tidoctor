#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
if [[ "$(uname -s)" == Darwin ]]; then
    export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
fi
. ./swift-env.sh
swiftc ${overlay[@]+"${overlay[@]}"} -module-cache-path "$work/cache" -parse-as-library core/*.swift tests/CoreChecks.swift -o "$work/check"
"$work/check"
