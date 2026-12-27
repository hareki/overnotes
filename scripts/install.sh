#!/bin/zsh
# Installs Overnotes in /Applications and has launchd run it whenever Notes runs.
set -euo pipefail
cd "${0:A:h}/.."

app="/Applications/Overnotes.app"
info="$app/Contents/Info.plist"
if [[ -e "$app" && "$(plutil -extract CFBundleIdentifier raw "$info")" != dev.hareki.overnotes ]]; then
    echo "$app is another app, leaving it alone." >&2
    exit 1
fi

scripts/bundle.sh release
# Stop the running copy before its files go away.
build/Overnotes.app/Contents/MacOS/Overnotes --uninstall-agent
# One opened by hand is not launchd's to stop.
pkill -x Overnotes || true
rm -rf "$app"
ditto build/Overnotes.app "$app"
"$app/Contents/MacOS/Overnotes" --install-agent
echo "Installed $app"
