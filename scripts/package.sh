#!/bin/bash
# Package a built application, preserving its bundle structure and code signature.
set -euo pipefail
cd "$(dirname "$0")/.."
app=${1:-build/FluidWallpaper.app}
test -x "$app/Contents/MacOS/FluidWallpaper"
widget="$app/Contents/PlugIns/FluidWallpaperWidget.appex"
test -x "$widget/Contents/MacOS/FluidWallpaperWidget"
test "$(plutil -extract NSExtension.NSExtensionPointIdentifier raw "$widget/Contents/Info.plist")" = 'com.apple.widgetkit-extension'
codesign --verify --strict "$widget"
cmp Resources/Fluid.metal "$app/Contents/Resources/Fluid.metal"
cmp Resources/Upstream-LICENSE.txt "$app/Contents/Resources/Upstream-LICENSE.txt"
codesign --verify --deep --strict "$app"
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")
stem="FluidWallpaper-${version}-arm64"
mkdir -p dist
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto --norsrc --noextattr "$app" "$stage/FluidWallpaper.app"
codesign --verify --deep --strict "$stage/FluidWallpaper.app"
ditto -c -k --norsrc --noextattr --keepParent "$stage/FluidWallpaper.app" "dist/$stem.zip"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -format UDZO -fs HFS+ -volname 'Fluid Wallpaper' -srcfolder "$stage" -ov "dist/$stem.dmg"
hdiutil verify "dist/$stem.dmg"
(cd dist && shasum -a 256 "$stem.zip" "$stem.dmg" > SHA256SUMS.txt)

