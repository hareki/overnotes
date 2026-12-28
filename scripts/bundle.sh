#!/bin/zsh
# Builds build/<product>.app with the Command Line Tools (no Xcode needed).
# Usage: scripts/bundle.sh [debug|release] [product]
set -euo pipefail
cd "${0:A:h}/.."

configuration="${1:-release}"
product="${2:-Overnotes}"
swift build -c "$configuration" --product "$product"
bin="$(swift build -c "$configuration" --show-bin-path)/$product"
app="build/$product.app"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/Assets.car "$app/Contents/Resources/Assets.car"
cp Resources/MenuBarIconTemplate.svg "$app/Contents/Resources/MenuBarIconTemplate.svg"
cp "$bin" "$app/Contents/MacOS/Overnotes"

# macOS recognizes the app by this requirement, so its permissions survive rebuilds.
# A certificate would add nothing: macOS 27.3 does not check it for access to a single
# app or folder. The hardened runtime stops other programs from loading code into
# Overnotes to share its access.
codesign --force --sign - --options runtime \
    --identifier dev.hareki.overnotes \
    --requirements '=designated => identifier "dev.hareki.overnotes"' \
    "$app"
echo "$app"
