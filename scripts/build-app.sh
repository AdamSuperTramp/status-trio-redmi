#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/build-timing.sh"
trap 'build_timing_finish "$?"' EXIT
CONFIGURATION="${1:-release}"
BUNDLE_ID="${BUNDLE_ID:-com.lingsmbp.StatusTrio}"
APP_NAME="${APP_NAME:-Status Trio}"
APP_VERSION="${APP_VERSION:-}"
BUILD_NUMBER="${BUILD_NUMBER:-}"
DEVELOPMENT_CODENAME="${DEVELOPMENT_CODENAME:-}"
UNIVERSAL_BUILD="${UNIVERSAL_BUILD:-0}"
APP_OUTPUT_PATH="${APP_OUTPUT_PATH:-$ROOT/dist/StatusTrio.app}"

if [[ ! "$BUNDLE_ID" =~ ^[A-Za-z0-9.-]+$ ]]; then
    echo "Error: BUNDLE_ID may contain only letters, numbers, periods, and hyphens." >&2
    exit 2
fi

if [[ -z "$APP_NAME" ]]; then
    echo "Error: APP_NAME must not be empty." >&2
    exit 2
fi

if [[ -n "$APP_VERSION" && ! "$APP_VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
    echo "Error: APP_VERSION must contain dot-separated numbers, for example 1.2.0." >&2
    exit 2
fi

if [[ -n "$BUILD_NUMBER" && ! "$BUILD_NUMBER" =~ ^[0-9]+$ ]]; then
    echo "Error: BUILD_NUMBER must contain only digits." >&2
    exit 2
fi

case "$UNIVERSAL_BUILD" in
    0|1) ;;
    *)
        echo "Error: UNIVERSAL_BUILD must be 0 or 1." >&2
        exit 2
        ;;
esac

cd "$ROOT"

# SwiftPM's build system can record the deployment target in LC_BUILD_VERSION's
# `sdk` field. macOS reads that field to decide whether an app adopts the current
# design language, so building against an older SDK silently keeps the pre-Tahoe
# popover appearance. Checked before compiling on purpose: failing afterwards
# would leave a complete-looking, runnable bundle built with the wrong SDK.
#
# STATUS_TRIO_SDK_VERSION_OVERRIDE exists only so this guard can be tested.
SDK_VERSION="${STATUS_TRIO_SDK_VERSION_OVERRIDE:-$(xcrun --sdk "$SDKROOT" --show-sdk-version)}"
if [[ "${SDK_VERSION%%.*}" -lt 26 ]]; then
    echo "Error: Status Trio must be built with the macOS 26 SDK or newer; found ${SDK_VERSION}." >&2
    echo "       An older SDK silently ships the pre-Tahoe popover appearance." >&2
    exit 2
fi

BUILD_JOBS="${STATUS_TRIO_BUILD_JOBS:-$(sysctl -n hw.ncpu 2>/dev/null || echo 6)}"
if [[ "$CONFIGURATION" == "debug" ]]; then
    # Share SwiftPM's default .build debug cache with `swift test` for fast incremental iteration.
    SWIFT_BUILD_ARGS=(build --sdk "$SDKROOT" -j "$BUILD_JOBS" -c debug)
else
    SWIFT_BUILD_ARGS=(build --scratch-path "$ROOT/.build/redmi-release" --build-system native --sdk "$SDKROOT" -j "$BUILD_JOBS" -c "$CONFIGURATION")
fi
if [[ "$UNIVERSAL_BUILD" == "1" ]]; then
    SWIFT_BUILD_ARGS+=(--arch arm64 --arch x86_64)
fi

build_phase "swift-${CONFIGURATION}-build"
swift "${SWIFT_BUILD_ARGS[@]}"
BIN_PATH="$(swift "${SWIFT_BUILD_ARGS[@]}" --show-bin-path)"
build_phase bundle-assembly
APP_DIR="$APP_OUTPUT_PATH"
CONTENTS="$APP_DIR/Contents"

