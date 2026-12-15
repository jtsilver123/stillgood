#!/bin/bash
set -eu
cd "$(dirname "$0")"
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
cp App/World.json "$d/"
xcrun swiftc -module-cache-path "$d/cache" App/{Match,Scope,World,ProfileStore}.swift Tests/MobileTests.swift -o "$d/logic"
"$d/logic"
xcrun swiftc -module-cache-path "$d/cache" App/Scanner.swift Tests/ScanTests.swift -o "$d/scan"
"$d/scan"
xcrun swiftc -module-cache-path "$d/cache" App/Sync.swift Tests/SyncChecks.swift -o "$d/sync"
"$d/sync"
