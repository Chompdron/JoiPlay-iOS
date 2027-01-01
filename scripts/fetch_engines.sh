#!/usr/bin/env bash
# Descarga a Vendor/ los motores Ren'Py precompilados y comprueba su SHA-256 con engines.lock.
#
# Uso: scripts/fetch_engines.sh [--demo] [versiones...]   ("all" = todas las de engines.lock)
# Con --demo descarga también en Vendor/.cache lo que usan las pruebas: un juego y el MetalANGLE
# para simulador.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOCK="$ROOT/engines.lock"
BASE_URL="https://github.com/Cat-Ling/RenPlay/releases/download/engines-v1"
METALANGLE_URL="https://github.com/kakashidinho/metalangle/releases/download/gles3-0.0.8"
FW_DIR="$ROOT/Vendor/Frameworks"
ENG_DIR="$ROOT/Vendor/Engines"
CACHE="${ENGINE_CACHE:-$ROOT/Vendor/.cache}"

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

mkdir -p "$CACHE"
rm -rf "$FW_DIR" "$ENG_DIR"
mkdir -p "$FW_DIR" "$ENG_DIR"

sha256() {
    if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1
}

fetch() {
    local name="$1" url="${2:-$BASE_URL}" expected file
    expected="$(awk -v n="$name" '$2 == n { print $1 }' "$LOCK")"
    if [ -z "$expected" ]; then
        echo "error: $name no está en engines.lock" >&2
        return 1
    fi
    file="$CACHE/$name"
    if [ ! -f "$file" ] || [ "$(sha256 "$file")" != "$expected" ]; then
        curl -fsSL --retry 3 "$url/$name" -o "$file.part"
        if [ "$(sha256 "$file.part")" != "$expected" ]; then
            rm -f "$file.part"
            echo "error: el SHA-256 de $name no coincide con engines.lock" >&2
            return 1
        fi
        mv "$file.part" "$file"
    fi
    echo "  ok $name"
}

echo "Motores: ${VERSIONS[*]}"
fetch MetalANGLE.framework.zip
fetch engines-manifest.json
if [ "$DEMO" = 1 ]; then
    fetch TheQuestionDemo.zip
    fetch MetalANGLE.framework.ios.simulator.zip "$METALANGLE_URL"
fi
unzip -q -o "$CACHE/MetalANGLE.framework.zip" -d "$FW_DIR"
for v in "${VERSIONS[@]}"; do
    fetch "renpy-$v-framework.zip"
    fetch "renpy-$v-engine.zip"
    unzip -q -o "$CACHE/renpy-$v-framework.zip" -d "$FW_DIR"
    cp "$CACHE/renpy-$v-engine.zip" "$ENG_DIR/$v.zip"
done
# La app solo ofrece los motores de este manifiesto cuyo framework y zip están en el bundle.
cp "$CACHE/engines-manifest.json" "$ENG_DIR/engines-manifest.json"
ls "$FW_DIR" "$ENG_DIR"
