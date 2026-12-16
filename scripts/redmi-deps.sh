#!/bin/bash
# Source from the project root. Downloads stay local to the build.
set -euo pipefail
redmi_fetch() {
    local url="$1" hash="$2" dest="$3"
    if [[ ! -s "$dest" ]]; then
        curl --fail --location --silent --show-error --max-time 180 "$url" -o "$dest.part"
        mv "$dest.part" "$dest"
    fi
    printf '%s  %s\n' "$hash" "$dest" | shasum -a 256 -c -
}
redmi_sparkle() {
    if [[ -d Vendor/Sparkle/Sparkle.xcframework ]]; then return; fi
    mkdir -p .build/deps
    redmi_fetch https://github.com/sparkle-project/Sparkle/releases/download/2.9.6/Sparkle-for-Swift-Package-Manager.zip \
        8d5fb41d960b43f4a68aa14126bf62b098544ec8d191cdcc73eb14e63a8e7606 .build/deps/sparkle.zip
    ditto -xk .build/deps/sparkle.zip Vendor/Sparkle
}
redmi_assets() {
    local app="/Applications/Status Trio.app" dmg="$PWD/.build/deps/StatusTrio-1.12.0.dmg"
    if [[ "${REDMI_USE_DMG:-0}" != 1 && -d "$app" && "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" == 1.12.0 ]]; then
        export REDMI_ASSET_APP="$app"
        return
    fi
    mkdir -p .build/deps
    redmi_fetch https://github.com/lingyired/status-trio/releases/download/v1.12.0/StatusTrio-1.12.0.dmg \
        521a6554a6aa7e2b5fd66218d7dfc306841dbbe3e2fe3d7688e9ea47632cd60e "$dmg"
    redmi_mount="$(mktemp -d "${TMPDIR:-/tmp}/trio-assets.XXXXXXXX")"
    hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$redmi_mount" "$dmg" >/dev/null
    trap 'hdiutil detach "$redmi_mount" >/dev/null && rmdir "$redmi_mount" 2>/dev/null || true' EXIT
    export REDMI_ASSET_APP="$redmi_mount/Status Trio.app"
}
