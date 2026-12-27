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
cp "$bin" "$app/Contents/MacOS/Overnotes"

# An ad-hoc signature changes on every build, and macOS would drop the
# Accessibility grant with it. Pinning the designated requirement to the bundle
# identifier keeps the grant across rebuilds.
codesign --force --sign - \
    --identifier dev.hareki.overnotes \
    --requirements '=designated => identifier "dev.hareki.overnotes"' \
    "$app"
echo "$app"
