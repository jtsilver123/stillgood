#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
for pair in 'Scanner.swift ScanTests.swift' 'Reset.swift ResetTests.swift'; do
 xcrun swiftc -swift-version 5 -module-cache-path "$out/cache" $pair -o "$out/check"
 "$out/check"
done
if command -v node >/dev/null; then node MarkerTests.cjs; fi
