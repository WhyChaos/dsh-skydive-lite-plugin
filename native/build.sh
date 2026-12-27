#!/bin/bash
set -euo pipefail
src="$(cd "$(dirname "$0")" && pwd -P)"
mkdir -p "$src/../bin"
scratch="$(mktemp -d "$src/.build.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT
export SWIFT_MODULECACHE_PATH="$scratch/modules"
export CLANG_MODULE_CACHE_PATH="$SWIFT_MODULECACHE_PATH"
/usr/bin/xcrun --sdk macosx swiftc -swift-version 5 -target arm64-apple-macosx13.0 \
  -module-cache-path "$SWIFT_MODULECACHE_PATH" -Osize -whole-module-optimization \
  "$src/"*.swift -framework AppKit -framework CoreGraphics -o "$scratch/SkydiveLite"
bash "$src/bundle.sh" "$scratch/SkydiveLite"
