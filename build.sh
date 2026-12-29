#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ -e .local/signing-id ]]; then
    pinned="$(cat .local/signing-id)"
    if [[ ! "$pinned" =~ ^[0-9A-Fa-f]{40}$ || "${CODE_SIGN_IDENTITY:-$pinned}" != "$pinned" ]]; then
        echo "Invalid or conflicting local signing identity" >&2
        exit 1
    fi
    export CODE_SIGN_IDENTITY="$pinned" STATUS_TRIO_LOCAL_SIGNING=1
    if [[ -f .local/signing-keychain ]]; then
        [[ -f .local/signing-keychain-password ]] || {
            echo "Missing local signing keychain password" >&2
            exit 1
        }
        security unlock-keychain -p "$(<.local/signing-keychain-password)" "$(<.local/signing-keychain)"
    fi
fi
source scripts/redmi-deps.sh
redmi_assets
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
export BUNDLE_ID=com.lingsmbp.StatusTrio.dev.redmiair APP_NAME="Status Trio Redmi"
export DEVELOPMENT_CODENAME="Redmi USB Mute"
export APP_OUTPUT_PATH="$PWD/dist/Status Trio Redmi.app"
CONFIGURATION="${1:-release}"
case "$CONFIGURATION" in
    release|debug) ;;
    *)
        echo "Usage: $0 [release|debug]" >&2
        exit 2
        ;;
esac
bash scripts/build-app.sh "$CONFIGURATION"
