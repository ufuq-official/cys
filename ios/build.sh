#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build dist
rm -rf build/Payload
app=build/Payload/Marsad.app
mkdir -p "$app"
xcrun --sdk macosx clang -isysroot "$(xcrun --sdk macosx --show-sdk-path)" -fobjc-arc -fobjc-arc-exceptions -fblocks Tests/search.m Marsad/Search.m -framework Foundation -lsqlite3 -o build/test-search
build/test-search
xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -isysroot "$(xcrun --sdk iphoneos --show-sdk-path)" -O2 -fobjc-arc -fobjc-arc-exceptions -fblocks Marsad/Main.m Marsad/Search.m -framework Foundation -framework CoreGraphics -framework UIKit -framework WebKit -framework UniformTypeIdentifiers -lsqlite3 -o "$app/Marsad"
cp Marsad/station.html Marsad/Info.plist Marsad/Icon*.png "$app/"
plutil -lint "$app/Info.plist"
xcrun lipo "$app/Marsad" -verify_arch arm64
chmod 755 "$app/Marsad"
rm -f dist/Marsad-unsigned.ipa
(cd build && /usr/bin/zip -q -r ../dist/Marsad-unsigned.ipa Payload)
unzip -tq dist/Marsad-unsigned.ipa
