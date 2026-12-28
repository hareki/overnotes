#!/bin/zsh
# Checks the installed Overnotes in Notes itself: the styles it gives, fast typing, and how
# long conversions take at any length. Install the code to test first.
# Usage: scripts/live-test.sh [styles] [typing] [speed]
#
# Takes about two minutes, in a note of its own that it opens again each time. Leave the
# keyboard and the mouse alone, or it stops.
set -euo pipefail
cd "${0:A:h}/.."

for part in "$@"; do
    [[ $part == (styles|typing|speed) ]] || { echo "Usage: scripts/live-test.sh [styles] [typing] [speed]" >&2; exit 1 }
done

identity() { otool -l "$1" | awk '/uuid/ { print $2 }' }
installed="/Applications/Overnotes.app/Contents/MacOS/Overnotes"
swift build -c release --product Overnotes
if [[ "$(identity "$installed")" != "$(identity "$(swift build -c release --show-bin-path)/Overnotes")" ]]; then
    echo "The installed Overnotes is not built from this code. Run scripts/install.sh first." >&2
    exit 1
fi

swift build --product LiveTest
app="build/LiveTest.app"
output="$(mktemp)"
# It is no child of this script, so it would go on typing.
stop() { pkill -f "$PWD/$app/Contents/MacOS/" || true }
stop
trap 'stop; rm -rf "$app" "$output"' EXIT
trap 'exit 130' INT TERM
mkdir -p "$app/Contents/MacOS"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp "$(swift build --show-bin-path)/LiveTest" "$app/Contents/MacOS/Overnotes"
# It needs the access to Notes that Overnotes has, which macOS grants by this requirement.
codesign --force --sign - --identifier dev.hareki.overnotes \
    --requirements '=designated => identifier "dev.hareki.overnotes"' "$app"
# Opened as an app, because access would otherwise be up to the terminal.
open -n -g -W --stdout "$output" --stderr "$output" "$app" --args "$@" || true
cat "$output"
[[ "$(tail -n 1 "$output")" == "All passed" ]]
