#!/usr/bin/env bash
# Monta en Vendor/Frameworks los motores que se publican como bibliotecas estáticas o como código:
# RPG Maker (mkxp-z), Godot 3.6, 4.4 y 4.8, y el lector de modelos Live2D.
# Lo llama fetch_engines.sh. Necesita un Mac con Xcode.
#
# Uso: scripts/build_engines.sh [--simulador]
set -euo pipefail
source "$(dirname "$0")/engines.sh"

SDK=iphoneos
if [ "${1:-}" = "--simulador" ]; then SDK=iphonesimulator; fi
BUILD="$ROOT/build/motores"
BUILT="$CACHE/montados"
GODOT_URL="https://github.com/godotengine/godot/releases/download"
MKXP_URL="https://github.com/mateo-m/mkxp-z-apple-mobile/releases/download/v45/mkxp-z-ios.tar.gz"
ANGLE_URL="https://github.com/mateo-m/empo-deps/releases/download/angle-2026-12-31/angle-apple-prebuilt.tar.gz"

# framework nombre sdk versión argumentos...
# Compila y enlaza un marco vacío de recursos en $BUILD.
framework() {
    local name="$1" sdk="$2" version="$3" target="arm64-apple-ios27.0" bundle="$BUILD/$1.framework"
    shift 3
    if [ "$sdk" = iphonesimulator ]; then target="$target-simulator"; fi
    mkdir -p "$bundle"
    xcrun --sdk "$sdk" clang++ -target "$target" -dynamiclib -Os \
        -install_name "@rpath/$name.framework/$name" -Wl,-x "$@" -o "$bundle/$name"
    cat > "$bundle/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>$name</string>
    <key>CFBundleIdentifier</key><string>net.joiplay.motor.$name</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>$name</string>
    <key>CFBundlePackageType</key><string>FMWK</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleSupportedPlatforms</key><array><string>iPhoneOS</string></array>
    <key>CFBundleVersion</key><string>1</string>
    <key>MinimumOSVersion</key><string>27.0</string>
</dict>
</plist>
PLIST
}

# Cambia si cambia algo de lo que salen los marcos.
sources_key() {
    (cd "$ROOT" && find engines.lock scripts/build_engines.sh Native -type f | LC_ALL=C sort \
        | while IFS= read -r file; do cat "$file"; done) | shasum -a 256 | cut -c1-16
}

# install_engine marco sdk función argumentos...
# Lo monta con esa función, o reutiliza el que se montó otra vez con las mismas fuentes.
install_engine() {
    local name="$1" sdk="$2" build="$3" packed
    shift 3
    packed="$BUILT/$name-$sdk-$KEY.tar.gz"
    if [ ! -f "$packed" ]; then
        rm -rf "$BUILD"
        mkdir -p "$BUILD" "$BUILT"
        "$build" "$name" "$sdk" "$@"
        rm -f "$BUILT/$name-$sdk-"*.tar.gz
        tar -czf "$packed.part" -C "$BUILD" "$name.framework"
        mv "$packed.part" "$packed"
        rm -rf "$BUILD"
    fi
    tar -xzf "$packed" -C "$FW_DIR"
    echo "  ok $name ($(du -sh "$FW_DIR/$name.framework" | cut -f1 | tr -d ' '))"
}

