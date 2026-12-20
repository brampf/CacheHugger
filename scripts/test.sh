#!/bin/sh
# Runs all tests. Arguments are passed to `swift test`, e.g. --filter DeletionTests.
set -eu
cd "$(dirname "$0")/.."
swift test --package-path Packages/CacheKit --scratch-path build/swiftpm "$@"
