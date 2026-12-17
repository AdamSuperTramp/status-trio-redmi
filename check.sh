#!/bin/bash
# Run against a prepared tree and the already paired physical display.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here"
[[ -f Sources/StatusTrioCore/Monitoring/RedmiVolumeReader.swift ]]
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
build="$PWD/.build/redmi-check"
# Give synthetic distributed notifications a separate name from the live app.
mkdir -p "$build"
fixture="$(mktemp -d "$build/fixture.XXXXXXXX")"
trap 'rm -rf "$fixture"' EXIT
cp -R Sources Package.swift "$fixture/"
cp "$here"/Tests/Redmi/verify-*.swift "$fixture/"
mkdir -p "$fixture/Tests"
name=StatusTrioCoreTests
ln -s "$here/Tests/$name" "$fixture/Tests/$name"
sed -i '' 's/com\.lingsmbp\.StatusTrio\.dev\.redmiair\.volumeChanged/com.lingsmbp.StatusTrio.testonly.volumeChanged/g' \
    "$fixture/Sources/StatusTrioCore/Monitoring/VolumeMonitor.swift" "$fixture/verify-lifecycle.swift"
swift build --package-path "$fixture" --scratch-path "$build" --build-system native --sdk "$SDKROOT" --product StatusTrioCore -c debug -j 3
D="$build/debug"
tests=(verify-lifecycle verify-live)
if [[ "${REDMI_BRIGHTNESS_ONLY:-0}" == 1 ]]; then tests=(verify-brightness); fi
for test in "${tests[@]}"; do
    swiftc -parse-as-library -sdk "$SDKROOT" -swift-version 6 -I "$D/Modules" \
        -I "$D/DDCPrivateAPI.build" \
        -F "$D" -L "$D" -lStatusTrioCore -Xlinker -rpath -Xlinker "$D" \
        "$fixture/$test.swift" -o "$build/$test"
    "$build/$test"
done
