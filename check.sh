#!/bin/bash
# Run against a prepared tree and the already paired physical display.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here"
[[ -f Sources/StatusTrioCore/Monitoring/RedmiVolumeReader.swift ]]
source scripts/redmi-deps.sh
redmi_sparkle
export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
build="$PWD/.build/redmi-check"
# Give synthetic distributed notifications a separate name from the live app.
mkdir -p "$build"
fixture="$(mktemp -d "$build/fixture.XXXXXXXX")"
trap 'rm -rf "$fixture"' EXIT
cp -R Sources Package.swift "$fixture/"
ln -s "$here/Vendor" "$fixture/Vendor"
cp "$here"/Tests/Redmi/verify-*.swift "$fixture/"
mkdir -p "$fixture/Tests"
for name in PowerUIPrivateAPITests StatusTrioCoreTests StatusTrioPowerHelperTests; do
    ln -s "$here/Tests/$name" "$fixture/Tests/$name"
done
sed -i '' 's/com\.lingsmbp\.StatusTrio\.dev\.redmiair\.volumeChanged/com.lingsmbp.StatusTrio.testonly.volumeChanged/g' \
    "$fixture/Sources/StatusTrioCore/Monitoring/VolumeMonitor.swift" "$fixture/verify-lifecycle.swift"
swift build --package-path "$fixture" --scratch-path "$build" --build-system native --sdk "$SDKROOT" --product StatusTrioCore -c debug -j 3
D="$build/debug"
tests=(verify-lifecycle verify-live)
if [[ "${REDMI_BRIGHTNESS_ONLY:-0}" == 1 ]]; then tests=(verify-brightness); fi
for test in "${tests[@]}"; do
    swiftc -parse-as-library -sdk "$SDKROOT" -swift-version 6 -I "$D/Modules" \
        -I "$D/DDCPrivateAPI.build" -I "$D/PowerUIPrivateAPI.build" -I "$D/SMCPrivateAPI.build" \
        -F "$D" -L "$D" -lStatusTrioCore -Xlinker -rpath -Xlinker "$D" \
        "$fixture/$test.swift" -o "$build/$test"
    "$build/$test"
done
