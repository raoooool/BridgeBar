#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="$PWD/.build/BridgeBar.app"
mkdir -p .build/cache .build/BridgeBar.iconset "$app/Contents/"{Resources,MacOS}
swift -module-cache-path "$PWD/.build/cache" Resources/Icon.swift "$PWD/.build/BridgeBar.iconset" "$app/Contents/Resources/BridgeBar.icns"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/Wordmark.png "$app/Contents/Resources/Wordmark.png"
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx13.0" -O -whole-module-optimization \
  -module-cache-path "$PWD/.build/cache" Sources/*.swift -o "$app/Contents/MacOS/BridgeBar"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
# In-place rebuilds otherwise keep the old bundle modification date.
touch "$app"
echo "$app"
