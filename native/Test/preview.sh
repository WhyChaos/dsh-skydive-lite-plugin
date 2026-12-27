#!/bin/bash
set -euo pipefail
src="$(cd "$(dirname "$0")/.." && pwd -P)"
target="${1:?Pass output folder}"
mkdir -p "$target"
scratch="$(mktemp -d "$src/.test.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT
/usr/bin/xcrun --sdk macosx swiftc -D PREVIEW -swift-version 5 -target arm64-apple-macosx13.0 \
  -module-cache-path "${SWIFT_MODULECACHE_PATH:-$scratch/modules}" -Onone \
  "$src/"*.swift "$src/Test/Preview.swift" "$src/Test/InkPreview.swift" -framework AppKit -framework CoreGraphics -o "$scratch/Preview"
"$scratch/Preview" "$target" "${@:2}"
