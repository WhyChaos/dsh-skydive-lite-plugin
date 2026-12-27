#!/bin/bash
set -euo pipefail
src="$(cd "$(dirname "$0")" && pwd -P)"
bundle="$src/../bin/SkydiveLite.app"
mkdir -p "$bundle/Contents/MacOS"
cp "$src/Info.plist" "$bundle/Contents/Info.plist"
cp "$1" "$bundle/Contents/MacOS/SkydiveLite"
/usr/bin/codesign --force --sign - --timestamp=none "$bundle"
/usr/bin/codesign --verify --strict "$bundle"
"$bundle/Contents/MacOS/SkydiveLite" --self-test
