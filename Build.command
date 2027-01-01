#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
build=$(mktemp -d "${TMPDIR:-/tmp}/typetrack.XXXXXXXX")
trap 'rm -rf "$build"' EXIT
app="$build/TypeTrack.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
universal=0
development=0
for option in "$@"; do
    case "$option" in
        --universal) universal=1 ;;
        --dev) development=1 ;;
        *) echo "Usage: zsh Build.command [--universal] [--dev]" >&2; exit 2 ;;
    esac
done
info="$app/Contents/Info.plist"
identifier=$(plutil -extract CFBundleIdentifier raw "$info")
destination="$PWD/TypeTrack.app"
installer_options=()
if (( development )); then
    if [[ "${TYPETRACK_RELEASE:-0}" == 1 ]]; then
        echo "A release build cannot use --dev." >&2
        exit 2
    fi
    destination="$PWD/.build/Development/TypeTrack Dev.app"
    mkdir -p "$PWD/.build/Development"
    identifier="$identifier.dev"
    installer_options=(-D TYPETRACK_DEV_INSTALLER)
    plutil -replace CFBundleIdentifier -string "$identifier" "$info"
    plutil -replace CFBundleName -string 'TypeTrack Dev' "$info"
    plutil -replace CFBundleDisplayName -string 'TypeTrack Dev' "$info"
    plutil -remove CFBundleURLTypes "$info"
    plutil -remove NSServices "$info"
    plutil -insert TypeTrackDevelopment -bool YES "$info"
    previous=0
    if [[ -f "$destination/Contents/Info.plist" ]]; then
        previous=$(plutil -extract CFBundleVersion raw "$destination/Contents/Info.plist" 2>/dev/null || echo 0)
    fi
    [[ "$previous" == <-> ]] || previous=0
    plutil -replace CFBundleVersion -string "$((previous+1))" "$info"
fi
cp -R Resources/*.lproj "$app/Contents/Resources/"
cp LICENSE Resources/Problems.tsv Resources/NOTICE.txt "$app/Contents/Resources/"
plutil -lint "$app/Contents/Info.plist"
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$build/cache}"
archs=($(uname -m))
if (( universal )); then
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
codesign --force --sign "${TYPETRACK_SIGN_IDENTITY:--}" --identifier "$identifier" "$app"
codesign --verify --deep --strict "$app"
swiftc -swift-version 5 -D LOCAL_INSTALLER "${installer_options[@]}" -parse-as-library -module-cache-path "$CLANG_MODULE_CACHE_PATH" Sources/Installation.swift -o "$build/install"
"$build/install" "$app" "$destination"
echo "Ready: $destination"
