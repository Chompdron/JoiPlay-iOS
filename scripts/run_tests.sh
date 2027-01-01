#!/usr/bin/env bash
# Pruebas en el simulador de iPhone: las unitarias, las que juegan a «The Question» con cada motor de
# Ren'Py (PlayTests) y las que abren un juego mínimo con los demás motores (EngineTests).
# Necesita un Mac con Apple Silicon. Deja en dist/ los resultados y las capturas.
#
# Uso: scripts/run_tests.sh [versiones de Ren'Py...]   (las mismas que fetch_engines.sh)
# Con SOLO="EngineTests PlayTests/testScreens ..." ejecuta esas pruebas de la interfaz y no todas, y con
# SIMULADOR="iPad" usa ese modelo.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/fetch_engines.sh --demo "$@"

# Si el Mac va lento, aquí se ve por qué: qué programas ocupan el procesador en cada momento.
mkdir -p dist
while sleep 20; do
    date +%H:%M:%S
    sysctl -n vm.loadavg
    ps -Aceo pcpu,comm -r | sed -n 2,7p
done > dist/carga.txt 2>&1 &
trap 'kill %1 2>/dev/null' EXIT

# Los motores publicados son solo para iPhone. El simulador de un Mac con Apple Silicon ejecuta el
# mismo código arm64: basta con declarar su plataforma y volver a firmarlos. build_ipa.sh los
# descarga de nuevo, así que estas copias nunca acaban en el .ipa.
# MetalANGLE es la excepción: lleva dentro sombreadores compilados solo para iPhone, así que se usa
# la versión para simulador de la misma publicación oficial.
unzip -q -o Vendor/.cache/MetalANGLE.framework.ios.simulator.zip -d Vendor/Frameworks
angle=Vendor/Frameworks/MetalANGLE.framework/MetalANGLE
xcrun lipo "$angle" -thin arm64 -output "$angle.arm64"
mv "$angle.arm64" "$angle"
for framework in Vendor/Frameworks/*.framework; do
    binary="$framework/$(basename "$framework" .framework)"
    xcrun vtool -set-build-version iossim 15.0 26.0 -replace -output "$binary.sim" "$binary"
    mv "$binary.sim" "$binary"
    plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' "$framework/Info.plist"
    codesign --force --sign - "$framework"
done

xcodegen generate --quiet
simulator="$(python3 scripts/pick_simulator.py "${SIMULADOR:-}")"

rm -rf dist/unitarias.xcresult dist/juego.xcresult dist/capturas dist/registros
touch build/inicio 2>/dev/null || { mkdir -p build; touch build/inicio; }
common=(-project JoiPlayiOS.xcodeproj -scheme JoiPlayiOS -destination "id=$simulator"
        -derivedDataPath build/tests -parallel-testing-enabled NO)
# Una prueba atascada no puede gastar el tiempo de las demás.
limits=(-test-timeouts-enabled YES -default-test-execution-time-allowance "${LIMITE:-600}"
        -maximum-test-execution-time-allowance "${LIMITE:-600}")
paso() { echo "== $* ($(date +%H:%M:%S), carga $(sysctl -n vm.loadavg))"; }
paso "compilar"
xcodebuild build-for-testing -quiet "${common[@]}"
# No antes: al arrancar, el simulador ocupa todo el procesador durante un rato.
paso "arrancar el simulador"
xcrun simctl boot "$simulator" 2>/dev/null || true
xcrun simctl bootstatus "$simulator" -b >/dev/null

status=0
paso "pruebas unitarias"
xcodebuild test-without-building "${common[@]}" "${limits[@]}" -only-testing:JoiPlayTests \
    -resultBundlePath dist/unitarias.xcresult || status=1

paso "preparar los juegos"
xcrun simctl install "$simulator" build/tests/Build/Products/Debug-iphonesimulator/JoiPlay.app
data="$(xcrun simctl get_app_container "$simulator" net.joiplay.ios data)"
python3 scripts/make_demo_games.py "$data" Vendor/.cache/TheQuestionDemo.zip Vendor/Engines/*.zip
# La primera vez que sale el teclado, iOS lo tapa con una explicación.
xcrun simctl spawn "$simulator" defaults write com.apple.keyboard.preferences \
    DidShowContinuousPathIntroduction -bool true || true
chosen=(-only-testing:JoiPlayUITests)
if [[ -n "${SOLO:-}" ]]; then
    chosen=()
    for name in $SOLO; do chosen+=("-only-testing:JoiPlayUITests/$name"); done
fi
# El primer arranque es el más lento, y en un Mac cargado XCTest se cansa de esperarlo.
xcrun simctl launch "$simulator" net.joiplay.ios >/dev/null && sleep 10 || true
xcrun simctl terminate "$simulator" net.joiplay.ios || true
paso "pruebas con juegos"
# Las que fallan se repiten una vez: el registro dice cuáles han sido.
xcodebuild test-without-building "${common[@]}" "${limits[@]}" "${chosen[@]}" \
    -retry-tests-on-failure -test-iterations 2 \
    -resultBundlePath dist/juego.xcresult || status=1

paso "recoger los resultados"
xcrun xcresulttool export attachments --path dist/juego.xcresult --output-path dist/capturas || true
data="$(xcrun simctl get_app_container "$simulator" net.joiplay.ios data)"
cp -R "$data/Library/Application Support/logs" dist/registros || true
# Si falla el servicio gráfico del simulador, su informe queda en el Mac.
find ~/Library/Logs/DiagnosticReports -newer build/inicio \( -name '*Metal*' -o -name 'JoiPlay*' \) \
    -exec cp {} dist/registros/ \; 2>/dev/null || true
for log in dist/registros/*/{renplay_session,rpgmaker,godot,godot-consola}.log; do
    [ -f "$log" ] || continue
    echo "== $log"
    tail -n 20 "$log" || true
done
exit "$status"
