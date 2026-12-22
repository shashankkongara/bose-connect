#!/bin/zsh
# Stops the app and removes it, its login item, settings and log.
launchctl bootout "gui/$(id -u)/local.bosekeeper" 2>/dev/null
rm -rf "$HOME/Applications/Bose Connect.app"
rm -f "$HOME/Library/LaunchAgents/local.bosekeeper.plist" "$HOME/Library/Logs/BoseConnect.log"
defaults delete local.bosekeeper 2>/dev/null
echo "removed"
