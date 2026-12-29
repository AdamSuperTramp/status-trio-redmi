#!/bin/bash
# Offline checks except for the pinned artwork/mobile battery DMG on a cache miss.
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-full}" in
    quick|docs|full|release|bundle|fast) ;;
    *) echo "Usage: $0 [quick|docs|full|bundle|fast] [test filter]" >&2; exit 2 ;;
esac
if [[ "${1:-full}" != "fast" ]]; then
    for script in build.sh check.sh scripts/*.sh; do bash -n "$script"; done
    plutil -lint Support/Info.plist
    bash scripts/check-third-party-licenses.sh
fi
BUILD_CONFIG=release
case "${1:-full}" in
    quick) exec bash scripts/test.sh "${2:-RedmiLampTests}" ;;
    docs) exec bash scripts/test.sh 'LocalizationTests|LocalizationParityTests|SettingsSchemaArtifactConsistencyTests' ;;
    bundle) ;;
    fast)
        BUILD_CONFIG=debug
        if [[ -n "${2:-}" ]]; then
            STATUS_TRIO_SKIP_FORBIDDEN_SCAN=1 STATUS_TRIO_TEST_CLEANUP_WAIT=0.2 bash scripts/test.sh "$2"
        fi
        ;;
    *) bash scripts/test.sh ;;
esac
if [[ "${1:-full}" != "fast" ]]; then
    bash scripts/test-mobile-battery-helper.sh
fi
bash build.sh "$BUILD_CONFIG"
app='dist/Status Trio Redmi.app'
contents="$app/Contents"
plist="$contents/Info.plist"
[[ "$(plutil -extract CFBundleIdentifier raw "$plist")" == com.lingsmbp.StatusTrio.dev.redmiair ]]
for key in SUFeedURL SUPublicEDKey STTelemetryProduction STAllowsDevProfile; do
    if plutil -extract "$key" raw "$plist" >/dev/null 2>&1; then
        echo "Unexpected bundle key $key" >&2
        exit 1
    fi
done
[[ ! -e "$contents/Helpers/StatusTrioPowerHelper" ]]
if [[ -f .local/signing-id ]]; then
    power_id=com.lingsmbp.StatusTrio.dev.redmiair.lowpower
    pin="$(cat .local/signing-id)"
    [[ "$(plutil -extract STLowPowerSigner raw "$plist")" == "$pin" ]]
    cmp "Support/LowPower/$power_id.plist" "$contents/Library/LaunchDaemons/$power_id.plist"
    codesign --verify --strict -R="identifier \"$power_id\" and certificate leaf = H\"$pin\"" "$contents/Helpers/StatusTrioLowPower"
else
    [[ ! -e "$contents/Library/LaunchDaemons" && ! -e "$contents/Helpers/StatusTrioLowPower" ]]
fi
[[ ! -e "$contents/Frameworks/Sparkle.framework" && ! -e "$contents/Resources/dev-profile.json" ]]
links="$(otool -L "$contents/Frameworks/libStatusTrioCore.dylib")"
[[ "$links" != *Sparkle* ]]
core_bundle="$contents/Resources/StatusTrio_StatusTrioCore.bundle"
if [[ -d "$core_bundle/Contents/Resources" ]]; then
    core_bundle="$core_bundle/Contents/Resources"
fi
for dir in "$contents/Resources" "$core_bundle"; do
    languages="$(find "$dir" -maxdepth 1 -type d -name '*.lproj' -exec basename {} \; | tr '[:upper:]' '[:lower:]' | LC_ALL=C sort)"
    [[ "$languages" == $'en.lproj\nzh-hans.lproj' ]] || { echo "Unexpected languages in $dir: $languages" >&2; exit 1; }
done
echo 'Verified Redmi application and mobile battery component.'