# La versión 5 de la interfaz la usan Ren'Py 7 y 8 hasta la 8.4, y la 6, desde la 8.5.
build_live2d() {
    local name="$1" sdk="$2" abi="$3"
    shift 3
    framework "$name" "$sdk" "$abi" -x c -std=c99 "$@" \
        -I"$ROOT/Native/Live2D/PurismCore/include" -I"$ROOT/Native/Live2D/PurismCore/src" \
        "$ROOT"/Native/Live2D/PurismCore/src/*.c \
        -exported_symbols_list "$ROOT/Native/Live2D/exports.txt"
    cp "$ROOT/Native/Live2D/PurismCore/LICENSE" "$BUILD/$name.framework/COPYRIGHT.txt"
}

build_rgss() {
    local name="$1" sdk="$2" lib="$BUILD/mkxp/$2/lib" angle="$BUILD/angle/$2/lib"
    fetch mkxp-z-ios.tar.gz "$MKXP_URL"
    fetch angle-apple-prebuilt.tar.gz "$ANGLE_URL"
    mkdir -p "$BUILD/mkxp" "$BUILD/angle"
    tar -xzf "$CACHE/mkxp-z-ios.tar.gz" -C "$BUILD/mkxp"
    tar -xzf "$CACHE/angle-apple-prebuilt.tar.gz" -C "$BUILD/angle"
    framework "$name" "$sdk" 45 \
        -exported_symbols_list "$ROOT/Native/RGSS/exports.txt" \
        -Wl,-force_load,"$lib/libmkxpz-core.a" \
        "$lib/mkxp18-merged.o" "$lib/mkxp19-merged.o" "$lib/mkxp31-merged.o" \
        -L"$lib" -lSDL2 -lSDL2_image -lSDL2_sound -lSDL2_ttf -lfreetype -lpixman-1 \
        -logg -lvorbis -lvorbisfile -ltheora -ltheoradec -lphysfs -luchardet \
        -lopenal -lfluidsynth -lssl -lcrypto -lz -lbz2 -liconv \
        -L"$angle" -lANGLE_static -lEGL_static -lGLESv2_static \
        -framework Foundation -framework UIKit -framework CoreFoundation \
        -framework CoreGraphics -framework CoreVideo -framework CoreAudio \
        -framework AudioToolbox -framework AVFoundation -framework Metal \
        -framework QuartzCore -framework GameController -framework CoreMotion \
        -framework IOSurface -weak_framework CoreBluetooth -weak_framework CoreHaptics
    # El motor busca estas dos carpetas al lado de su binario.
    cp -R "$BUILD/mkxp/assets" "$BUILD/$name.framework/Assets.bundle"
    cp -R "$BUILD/mkxp/$sdk/ruby-stdlib" "$BUILD/$name.framework/Ruby"
    cp "$BUILD/mkxp/licenses.json" "$BUILD/$name.framework/licenses.json"
}

# La biblioteca oficial para simulador es solo para Mac con Intel: run_tests.sh usa la de iPhone.
build_godot() {
    local name="$1" sdk="$2" version="$3" number="$4" platform="$5" library libraries=()
    fetch "godot-$version.zip" "$GODOT_URL/$version-stable/Godot_v$version-stable_export_templates.tpz" \
        "templates/$platform.zip"
    unzip -q -o "$CACHE/godot-$version.zip" '*.release.xcframework/ios-arm64/*.a' \
        'MoltenVK.xcframework/ios-arm64/*.a' 'AccessKit.xcframework/ios-arm64/*.a' -d "$BUILD/godot" || [ $? -eq 11 ]
    for library in "$BUILD/godot/libgodot.$platform.release.xcframework" "$BUILD/godot/MoltenVK.xcframework" \
        "$BUILD/godot/AccessKit.xcframework"; do
        if [ -d "$library" ]; then libraries+=("$library"/ios-arm64/*.a); fi
    done
    framework "$name" "$sdk" "$version" -fobjc-arc -std=c++17 -DGODOT_VERSION="$number" \
        "$ROOT/Native/Godot/GodotHost.mm" "${libraries[@]}" \
        -exported_symbols_list "$ROOT/Native/Godot/exports.txt" -Wl,-dead_strip \
        -framework Foundation -framework UIKit -framework AVFoundation -framework AudioToolbox \
        -framework CoreAudio -framework CoreFoundation -framework CoreGraphics -framework CoreHaptics \
        -framework CoreMedia -framework CoreMotion -framework CoreText -framework CoreVideo \
        -framework GameController -framework IOSurface -framework Metal -weak_framework MetalFX \
        -framework OpenGLES -framework QuartzCore -framework Security
    cp "$ROOT/Native/Godot/licenses/$version/COPYRIGHT.txt" "$BUILD/$name.framework/"
}

KEY="$(sources_key)"
mkdir -p "$FW_DIR"
echo "Motores nativos ($SDK):"
install_engine PurismCore5 "$SDK" build_live2d 5 -DPSM_COMPAT_VERSION=0x05010000L
install_engine PurismCore6 "$SDK" build_live2d 6
install_engine RGSS "$SDK" build_rgss
install_engine Godot36 iphoneos build_godot 3.6.3 30603 iphone
install_engine Godot44 iphoneos build_godot 4.4.1 40401 ios
install_engine Godot48 iphoneos build_godot 4.8 40800 ios