[[ "$APP_DIR" == "$ROOT/dist/Status Trio Redmi.app" && ! -L "$ROOT/dist" && ! -L "$APP_DIR" ]] || {
    echo "Use bash build.sh to build the local Redmi app." >&2
    exit 1
}
if [[ -e "$APP_DIR" ]]; then
    [[ -f "$CONTENTS/Info.plist" && "$(plutil -extract CFBundleIdentifier raw "$CONTENTS/Info.plist")" == "$BUNDLE_ID" ]] || exit 1
    rm -r "$APP_DIR"
fi
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources" "$CONTENTS/Frameworks"

CORE_RESOURCE_BUNDLE="$BIN_PATH/StatusTrio_StatusTrioCore.bundle"
if [[ ! -d "$CORE_RESOURCE_BUNDLE" ]]; then
    echo "Error: missing SwiftPM resource bundle at $CORE_RESOURCE_BUNDLE." >&2
    exit 1
fi

# The SwiftPM executable remains available for swift run. The bundle links a
# small launcher against the independently built SwiftPM dynamic product.
CORE_LIBRARY="$CONTENTS/Frameworks/libStatusTrioCore.dylib"
cp "$BIN_PATH/libStatusTrioCore.dylib" "$CORE_LIBRARY"
# SwiftPM can embed the host toolchain search path in a build product.
# Keep only the bundle-relative and system Swift runtime paths.
while IFS= read -r core_rpath; do
    case "$core_rpath" in
        @loader_path|/usr/lib/swift) ;;
        *) install_name_tool -delete_rpath "$core_rpath" "$CORE_LIBRARY" ;;
    esac
done < <(otool -l "$CORE_LIBRARY" | awk '$1 == "cmd" && $2 == "LC_RPATH" {rpath = 1} rpath && $1 == "path" { sub(/^[[:space:]]*path /, ""); sub(/ [(]offset [0-9]+[)]$/, ""); if (!seen[$0]++) print; rpath = 0 }')
CORE_MINOS="$(vtool -show-build "$CORE_LIBRARY" | awk '/^[[:space:]]*minos[[:space:]]/ && !seen++ {print $2}')"
[[ -n "$CORE_MINOS" ]] || { echo 'Error: missing core deployment target.' >&2; exit 1; }
LAUNCHER_ARCHS=()
for architecture in $(lipo -archs "$CORE_LIBRARY"); do
    LAUNCHER_ARCHS+=(-arch "$architecture")
done
if [[ "$UNIVERSAL_BUILD" == "1" ]]; then
    CORE_ARCHS="$(lipo -archs "$CORE_LIBRARY" | tr ' ' '\n' | LC_ALL=C sort | paste -sd ' ' -)"
    [[ "$CORE_ARCHS" == "arm64 x86_64" ]] || { echo "Error: expected a Universal core library, found $CORE_ARCHS." >&2; exit 1; }
fi
CORE_METADATA_BINARY="$CONTENTS/Frameworks/StatusTrioCore.vtool"
xcrun vtool -set-build-version macos "$CORE_MINOS" "$SDK_VERSION" -replace -output "$CORE_METADATA_BINARY" "$CORE_LIBRARY"
mv "$CORE_METADATA_BINARY" "$CORE_LIBRARY"
# Keep the launcher object until dsymutil has consumed its debug map.
LAUNCHER_OBJECT="$BIN_PATH/StatusTrioBundleLauncher.o"
xcrun --sdk "$SDKROOT" clang "${LAUNCHER_ARCHS[@]}" -mmacosx-version-min="$CORE_MINOS" -Os -g \
    -c "$ROOT/Support/StatusTrioLauncher.c" -o "$LAUNCHER_OBJECT"
xcrun --sdk "$SDKROOT" clang "${LAUNCHER_ARCHS[@]}" -mmacosx-version-min="$CORE_MINOS" \
    -Wl,-rpath,@executable_path/../Frameworks "$LAUNCHER_OBJECT" \
    -L "$CONTENTS/Frameworks" -lStatusTrioCore -o "$CONTENTS/MacOS/StatusTrio"
cp -R "$CORE_RESOURCE_BUNDLE" "$CONTENTS/Resources/"

