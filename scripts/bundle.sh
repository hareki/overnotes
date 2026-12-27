#!/bin/zsh
# Builds build/Overnotes.app with the Command Line Tools (no Xcode needed).
# Usage: scripts/bundle.sh [debug|release]
set -euo pipefail
cd "${0:A:h}/.."

configuration="${1:-release}"
swift build -c "$configuration" --product Overnotes
bin="$(swift build -c "$configuration" --show-bin-path)/Overnotes"
app="build/Overnotes.app"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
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
