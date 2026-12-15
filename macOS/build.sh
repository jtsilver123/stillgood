#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out=$(mktemp -d)
app="$out/Stillgood.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Info.plist "$app/Contents/"
plutil -replace CFBundleIdentifier -string app.stillgood.mac "$app/Contents/Info.plist"
cp App.icns World.json index.html "$app/Contents/Resources/"
xcrun swiftc -O -swift-version 5 -module-cache-path "$out/cache" main.swift World.swift Scanner.swift Reset.swift -o "$app/Contents/MacOS/Stillgood"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "$app"
