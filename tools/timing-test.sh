#!/bin/zsh
# Measures how late the engine sends sound on, and checks for gaps. Give a number of minutes for a long run.
# Needs: the speaker as sound output. Plays an almost silent tone; other sound and the installed app are left alone.
cd "$(dirname "$0")/.."; O=$(mktemp -d); trap 'rm -rf $O' EXIT
for c in dsp relay; do clang -O2 -c $c.c -o $O/$c.o || exit 1; done
swiftc -O -swift-version 5 -import-objc-header Bridge.h tests/timing/main.swift Engine.swift $O/dsp.o $O/relay.o -o $O/timing || exit 1
$O/timing $1
