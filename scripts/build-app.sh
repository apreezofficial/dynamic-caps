#!/bin/sh
# Builds dist/Dynamic Caps.app
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product DynamicCaps
app="dist/Dynamic Caps.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/DynamicCaps" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns scripts/dcaps "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built $app"
