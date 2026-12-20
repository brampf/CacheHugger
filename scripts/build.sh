#!/bin/sh
# Builds the app into build/ and prints its path. Usage: scripts/build.sh [Debug|Release]
set -eu
cd "$(dirname "$0")/.."
configuration="${1:-Release}"
# The commit shown in the About window. Empty without git, "-dirty" with uncommitted changes.
commit="$(git rev-parse --short HEAD 2>/dev/null || true)"
if [ -n "$commit" ] && [ -n "$(git status --porcelain)" ]; then commit="$commit-dirty"; fi
xcodebuild -project CacheHugger.xcodeproj -scheme CacheHugger -configuration "$configuration" \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData -quiet \
    GIT_COMMIT="$commit" build
echo "$PWD/build/DerivedData/Build/Products/$configuration/CacheHugger.app"
