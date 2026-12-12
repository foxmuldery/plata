#!/bin/bash
# Run from any working directory. Native builds use only installed SDKs and cached dependencies.
set -euo pipefail
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
export PYTHONDONTWRITEBYTECODE=1

bash -n scripts/publish_android_ota.sh
python3 scripts/build_l10n_bundle.py
python3 scripts/test_delivery.py
python3 scripts/pack_previews.py "$temp/previews"
for asset in docs/*.js website/*.js; do node --check "$asset"; done
node --experimental-strip-types scripts/check_worker.mjs

mkdir -p "$temp/scripts"
cp scripts/bake_spectral_luts.py "$temp/scripts/"
python3 "$temp/scripts/bake_spectral_luts.py"
for dir in PLATA/Resources/SpectralLUTs android/app/src/main/assets/spectral_luts; do
    for file in "$dir"/*.bin "$dir"/*.json; do cmp "$file" "$temp/$file"; done
done
echo "Spectral tables verified"

if command -v swiftc >/dev/null; then
    swiftc -frontend -parse PLATA/*/*.swift PLATATests/*.swift Ag47WidgetsExtension/*.swift
    echo "Swift syntax verified"
fi

case "${1:-}" in
    "") ;;
    --android)
        (cd android && "${GRADLE:-gradle}" --offline --no-daemon testDirectDebugUnitTest testPlayDebugUnitTest assembleDirectDebug assemblePlayDebug)
        ;;
    --ios)
        xcodebuild -project PLATA.xcodeproj -scheme PLATA -sdk iphonesimulator \
            -destination "generic/platform=iOS Simulator" -derivedDataPath "$temp/derived" \
            CODE_SIGNING_ALLOWED=NO build-for-testing
        ;;
    *) echo "Usage: $0 [--android|--ios]" >&2; exit 2 ;;
esac
