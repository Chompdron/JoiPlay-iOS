#!/usr/bin/env bash
# Pruebas en el simulador de iPhone: las unitarias y una que juega a «The Question» con cada motor.
# Necesita un Mac con Apple Silicon. Deja en dist/ los resultados y las capturas.
#
# Uso: scripts/run_tests.sh [versiones de Ren'Py...]   (las mismas que fetch_engines.sh)
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/fetch_engines.sh --demo "$@"

# Los motores publicados son solo para iPhone. El simulador de un Mac con Apple Silicon ejecuta el
# mismo código arm64: basta con declarar su plataforma y volver a firmarlos. build_ipa.sh los
# descarga de nuevo, así que estas copias nunca acaban en el .ipa.
for framework in Vendor/Frameworks/*.framework; do
    binary="$framework/$(basename "$framework" .framework)"
    xcrun vtool -set-build-version iossim 15.0 26.0 -replace -output "$binary.sim" "$binary"
    mv "$binary.sim" "$binary"
    plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' "$framework/Info.plist"
    codesign --force --sign - "$framework"
done

xcodegen generate --quiet
simulator="$(python3 scripts/pick_simulator.py)"
xcrun simctl boot "$simulator" 2>/dev/null || true

rm -rf dist/unitarias.xcresult dist/juego.xcresult dist/capturas dist/registros
mkdir -p dist
common=(-project JoiPlayiOS.xcodeproj -scheme JoiPlayiOS -destination "id=$simulator"
        -derivedDataPath build/tests -parallel-testing-enabled NO)
xcodebuild build-for-testing -quiet "${common[@]}"

status=0
xcodebuild test-without-building "${common[@]}" -only-testing:JoiPlayTests \
    -resultBundlePath dist/unitarias.xcresult || status=1

xcrun simctl bootstatus "$simulator" -b >/dev/null
xcrun simctl install "$simulator" build/tests/Build/Products/Debug-iphonesimulator/JoiPlay.app
data="$(xcrun simctl get_app_container "$simulator" net.joiplay.ios data)"
python3 scripts/make_demo_games.py "$data" Vendor/.cache/TheQuestionDemo.zip Vendor/Engines/*.zip
xcodebuild test-without-building "${common[@]}" -only-testing:JoiPlayUITests \
    -resultBundlePath dist/juego.xcresult || status=1

xcrun xcresulttool export attachments --path dist/juego.xcresult --output-path dist/capturas || true
data="$(xcrun simctl get_app_container "$simulator" net.joiplay.ios data)"
cp -R "$data/Library/Application Support/logs" dist/registros || true
for log in dist/registros/*/renplay_session.log; do
    echo "== $log"
    tail -n 20 "$log" || true
done
exit "$status"
