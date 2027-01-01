#!/usr/bin/env bash
# Prepara en Vendor/ todos los motores: descarga los de Ren'Py y Ruffle, comprueba su SHA-256 con
# engines.lock y monta los demás con build_engines.sh.
#
# Uso: scripts/fetch_engines.sh [--demo] [versiones de Ren'Py...]   ("all" = todas las de engines.lock)
# Con --demo los prepara para el simulador y descarga en Vendor/.cache lo que usan las pruebas: un
# juego y el MetalANGLE para simulador.
set -euo pipefail
source "$(dirname "$0")/engines.sh"

RENPY_URL="https://github.com/Cat-Ling/RenPlay/releases/download/engines-v1"
METALANGLE_URL="https://github.com/kakashidinho/metalangle/releases/download/gles3-0.0.8"
RUFFLE_URL="https://github.com/ruffle-rs/ruffle/releases/download/nightly-2027-01-01"
RUFFLE="ruffle-nightly-2027_01_01-web-selfhosted.zip"

DEFAULT_VERSIONS=(7.8.7 8.3.7 8.4.1 8.5.3 8.6.2)
DEMO=0
if [ "${1:-}" = "--demo" ]; then DEMO=1; shift; fi
VERSIONS=("$@")
if [ ${#VERSIONS[@]} -eq 0 ]; then
    VERSIONS=("${DEFAULT_VERSIONS[@]}")
elif [ "${VERSIONS[0]}" = "all" ]; then
    VERSIONS=()
    while IFS= read -r v; do VERSIONS+=("$v"); done \
        < <(sed -n 's/^.* renpy-\(.*\)-engine\.zip$/\1/p' "$LOCK")
fi

rm -rf "$FW_DIR" "$ENG_DIR" "$ROOT/Vendor/Ruffle"
mkdir -p "$CACHE" "$FW_DIR" "$ENG_DIR" "$ROOT/Vendor/Ruffle"

echo "Motores de Ren'Py: ${VERSIONS[*]}"
fetch MetalANGLE.framework.zip "$RENPY_URL/MetalANGLE.framework.zip"
fetch engines-manifest.json "$RENPY_URL/engines-manifest.json"
if [ "$DEMO" = 1 ]; then
    fetch TheQuestionDemo.zip "$RENPY_URL/TheQuestionDemo.zip"
    fetch MetalANGLE.framework.ios.simulator.zip "$METALANGLE_URL/MetalANGLE.framework.ios.simulator.zip"
fi
unzip -q -o "$CACHE/MetalANGLE.framework.zip" -d "$FW_DIR"
for v in "${VERSIONS[@]}"; do
    fetch "renpy-$v-framework.zip" "$RENPY_URL/renpy-$v-framework.zip"
    fetch "renpy-$v-engine.zip" "$RENPY_URL/renpy-$v-engine.zip"
    unzip -q -o "$CACHE/renpy-$v-framework.zip" -d "$FW_DIR"
    cp "$CACHE/renpy-$v-engine.zip" "$ENG_DIR/$v.zip"
done
# La app solo ofrece los motores de este manifiesto cuyo framework y zip están en el bundle.
cp "$CACHE/engines-manifest.json" "$ENG_DIR/engines-manifest.json"

# Ruffle trae dos versiones de su motor: la segunda es para navegadores antiguos.
echo "Ruffle:"
fetch "$RUFFLE" "$RUFFLE_URL/$RUFFLE"
unzip -q -o "$CACHE/$RUFFLE" ruffle.js 'ruffle_web_bg.*.wasm' 'LICENSE_*' -d "$ROOT/Vendor/Ruffle"

if [ "$DEMO" = 1 ]; then
    "$ROOT/scripts/build_engines.sh" --simulador
else
    "$ROOT/scripts/build_engines.sh"
fi
ls "$FW_DIR" "$ENG_DIR" "$ROOT/Vendor/Ruffle"
