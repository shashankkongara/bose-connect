#!/bin/zsh
# Builds the app, copies it to ~/Applications and starts it now and at every login.
set -e
cd "$(dirname "$0")"
./build.sh
N="Bose Connect.app"; L=local.bosekeeper; P="$HOME/Library/LaunchAgents/$L.plist"; U="gui/$(id -u)"
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
launchctl bootout "$U/$L" 2>/dev/null || true; sleep 2
ditto "$N" "$HOME/Applications/$N"
cat > "$P" <<X
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>$L</string>
<key>ProgramArguments</key><array><string>$HOME/Applications/$N/Contents/MacOS/BoseConnect</string></array>
<key>AssociatedBundleIdentifiers</key><string>$L</string>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
<key>LimitLoadToSessionType</key><string>Aqua</string>
<key>ProcessType</key><string>Interactive</string>
</dict></plist>
X
launchctl bootstrap "$U" "$P"; sleep 3
open "$HOME/Applications/$N"
echo "installed"
