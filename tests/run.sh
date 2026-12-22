#!/bin/zsh
# Runs every test. Windows open nearly invisible for about a minute; leave the mouse and keyboard alone meanwhile.
cd "$(dirname "$0")/.."; O=$(mktemp -d); bad=0
UI=(Panel.swift Room.swift Scope.swift Bars.swift Style.swift Settings.swift MenuBar.swift)
for c in dsp relay; do                          # the sound tests and the window builds all run side by side
  clang -O2 -c $c.c -o $O/$c.o || exit 1
  { clang -O2 $c.c ${c}_test.c -o $O/$c && $O/$c && touch $O/$c.passed } > $O/$c.txt 2>&1 &
done
for t in window menubar; do
  mkdir $O/$t; cp assets/room-*.png $O/$t/
  swiftc -O -swift-version 5 -suppress-warnings -import-objc-header Bridge.h tests/$t/main.swift $UI $O/dsp.o $O/relay.o -o $O/$t/boseconnect-test-$t & 
done; wait
for c in dsp relay; do cat $O/$c.txt; [ -e $O/$c.passed ] || bad=1; done
for t in window menubar; do
  defaults delete boseconnect-test-$t 2>/dev/null
  $O/$t/boseconnect-test-$t || bad=1
  defaults delete boseconnect-test-$t 2>/dev/null
done
rm -rf $O; [ $bad -eq 0 ] && echo "ALL PASSED" || echo "SOMETHING FAILED"; exit $bad
