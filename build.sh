#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=".build/TodayCatOpen.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/TodayCat.iconset
flags=(-swift-version 5 -target arm64-apple-macos14.0)
xcrun swiftc "${flags[@]}" Sources/Cat.swift Tools/Icon.swift -o .build/icon
.build/icon .build/TodayCat.iconset
iconutil -c icns .build/TodayCat.iconset -o "$app/Contents/Resources/TodayCat.icns"
cp Info.plist "$app/Contents/Info.plist"
xcrun swiftc "${flags[@]}" -whole-module-optimization -Onone Sources/*.swift -o "$app/Contents/MacOS/TodayCat"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose=2 "$app"
echo "$app"
