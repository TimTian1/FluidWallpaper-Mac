#!/bin/bash
# Native Apple Silicon build using Xcode or the standalone Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
stage=$(mktemp -d "$PWD/build/staging.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/FluidWallpaper.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun --sdk macosx swiftc -swift-version 5 -O -whole-module-optimization \
    -sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos13.0 \
    Sources/*/*.swift Shared/*.swift -o "$app/Contents/MacOS/FluidWallpaper"
widget="$app/Contents/PlugIns/FluidWallpaperWidget.appex"
mkdir -p "$widget/Contents/MacOS"
xcrun --sdk macosx swiftc -swift-version 5 -O -whole-module-optimization \
    -sdk "$(xcrun --sdk macosx --show-sdk-path)" -target arm64-apple-macos14.0 \
    -D FLUID_LINK_CONTROLS -parse-as-library -application-extension -Xlinker -e -Xlinker _NSExtensionMain Widget/*.swift Shared/*.swift -o "$widget/Contents/MacOS/FluidWallpaperWidget"
cp Widget/Info.plist "$widget/Contents/"
codesign --force --sign - --timestamp=none --entitlements Config/Widget.entitlements "$widget"
cp Config/Info.plist "$app/Contents/"
cp Resources/{AppIcon.icns,Fluid.metal,Upstream-LICENSE.txt} LICENSE "$app/Contents/Resources/"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
# Install a complete fresh bundle so removed resources cannot survive a rebuild.
destination="$PWD/build/FluidWallpaper.app"
if [[ -e "$destination" ]]; then
    mv "$destination" "$stage/previous.app"
fi
if ! mv "$app" "$destination"; then
    if [[ -d "$stage/previous.app" ]]; then mv "$stage/previous.app" "$destination"; fi
    exit 1
fi
codesign --verify --deep --strict "$destination"
echo "Built build/FluidWallpaper.app"