# The mobile-device helper is built from exact upstream commits. Its runtime
# dependency graph is packaged into the app so users do not need Homebrew.
build_phase mobile-battery-total
ASSET_APP="${REDMI_ASSET_APP:-/Applications/Status Trio.app}"
MOBILE_BATTERY_PACKAGE="$ASSET_APP/Contents"
codesign --verify --strict --deep -R='anchor apple generic and identifier "com.lingsmbp.StatusTrio" and certificate leaf[subject.OU] = "HCB7JKMQ2F"' "$ASSET_APP"
[[ "$(plutil -extract CFBundleShortVersionString raw "$MOBILE_BATTERY_PACKAGE/Info.plist")" == "1.12.0" ]]
build_phase bundle-assembly-and-icon-assets
mkdir -p "$CONTENTS/Helpers" "$CONTENTS/Frameworks/MobileBattery" "$CONTENTS/Resources/MobileBatteryLicenses"
ditto "$MOBILE_BATTERY_PACKAGE/Helpers/StatusTrioMobileBatteryHelper" "$CONTENTS/Helpers/StatusTrioMobileBatteryHelper"
ditto "$MOBILE_BATTERY_PACKAGE/Frameworks/MobileBattery" "$CONTENTS/Frameworks/MobileBattery"
ditto "$MOBILE_BATTERY_PACKAGE/Resources/MobileBatteryLicenses" "$CONTENTS/Resources/MobileBatteryLicenses"

if ! otool -l "$CONTENTS/MacOS/StatusTrio" | grep -Fq 'path @executable_path/../Frameworks'; then
    install_name_tool -add_rpath '@executable_path/../Frameworks' "$CONTENTS/MacOS/StatusTrio"
fi

cp "$ROOT/Support/Info.plist" "$CONTENTS/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$CONTENTS/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $APP_NAME" "$CONTENTS/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME" "$CONTENTS/Info.plist"

if [[ "$CONFIGURATION" == "debug" && "$BUNDLE_ID" == com.lingsmbp.StatusTrio.dev.* ]]; then
    /usr/libexec/PlistBuddy -c "Add :STBackgroundUITestingSupported bool true" "$CONTENTS/Info.plist"
    /usr/libexec/PlistBuddy -c "Add :STBuildCommit string $(git rev-parse HEAD)" "$CONTENTS/Info.plist"
    SOURCE_DIRTY=false
    if [[ -n "$(git status --porcelain)" ]]; then SOURCE_DIRTY=true; fi
    /usr/libexec/PlistBuddy -c "Add :STBuildSourceDirty bool $SOURCE_DIRTY" "$CONTENTS/Info.plist"
fi

