#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
scratch=$(mktemp -d "${TMPDIR:-/tmp}/typetrack-tests.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
swiftc -D TYPETRACK_TESTS -swift-version 5 -target "$(uname -m)-apple-macosx13.0" -module-cache-path "${CLANG_MODULE_CACHE_PATH:-$scratch/cache}" Sources/*.swift Tests/*.swift -o "$scratch/checks"
"$scratch/checks" Resources/Problems.tsv "$scratch" "$@"
