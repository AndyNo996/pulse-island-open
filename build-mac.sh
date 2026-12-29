#!/bin/bash
# Build the standalone Apple Silicon/Intel app for the current Mac.
set -euo pipefail
cd "$(dirname "$0")"
destination="${1:-dist/Pulse Island Open.app}"
if [ -e "$destination" ]; then
    echo "Choose a free output path. / 请指定空闲的输出路径。" >&2
    exit 1
fi
stage="$(mktemp -d "${TMPDIR:-/tmp}/pulse-open.XXXXXXXX")"
app="$stage/Pulse Island Open.app"
out="$app/Contents"
engine="$out/Resources/pulse"
mkdir -p "$out/MacOS" "$engine/web" "$(dirname "$destination")"
xcrun swiftc -O -whole-module-optimization -swift-version 5 \
    -target "$(uname -m)-apple-macosx14.0" \
    -file-prefix-map "$PWD=." -debug-prefix-map "$PWD=." \
    -module-cache-path "${SWIFT_MODULE_CACHE:-$stage/modules}" \
    mac/*.swift -o "$out/MacOS/PulseIslandOpen"
cp mac/Info.plist "$out/"
cp mac/Pulse.icns "$out/Resources/"
cp server.py board.py signals.py schedules.py "$engine/"
cp web/index.html web/board.css web/app.js "$engine/web/"
plutil -lint "$out/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --deep "$app"
mv "$app" "$destination"
codesign --verify --deep "$destination"
echo "$destination"

