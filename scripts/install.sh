#!/bin/zsh
# Installs Overnotes in /Applications and has launchd run it whenever Notes runs.
set -euo pipefail
cd "${0:A:h}/.."

app="/Applications/Overnotes.app"
scripts/bundle.sh release
# Stops the running copy before its files go away, and refuses to replace another app.
scripts/uninstall.sh
ditto build/Overnotes.app "$app"
# A second copy would have the same access to Notes, and show up in Spotlight.
rm -rf build/Overnotes.app
"$app/Contents/MacOS/Overnotes" --install-agent
echo "Installed $app"
