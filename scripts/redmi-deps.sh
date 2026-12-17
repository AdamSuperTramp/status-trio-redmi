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
redmi_assets() {
    local app="/Applications/Status Trio.app" dmg="$PWD/.build/deps/StatusTrio-1.12.0.dmg"
    if [[ "${REDMI_USE_DMG:-0}" != 1 && -d "$app" && "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" == 1.12.0 ]]; then
        export REDMI_ASSET_APP="$app"
        return
    fi
    mkdir -p .build/deps
    redmi_fetch https://github.com/lingyired/status-trio/releases/download/v1.12.0/StatusTrio-1.12.0.dmg \
        521a6554a6aa7e2b5fd66218d7dfc306841dbbe3e2fe3d7688e9ea47632cd60e "$dmg"
    # Reuse a mounted copy of this exact image without taking ownership.
    # build-app.sh still verifies the app signature, identifier and version.
    local existing
    existing="$(hdiutil info -plist | /usr/bin/python3 -c '
import os, plistlib, sys
for image in plistlib.loads(sys.stdin.buffer.read())["images"]:
    if os.path.realpath(image.get("image-path", "")) != os.path.realpath(sys.argv[1]):
        continue
    for entry in image.get("system-entities", []):
        path = entry.get("mount-point")
        if path and os.path.isdir(os.path.join(path, "Status Trio.app")):
            print(path)
            sys.exit(0)
' "$dmg")"
    if [[ -n "$existing" ]]; then
        export REDMI_ASSET_APP="$existing/Status Trio.app"
        return
    fi
    redmi_mount="$(mktemp -d "${TMPDIR:-/tmp}/trio-assets.XXXXXXXX")"
    trap 'rmdir "$redmi_mount" 2>/dev/null || true' EXIT
    hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$redmi_mount" "$dmg" >/dev/null
    trap 'hdiutil detach "$redmi_mount" >/dev/null && rmdir "$redmi_mount" 2>/dev/null || true' EXIT
    export REDMI_ASSET_APP="$redmi_mount/Status Trio.app"
}
