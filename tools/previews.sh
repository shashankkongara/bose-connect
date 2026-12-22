#!/bin/zsh
# Redraws assets/ (rooms, icon) and the pictures in docs/ from the real interface code.
set -e
cd "$(dirname "$0")/.."; O=$(mktemp -d)
UI=(Panel.swift Room.swift Scope.swift Bars.swift Style.swift Settings.swift MenuBar.swift)
clang -O2 -c dsp.c -o $O/dsp.o
swiftc -O -swift-version 5 -suppress-warnings tools/make-art/main.swift Room.swift -o $O/art; $O/art assets; cp assets/room-*.png $O/
for t in window menu; do swiftc -swift-version 5 -suppress-warnings -import-objc-header Bridge.h tools/preview-$t/main.swift $UI $O/dsp.o -o $O/boseconnect-preview-$t; $O/boseconnect-preview-$t $O; defaults delete boseconnect-preview-$t 2>/dev/null || true; done
cp $O/ui2.png docs/main.png; cp $O/ui3.png docs/modes.png; cp $O/ui5.png docs/icon.png; cp $O/menu.png docs/menu.png
rm -rf $O; echo "previews updated"
