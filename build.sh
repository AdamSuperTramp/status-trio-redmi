#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source scripts/redmi-deps.sh
redmi_assets
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
export BUNDLE_ID=com.lingsmbp.StatusTrio.dev.redmiair APP_NAME="Status Trio Redmi"
export DEVELOPMENT_CODENAME="Redmi USB Mute"
export APP_OUTPUT_PATH="$PWD/dist/Status Trio Redmi.app"
bash scripts/build-app.sh release
