#!/bin/zsh
# Undoes scripts/install.sh. Settings and the access to Notes stay.
set -euo pipefail

app="/Applications/Overnotes.app"
info="$app/Contents/Info.plist"
if [[ "$(plutil -extract CFBundleIdentifier raw "$info")" != dev.hareki.overnotes ]]; then
    echo "$app is not Overnotes, leaving it alone." >&2
    exit 1
fi

"$app/Contents/MacOS/Overnotes" --uninstall-agent
# One opened by hand is not launchd's to stop.
pkill -x Overnotes || true
rm -rf "$app"
echo "Removed $app"
