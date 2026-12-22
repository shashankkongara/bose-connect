#!/bin/zsh
# Builds "Bose Connect.app" next to this script.
set -e
cd "$(dirname "$0")"
A="Bose Connect.app"; O=$(mktemp -d)
mkdir -p "$A/Contents/MacOS" "$A/Contents/Resources"; cp Info.plist "$A/Contents/"; cp assets/room-*.png "$A/Contents/Resources/"
I=$O/AppIcon.iconset; mkdir $I
for s in 16 32 128 256 512; do sips -z $s $s assets/icon.png --out $I/icon_${s}x$s.png >/dev/null; sips -z $((s*2)) $((s*2)) assets/icon.png --out $I/icon_${s}x$s@2x.png >/dev/null; done
iconutil -c icns $I -o "$A/Contents/Resources/AppIcon.icns"
for c in dsp relay; do clang -O2 -Wall -mmacosx-version-min=14.4 -c $c.c -o $O/$c.o; done
swiftc -O -swift-version 5 -target arm64-apple-macos14.4 -import-objc-header Bridge.h main.swift Engine.swift Panel.swift Room.swift Scope.swift Bars.swift Style.swift Settings.swift MenuBar.swift $O/dsp.o $O/relay.o -o "$A/Contents/MacOS/BoseConnect"
codesign --force -s - "$A"; codesign -v "$A"; echo built
