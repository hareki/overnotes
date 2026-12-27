#!/bin/zsh
# Builds build/Overnotes.app with the Command Line Tools (no Xcode needed).
set -euo pipefail
cd "${0:A:h}/.."

swift build -c release
bin="$(swift build -c release --show-bin-path)/Overnotes"
app="build/Overnotes.app"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp "$bin" "$app/Contents/MacOS/Overnotes"

# An ad-hoc signature changes on every build, and macOS would drop the
# Accessibility grant with it. Pinning the designated requirement to the bundle
# identifier keeps the grant across rebuilds.
codesign --force --sign - \
    --identifier dev.hareki.overnotes \
    --requirements '=designated => identifier "dev.hareki.overnotes"' \
    "$app"
echo "$app"
