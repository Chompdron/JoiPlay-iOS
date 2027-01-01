# Lo que comparten fetch_engines.sh y build_engines.sh. Se usa con `source`.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCK="$ROOT/engines.lock"
CACHE="${ENGINE_CACHE:-$ROOT/Vendor/.cache}"
FW_DIR="$ROOT/Vendor/Frameworks"
ENG_DIR="$ROOT/Vendor/Engines"

sha256() {
    if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1
}

# fetch archivo url [archivo de dentro del .zip remoto]
# Descarga en Vendor/.cache y comprueba el SHA-256 con engines.lock.
fetch() {
    local name="$1" url="$2" inner="${3:-}" expected file
    expected="$(awk -v n="$name" '$2 == n { print $1 }' "$LOCK")"
    if [ -z "$expected" ]; then
        echo "error: $name no está en engines.lock" >&2
        return 1
    fi
    file="$CACHE/$name"
    if [ ! -f "$file" ] || [ "$(sha256 "$file")" != "$expected" ]; then
        mkdir -p "$CACHE"
        if [ -n "$inner" ]; then
            python3 "$ROOT/scripts/remote_zip.py" "$url" "$inner" "$file.part"
        else
            curl -fsSL --retry 3 "$url" -o "$file.part"
        fi
        if [ "$(sha256 "$file.part")" != "$expected" ]; then
            rm -f "$file.part"
            echo "error: el SHA-256 de $name no coincide con engines.lock" >&2
            return 1
        fi
        mv "$file.part" "$file"
    fi
    echo "  ok $name"
}
