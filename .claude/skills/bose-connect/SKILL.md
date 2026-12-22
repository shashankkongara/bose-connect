---
name: bose-connect
description: Build, change, debug, test, install or release Bose Connect, the user's macOS menu bar app that keeps a Bluetooth speaker connected and shapes its sound (Swift, SwiftUI, SceneKit, Metal, C DSP). Use for anything about its speaker connection, sound controls, live bars, modes, settings, icons or menu bar panel. Repo github.com/shashankkongara/bose-connect, Mac working copy ~/Documents/Projects/bose-connect.
---

# Working on Bose Connect

Read `CLAUDE.md` in the repo first: it has the rules, commands and file map. This skill covers the workflow and what was learned building the app.

## Change something

1. Work in `~/Documents/Projects/bose-connect`. Run `git status` and `git pull --ff-only` first.
2. Edit, then run `./build.sh`. It must print `built`. If a build fails, don't trust test output: it may come from an old binary.
3. For anything visible, run `tools/previews.sh` and look at the pictures in `docs/`. Check a light room (Natural or Podcast) and a dark one.
4. Run `tests/run.sh`. Ask the user to leave the mouse alone for about two minutes. A lost click or a panel that closes early usually means focus moved to another app, so rerun before changing code.
5. Install with `./install.sh`. It opens the window and restarts the app, which briefly interrupts sound.
6. Confirm it live (below), then commit. Push only when the user asks.

When the layout moves, update the click positions in `tests/window/main.swift` and `tests/menubar/main.swift`. They are points from the top left.

## Check it live

```bash
kill -USR1 $(pgrep -x BoseConnect); sleep 1; tail -5 ~/Library/Logs/BoseConnect.log
```

This logs sound levels in and out, the current values and, when the window is open, the frame rate. It resets each time, so send it twice a few seconds apart. Healthy:

- `tone on` then `tone receiving audio` after starting
- `in` above 0 while music plays
- 60 or 120 fps depending on the display, with almost no late frames
- Around 3% of a core with a still icon and 7% with the live icon, window closed. With the window open and music playing, 25 to 45%.

Exactly one copy should run: `pgrep -x BoseConnect | wc -l`.

## When something is wrong

| Sign | Likely cause |
|---|---|
| Stops after `started` or `keep-alive on` | macOS is showing a permission pop-up. Only the user can answer it. |
| `tone got only silence` | Audio permission is off: System Settings > Privacy & Security > Screen & System Audio Recording |
| No sound anywhere, audio calls hang, `coreaudiod` busy | The audio service is stuck. Stop the app, then ask the user to run `sudo killall coreaudiod`. Never handle their password. |
| Wrong or no speaker | Right-click the menu bar icon > Speaker. Headphones are never picked automatically. |
| Bars stutter | Check `frames:` in the log. Something is probably blocking the display link thread or sharing its drawables. |
| Two entries under Background App Activity | The app and its login item. `AssociatedBundleIdentifiers` in the login item links them. |

## What was learned

- The Bluetooth and AirPlay entries for the speaker can share a name. Rename the Bluetooth one in System Settings.
- The Bluetooth output reports about 250 ms of delay. `Scope` reads that far back so the bars match what is heard.
- SwiftUI's canvas and SceneKit shared the main thread and drew the bars at 18 fps. Moving them to Metal with their own display link fixed it.
- macOS copies a menu bar icon to every display each time it changes. At 15 changes a second that cost 15% of a core, so the live icon runs at 8 and skips small changes.
- Starting the app twice in quick succession made two copies, both processing sound. That is why the lock exists.
- Bose's own network controls need a Bose account sign-in and are unofficial, so they were left out.

## Still open

- Staying connected through a long silence is not proven yet. `tools/idle-test.sh` must report `STAYED CONNECTED`. Update this line once it does.

After editing this file, copy it to `~/.claude/skills/bose-connect/SKILL.md` so it also works outside the repo.
