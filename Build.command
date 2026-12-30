#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
build=$(mktemp -d "${TMPDIR:-/tmp}/typetrack.XXXXXXXX")
trap 'rm -rf "$build"' EXIT
app="$build/TypeTrack.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
cp -R Resources/*.lproj "$app/Contents/Resources/"
cp LICENSE Resources/Problems.tsv Resources/NOTICE.txt "$app/Contents/Resources/"
plutil -lint "$app/Contents/Info.plist"
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$build/cache}"
archs=($(uname -m))
if [[ "${1:-}" == "--universal" ]]; then
    archs=(arm64 x86_64)
fi
slices=()
for target in "${archs[@]}"; do
    echo "Building TypeTrack for $target…"
    swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -target "${target}-apple-macosx13.0" -Osize -whole-module-optimization Sources/*.swift -o "$build/$target"
    strip -x "$build/$target"
    slices+=("$build/$target")
done
lipo -create "${slices[@]}" -output "$app/Contents/MacOS/TypeTrack"
chmod 755 "$app/Contents/MacOS/TypeTrack"
mkdir -p "$build/AppIcon.iconset"
swift -module-cache-path "$CLANG_MODULE_CACHE_PATH" Resources/Icon.swift "$build/AppIcon.iconset" "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - --identifier local.typetrack.TyporaCompanion "$app"
codesign --verify --deep --strict "$app"
out="TypeTrack.app"
if [[ -e "$out" ]]; then
    out="TypeTrack-$(date +%Y%m%d-%H%M%S).app"
fi
mv "$app" "$out"
echo "Ready: $PWD/$out"
