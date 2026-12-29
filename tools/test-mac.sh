#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist/snapshots
sources=()
for file in mac/*.swift; do
    if [ "$file" != mac/main.swift ]; then sources+=("$file"); fi
done
case "$(uname -m)" in
    x86_64) target=x86_64-apple-macosx10.15 ;;
    arm64) target=arm64-apple-macosx11.0 ;;
    *) exit 1 ;;
esac
xcrun swiftc -swift-version 5 -target "$target" \
    -module-cache-path "${SWIFT_MODULE_CACHE:-$PWD/dist/modules}" \
    "${sources[@]}" tests/native/*.swift -o dist/preview-checks
dist/preview-checks --demo "$@"