if [[ -n "$APP_VERSION" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $APP_VERSION" "$CONTENTS/Info.plist"
fi

if [[ -n "$BUILD_NUMBER" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$CONTENTS/Info.plist"
fi

if [[ -n "$DEVELOPMENT_CODENAME" ]]; then
    /usr/libexec/PlistBuddy -c "Add :STDevelopmentCodename string $DEVELOPMENT_CODENAME" "$CONTENTS/Info.plist"
fi

INFO_PLIST_COUNT="$(find "$ROOT/Sources/StatusTrioCore/Resources" -name 'InfoPlist.strings' -type f | wc -l | tr -d ' ')"
if [[ "$INFO_PLIST_COUNT" -ne 2 ]]; then
    echo "Error: expected 2 localized InfoPlist.strings files, found $INFO_PLIST_COUNT." >&2
    exit 1
fi

while IFS= read -r source; do
    language_dir="$(basename "$(dirname "$source")")"
    target_dir="$CONTENTS/Resources/$language_dir"
    mkdir -p "$target_dir"
    cp "$source" "$target_dir/InfoPlist.strings"
done < <(find "$ROOT/Sources/StatusTrioCore/Resources" -name 'InfoPlist.strings' -type f | sort)

# Keep the native location and Bluetooth purpose declarations complete. Check
# the shipped bundle, including translations, before signing or opening it.
for plist in "$CONTENTS/Info.plist" "$CONTENTS/Resources/"*.lproj/InfoPlist.strings; do
    for key in NSLocationUsageDescription NSLocationWhenInUseUsageDescription NSBluetoothAlwaysUsageDescription; do
        if ! description="$(plutil -extract "$key" raw -expect string "$plist" 2>/dev/null)" ||
            [[ -z "${description//[[:space:]]/}" ]]; then
            echo "Error: $plist must declare a nonempty $key." >&2
            exit 1
        fi
    done
done

# Same verified 1.12.0 artwork, already compiled for this host.
for icon in Assets.car AppIcon.icns; do
    cp "$MOBILE_BATTERY_PACKAGE/Resources/$icon" "$CONTENTS/Resources/$icon"
    test -s "$CONTENTS/Resources/$icon"
done
FINAL_ICON_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconName' "$CONTENTS/Info.plist")"
FINAL_ICON_FILE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$CONTENTS/Info.plist")"
if [[ "$FINAL_ICON_NAME" != "AppIcon" || "$FINAL_ICON_FILE" != "AppIcon" ]]; then
    echo "Error: $CONTENTS/Info.plist must declare CFBundleIconName=AppIcon and CFBundleIconFile=AppIcon (found '$FINAL_ICON_NAME' and '$FINAL_ICON_FILE')." >&2
    exit 1
fi

chmod +x "$CONTENTS/MacOS/StatusTrio"

# Carry the deployment target through unchanged instead of hardcoding it — a
# hardcoded value would silently reset it if Package.swift's platform is ever
# raised — and declare the macOS 26 design language explicitly. The SDK guard
# earlier in this script is what keeps the build off an older SDK.
BUILT_MINOS="$(vtool -show-build "$CONTENTS/MacOS/StatusTrio" | awk '/^[[:space:]]*minos[[:space:]]/ {print $2; exit}')"
if [[ -z "$BUILT_MINOS" ]]; then
    echo "Error: unable to read the deployment target from the built binary." >&2
    exit 1
fi

# The bundle tells users which macOS it supports; the binary must not require a
# newer one, or dyld refuses to launch it on a version we still claim. Comparing
# the compiled deployment target against this independent declaration is what
# makes it asserted rather than merely echoed back from the artifact.
DECLARED_MINOS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$CONTENTS/Info.plist" 2>/dev/null || true)"
if [[ -z "$DECLARED_MINOS" ]]; then
    echo "Error: $CONTENTS/Info.plist declares no LSMinimumSystemVersion." >&2
    exit 1
fi
if [[ "$BUILT_MINOS" != "$DECLARED_MINOS" ]]; then
    echo "Error: the binary targets macOS ${BUILT_MINOS} but the bundle declares LSMinimumSystemVersion ${DECLARED_MINOS}." >&2
    echo "       Raising the deployment target means updating Support/Info.plist and the release notes." >&2
    exit 1
fi

VTMP_BINARY="$(mktemp "${TMPDIR:-/tmp}/StatusTrio.vtool.XXXXXX")"
xcrun vtool -set-build-version macos "$BUILT_MINOS" "$SDK_VERSION" -replace -output "$VTMP_BINARY" "$CONTENTS/MacOS/StatusTrio"
mv "$VTMP_BINARY" "$CONTENTS/MacOS/StatusTrio"
chmod +x "$CONTENTS/MacOS/StatusTrio"

# The declared minimum is the expected value for every slice, so a slice that
# alone requires a newer macOS is caught here rather than by a user.
bash "$ROOT/scripts/verify-platform-version.sh" "$CONTENTS/MacOS/StatusTrio" "$DECLARED_MINOS"

# The unprivileged audio helper owns its process-local compatibility shim.
mkdir -p "$CONTENTS/Helpers"
cp "$BIN_PATH/StatusTrioAirPodsHelper" "$CONTENTS/Helpers/StatusTrioAirPodsHelper"
cp "$BIN_PATH/libAirPodsAudioContext.dylib" "$CONTENTS/Helpers/libAirPodsAudioContext.dylib"
cp "$ROOT/Sources/AirPodsAudioContext/LICENSE" "$CONTENTS/Resources/AirPodsAudioContext-LICENSE"
bash "$ROOT/scripts/verify-platform-version.sh" "$CONTENTS/Helpers/StatusTrioAirPodsHelper" "$DECLARED_MINOS"
bash "$ROOT/scripts/verify-platform-version.sh" "$CONTENTS/Helpers/libAirPodsAudioContext.dylib" "$DECLARED_MINOS"

SIGNING_IDENTITY="${CODE_SIGN_IDENTITY:--}"
# Sign from the inside out to preserve the helper identifier and hardened runtime.
SIGNING_ARGS=(--force --sign "$SIGNING_IDENTITY")
if [[ "$SIGNING_IDENTITY" != "-" ]]; then
    if [[ "${STATUS_TRIO_LOCAL_SIGNING:-0}" == 1 ]]; then
        SIGNING_ARGS+=(--timestamp=none)
    else
        SIGNING_ARGS+=(--options runtime --timestamp)
    fi
    if [[ -n "${KEYCHAIN_PATH:-}" ]]; then
        SIGNING_ARGS+=(--keychain "$KEYCHAIN_PATH")
    fi
fi

# Store symbolication files outside the distributable app before stripping.
if [[ "$CONFIGURATION" == "release" ]]; then
    SYMBOLS_DIR="${STATUS_TRIO_SYMBOLS_DIR:-$ROOT/.build/status-trio-symbols/$BUNDLE_ID}"
    mkdir -p "$SYMBOLS_DIR"
    for binary in "$CONTENTS/MacOS/StatusTrio" "$CORE_LIBRARY"; do
        xcrun dsymutil "$binary" -o "$SYMBOLS_DIR/$(basename "$binary").dSYM"
        xcrun strip -S -x "$binary"
    done
fi

build_phase app-codesign
# Only a stable local signing identity can opt in to the power service.
if [[ "${STATUS_TRIO_LOCAL_SIGNING:-0}" == 1 && "$SIGNING_IDENTITY" =~ ^[A-Fa-f0-9]{40}$ ]]; then
    power_id=com.lingsmbp.StatusTrio.dev.redmiair.lowpower
    [[ "$power_id" == "$BUNDLE_ID.lowpower" ]] || exit 1
    power_bin="$CONTENTS/Helpers/StatusTrioLowPower"
    mkdir -p "$CONTENTS/Library/LaunchDaemons"
    cp "$ROOT/Support/LowPower/$power_id.plist" "$CONTENTS/Library/LaunchDaemons/"
    /usr/libexec/PlistBuddy -c "Add :STLowPowerSigner string $SIGNING_IDENTITY" "$CONTENTS/Info.plist"
    xcrun --sdk "$SDKROOT" clang "${LAUNCHER_ARCHS[@]}" -mmacosx-version-min="$CORE_MINOS" -Os -fobjc-arc -fblocks \
        "-DTRIO_PIN=\"$SIGNING_IDENTITY\"" "$ROOT/Support/LowPower/main.m" -framework Foundation -framework IOKit -o "$power_bin"
    codesign "${SIGNING_ARGS[@]}" --options runtime --identifier "$power_id" "$power_bin"
fi
codesign "${SIGNING_ARGS[@]}" "$CORE_LIBRARY"
while IFS= read -r -d '' mobile_library; do
    codesign "${SIGNING_ARGS[@]}" "$mobile_library"
done < <(find "$CONTENTS/Frameworks/MobileBattery" -maxdepth 1 -type f -name '*.dylib*' -print0)
codesign "${SIGNING_ARGS[@]}" "$CONTENTS/Helpers/StatusTrioMobileBatteryHelper"
codesign "${SIGNING_ARGS[@]}" "$CONTENTS/Helpers/libAirPodsAudioContext.dylib"
codesign "${SIGNING_ARGS[@]}" --entitlements "$ROOT/Support/AirPodsHelper.entitlements" "$CONTENTS/Helpers/StatusTrioAirPodsHelper"
codesign "${SIGNING_ARGS[@]}" --preserve-metadata=entitlements "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"
build_phase signed-bundle-contracts
bash "$ROOT/scripts/verify-core-library-bundle.sh" "$APP_DIR" "$DECLARED_MINOS"
bash "$ROOT/scripts/verify-mobile-battery-bundle.sh" "$APP_DIR"

echo "Built $APP_DIR (bundle id: $BUNDLE_ID)"
