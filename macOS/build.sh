#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out=$(mktemp -d)
app="$out/Stillgood.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Info.plist "$app/Contents/"
cp App.icns index.html "$app/Contents/Resources/"
xcrun swiftc -O -swift-version 5 -module-cache-path "$out/cache" main.swift Scanner.swift Reset.swift -o "$app/Contents/MacOS/Stillgood"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "$app"
