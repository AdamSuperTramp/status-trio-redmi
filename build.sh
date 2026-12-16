#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source scripts/redmi-deps.sh
redmi_sparkle
redmi_assets
export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
export BUNDLE_ID=com.lingsmbp.StatusTrio.dev.redmiair APP_NAME="Status Trio Redmi"
export DEVELOPMENT_CODENAME="Redmi USB Slider" PRIVILEGED_HELPER=0 DISABLE_PRODUCTION_UPDATES=1
export APP_OUTPUT_PATH="$PWD/dist/Status Trio Redmi.app"
bash scripts/build-worktree.sh release no-open
