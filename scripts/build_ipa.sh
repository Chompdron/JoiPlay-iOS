#!/usr/bin/env bash
# Compila JoiPlay para iPhone y iPad y deja en dist/ un .ipa sin firmar, para instalarlo con
# AltStore, SideStore o Sideloadly (la firma la ponen ellos).
#
# Uso: scripts/build_ipa.sh [versiones de Ren'Py...]   (las mismas que fetch_engines.sh)
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/fetch_engines.sh "$@"
xcodegen generate --quiet
xcodebuild build -quiet \
    -project JoiPlayiOS.xcodeproj -scheme JoiPlayiOS -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath build/ipa \
    CODE_SIGNING_ALLOWED=NO
app=build/ipa/Build/Products/Release-iphoneos/JoiPlay.app

# Fallos que Xcode no detecta y que solo se verían al abrir un juego en el iPhone.
problems=0
fail() { echo "error: $*" >&2; problems=1; }

xcrun vtool -show-build "$app/JoiPlay" | grep -q 'platform IOS$' || fail "el ejecutable no es para iPhone"
exported="$(xcrun nm -gU "$app/JoiPlay" | awk '{ print $NF }')"
for name in $(grep -ohE 'renplay_self_lib\.renplay_bridge_[a-z_]+' "$app"/RenPy/*.py "$app"/RenPy/*.rpy \
    | sed 's/.*\.//' | sort -u) renplay_launch_engine; do
    grep -qx "_$name" <<< "$exported" || fail "el ejecutable no exporta $name, que usan los scripts"
done
[ -d "$app/Frameworks/MetalANGLE.framework" ] || fail "falta MetalANGLE"
engines=0
for zip in "$app"/Engines/*.zip; do
    version="$(basename "$zip" .zip)"
    name="renpy${version//./_}"
    binary="$app/Frameworks/$name.framework/$name"
    if [ ! -f "$binary" ]; then fail "falta el framework de Ren'Py $version"; continue; fi
    xcrun vtool -show-build "$binary" | grep -q 'platform IOS$' || fail "Ren'Py $version no es para iPhone"
    engines=$((engines + 1))
done
[ "$engines" -gt 0 ] || fail "la app no lleva ningún motor de Ren'Py"
# Los demás motores, con una función que tiene que encontrar la app.
for entry in RGSS:mkxp_run_app Godot36:joi_godot_setup Godot44:joi_godot_setup Godot48:joi_godot_setup \
    PurismCore5:csmGetVersion PurismCore6:csmGetVersion; do
    name="${entry%%:*}"
    binary="$app/Frameworks/$name.framework/$name"
    if [ ! -f "$binary" ]; then fail "falta el motor $name"; continue; fi
    xcrun vtool -show-build "$binary" | grep -q 'platform IOS$' || fail "$name no es para iPhone"
    xcrun nm -gU "$binary" | grep -q " _${entry#*:}\$" || fail "$name no exporta ${entry#*:}"
    engines=$((engines + 1))
done
[ -f "$app/Ruffle/ruffle.js" ] || fail "falta Ruffle"
[ "$problems" -eq 0 ] || exit 1

version="$(plutil -extract CFBundleShortVersionString raw "$app/Info.plist")"
rm -rf build/Payload dist/JoiPlay-*.ipa
mkdir -p build/Payload dist
ditto "$app" build/Payload/JoiPlay.app
(cd build && zip -qry "../dist/JoiPlay-$version.ipa" Payload)
echo "dist/JoiPlay-$version.ipa: $engines motores, $(du -h "dist/JoiPlay-$version.ipa" | cut -f1)"
