#!/bin/zsh
# Builds build/Overnotes.app with the Command Line Tools (no Xcode needed).
# Usage: scripts/bundle.sh [debug|release]
set -euo pipefail
cd "${0:A:h}/.."

if [[ "$(security find-identity -p codesigning)" != *'"Overnotes Signing"'* ]]; then
    echo "Run scripts/certificate.sh first: there is no certificate to sign with." >&2
    exit 1
fi

configuration="${1:-release}"
swift build -c "$configuration" --product Overnotes
bin="$(swift build -c "$configuration" --show-bin-path)/Overnotes"
app="build/Overnotes.app"

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp "$bin" "$app/Contents/MacOS/Overnotes"

# macOS keeps the permissions of whatever this certificate signs. The hardened
# runtime stops other programs from loading code into Overnotes to share them.
codesign --force --sign "Overnotes Signing" --options runtime \
    --identifier dev.hareki.overnotes \
    "$app"
echo "$app"
