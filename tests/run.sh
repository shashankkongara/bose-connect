#!/bin/zsh
# Runs every test. Windows open nearly invisible for about a minute; leave the mouse and keyboard alone meanwhile.
cd "$(dirname "$0")/.."; O=$(mktemp -d); bad=0
UI=(Panel.swift Room.swift Scope.swift Bars.swift Style.swift Settings.swift MenuBar.swift)
clang -O2 dsp.c dsp_test.c -o $O/dsp && $O/dsp || bad=1
clang -O2 -c dsp.c -o $O/dsp.o
for t in window menubar; do
  mkdir $O/$t; cp assets/room-*.png $O/$t/
  swiftc -O -swift-version 5 -suppress-warnings -import-objc-header Bridge.h tests/$t/main.swift $UI $O/dsp.o -o $O/$t/boseconnect-test-$t & 
done; wait
for t in window menubar; do
  defaults delete boseconnect-test-$t 2>/dev/null
  $O/$t/boseconnect-test-$t || bad=1
  defaults delete boseconnect-test-$t 2>/dev/null
done
rm -rf $O; [ $bad -eq 0 ] && echo "ALL PASSED" || echo "SOMETHING FAILED"; exit $bad
