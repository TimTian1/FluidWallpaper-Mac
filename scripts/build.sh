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
    Sources/*/*.swift -o "$app/Contents/MacOS/FluidWallpaper"
cp Config/Info.plist "$app/Contents/"
cp Resources/{AppIcon.icns,Fluid.metal,Upstream-LICENSE.txt} LICENSE "$app/Contents/Resources/"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
ditto "$app" build/FluidWallpaper.app
echo "Built build/FluidWallpaper.app"

