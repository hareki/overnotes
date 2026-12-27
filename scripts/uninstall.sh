#!/bin/zsh
# Undoes scripts/install.sh, also when the app is already gone. Settings and the
# access to Notes stay.
set -euo pipefail

app="/Applications/Overnotes.app"
agent="dev.hareki.overnotes.agent"
if [[ -e "$app" && "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" != dev.hareki.overnotes ]]; then
    echo "$app is another app, leaving it alone." >&2
    exit 1
fi

launchctl bootout "gui/$UID/$agent" 2>/dev/null || true
rm -f ~/Library/LaunchAgents/"$agent.plist"
# One opened by hand is not launchd's to stop.
pkill -x Overnotes || true
rm -rf "$app"
echo "Removed any installed Overnotes"
