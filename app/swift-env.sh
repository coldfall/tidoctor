# Shared Swift compiler settings. Caller supplies a private temporary directory.
overlay=()
if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX14.4.sdk && "${SDKROOT:-}" == /Library/Developer/CommandLineTools/* ]]; then
    export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX14.4.sdk
    touch "$work/empty.modulemap"
    printf '{"version":0,"roots":[{"type":"file","name":"/Library/Developer/CommandLineTools/usr/include/swift/module.modulemap","external-contents":"%s/empty.modulemap"}]}' "$work" > "$work/overlay.json"
    overlay=(-vfsoverlay "$work/overlay.json")
fi
