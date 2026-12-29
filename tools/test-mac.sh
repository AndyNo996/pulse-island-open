#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist/snapshots
sources=()
for file in mac/*.swift; do
    if [ "$file" != mac/main.swift ]; then sources+=("$file"); fi
done
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
    -module-cache-path "${SWIFT_MODULE_CACHE:-$PWD/dist/modules}" \
    "${sources[@]}" tests/native/*.swift -o dist/preview-checks
dist/preview-checks --demo
