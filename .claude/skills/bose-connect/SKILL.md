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
4. If the sound path changed (`Engine.swift`, `relay.c`, `dsp.c`), run `tools/timing-test.sh` with the speaker on. It runs beside the installed app and is almost silent. For a big change, also run `tools/timing-test.sh 31` in the background.
5. Run `tests/run.sh`. Ask the user to leave the mouse alone for about two minutes. A lost click or a panel that closes early usually means focus moved to another app, so rerun before changing code.
6. Install with `./install.sh`. It opens the window and restarts the app, which briefly interrupts sound.
7. Confirm it live (below), then commit. Push only when the user asks.

When the layout moves, update the click positions in `tests/window/main.swift` and `tests/menubar/main.swift`. They are points from the top left.

## Check it live

```bash
kill -USR1 $(pgrep -x BoseConnect); sleep 1; tail -5 ~/Library/Logs/BoseConnect.log
```

This logs sound levels in and out, the current values and, when the window is open, the frame rate. It resets each time, so send it twice a few seconds apart. Healthy:

- `tone on` then `tone receiving audio` after starting
- `in` above 0 while music plays
- `timing: holding` about 28 ms and `breaks 0`. Breaks that keep growing mean sound is dropping out. The brackets say what the last one looked like.
- 60 or 120 fps depending on the display, with almost no late frames
- Around 3% of a core with a still icon and 7% with the live icon, window closed. With the window open and music playing, 25 to 45%.

Exactly one copy should run: `pgrep -x BoseConnect | wc -l`.

## When something is wrong

| Sign | Likely cause |
|---|---|
| Stops after `started` or `keep-alive on` | macOS is showing a permission pop-up. Only the user can answer it. |
| `tone got only silence` | Audio permission is off: System Settings > Privacy & Security > Screen & System Audio Recording |
| No sound anywhere, audio calls hang, `coreaudiod` busy | The audio service is stuck. Stop the app, then ask the user to run `sudo killall coreaudiod`. Never handle their password. |
| Sound behind the picture | Run `tools/timing-test.sh`. Added delay should be about 44 ms. A quarter of a second means the tap and speaker are sharing an aggregate device again. |
| `tone stood still, starting again` | An audio callback stopped, so the app restarted the engine. Once after sleep is fine, repeatedly is not. |
| Wrong or no speaker | Right-click the menu bar icon > Speaker. Headphones are never picked automatically. |
| Speaker stays away after a new build | macOS may be asking for Bluetooth permission again. The app waits, with nothing in its log, until the user answers. |
| Bars stutter | Check `frames:` in the log. Something is probably blocking the display link thread or sharing its drawables. |
| Two entries under Background App Activity | The app and its login item. `AssociatedBundleIdentifiers` in the login item links them. |

## What was learned

- The Bluetooth and AirPlay entries for the speaker can share a name. Rename the Bluetooth one in System Settings.
- The Bluetooth output reports 250 to 350 ms of delay. `Scope` reads that far back so the bars match what is heard.
- Tap and speaker in one aggregate device added 264 ms: macOS lines the tap up with the speaker's reported latency. Players only allow for the speaker's own 239 ms, so lips were off. Two devices joined by a ring buffer (`relay.c`) add 43.5 ms by clock: 28 held in the relay, 12 for the speaker's next buffer and 4 for the limiter.
- The tap runs on the speaker's own clock (44100.02 Hz for both), and with tap auto-start off its callbacks keep coming through silence. With auto-start on they can stop. The drift correction is therefore a safety net and normally shows 0 ppm.
- The tap-only device accepts a small buffer (128). The speaker's own buffer is left at its default.
- 13 of the 28 ms are spare sound for late callbacks (`MARGIN`). With 3 ms, one long run had 5 breaks in its first five minutes and only settled at 13. The cause of that run was never found. Don't lower it for a shorter delay.
- When the Mac is very busy, macOS logs `Audio IO Overload` for several apps at once and sound is lost before or after this app. `tools/timing-test.sh` counts these apart from its own gaps. The relay must not add delay for them.
- The speaker's reported delay can jump while playing (251 to 351 ms was seen). `followLag()` keeps the bars in step. The old single-device engine added 367 ms at that point, the relay still 43.5.
- SwiftUI's canvas and SceneKit shared the main thread and drew the bars at 18 fps. Moving them to Metal with their own display link fixed it.
- macOS copies a menu bar icon to every display each time it changes. At 15 changes a second that cost 15% of a core, so the live icon runs at 8 and skips small changes.
- Starting the app twice in quick succession made two copies, both processing sound. That is why the lock exists.
- An unused speaker drops after about 18 minutes, because the keep-alive noise only plays while it is the output. Reconnecting it then beeped over the user's headphones, so the app now waits until they are gone. The log says `headphones in use, leaving the speaker alone`.
- Every new build has a new signature, so macOS can ask for permissions again. Tell the user to expect it, and check the first reconnect after installing.
- `launchctl bootout` does nothing if the app was opened by hand. Then use a normal quit: `osascript -e 'tell application id "local.bosekeeper" to quit'`, and check it is gone before copying the new one.
- Bose's own network controls need a Bose account sign-in and are unofficial, so they were left out.

## Still open

- Staying connected through a long silence is not proven yet. `tools/idle-test.sh` must report `STAYED CONNECTED`. Update this line once it does.

After editing this file, copy it to `~/.claude/skills/bose-connect/SKILL.md` so it also works outside the repo.
