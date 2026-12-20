#!/bin/sh
# Builds the app into build/ and prints its path. Usage: scripts/build.sh [Debug|Release]
set -eu
cd "$(dirname "$0")/.."
configuration="${1:-Release}"
xcodebuild -project CacheHugger.xcodeproj -scheme CacheHugger -configuration "$configuration" \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData -quiet build
echo "$PWD/build/DerivedData/Build/Products/$configuration/CacheHugger.app"
