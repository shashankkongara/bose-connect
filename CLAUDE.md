# Bose Connect: project instructions

A macOS menu bar app that keeps one Bluetooth speaker connected and shapes all system sound sent to it. Swift, SwiftUI, SceneKit, Metal and a small C sound engine. No Xcode project and no dependencies.

For how to work on it step by step, use the `bose-connect` skill in `.claude/skills/bose-connect/`.

## Commands

| Do | Run |
|---|---|
| Build `Bose Connect.app` here | `./build.sh` |
| Build, install to `~/Applications`, start at login | `./install.sh` |
| All tests, about 2 minutes | `tests/run.sh` |
| Redraw icon, rooms and README pictures | `tools/previews.sh` |
| Measure lip-sync delay and gaps on the real speaker, about 30 seconds (add minutes for a long run) | `tools/timing-test.sh` |
| Check that the speaker survives silence | `tools/idle-test.sh` (up to 2 hours, run in the background) |

## Rules

- **Never risk the user's sound.** Stop the app only with `launchctl bootout` or a normal quit, never `kill -9`. It must release its audio tap. Two copies running at once, then killed, once appeared to lock up `coreaudiod` until it was restarted with `sudo`.
- **One copy only.** The lock at the bottom of `main.swift` enforces it. Keep it.
- **Keep the bundle id `local.bosekeeper`** (the app's first name). Settings, the login item and macOS permissions depend on it.
- **Never write into the installed app bundle** (for example a custom Finder icon). It breaks the signature, and the audio permission may go with it. Custom icons are set at run time.
- **This repo is public.** No Bluetooth addresses, personal paths, emails or logs. The speaker's address lives only in the app's settings.
- **Not affiliated with Bose.** Keep the notice in the README. Don't use Bose logos or artwork.
- **Respect the user's choices.** If they pick another sound output, leave it. Don't reset their modes or settings.
- **Never connect the speaker while headphones are in use.** Connecting makes it beep. `hold` in `Keeper.tick()` guards this; only "Use Speaker Now" may pass it.
- **Nothing draws when nobody can see it.** The window and menu panel are built on open and dropped on close.

## Sound timing

- **The tap and the speaker must stay in separate devices.** In one aggregate device, macOS holds the caught sound back by the speaker's whole Bluetooth delay (about a quarter of a second). Video players cannot know, so lips fall behind.
- Added delay must stay under 45 ms. `tools/timing-test.sh` measures it.
- The two audio callbacks and everything they call must not lock, allocate or wait.
- `dsp_process` runs in the playing callback. `ToneEngine.lag` and `recent()` rely on that to keep the bars in step with what is heard.

## Design

- Easy to read first: clear names, large values, text contrast of at least 4.5:1 in every room and color (tested).
- Then expressive: the 3D room, the live bars and the glowing curve are the character of the app. Not plain sliders, not dark neon clutter.
- Motion must be smooth. The bars have their own thread and display link. Never drive them from SwiftUI or the main thread.
- Plain words in the interface, sentence case, no jargon.

## Files

| File | Purpose |
|---|---|
| `main.swift` | Finding and reconnecting the speaker, output switching, keep-alive noise, windows, menus, single-copy lock |
| `Engine.swift` | Core Audio process tap, the catching and playing callbacks, speaker volume and delay |
| `relay.c`, `relay.h`, `relay_test.c` | Ring buffer between the two callbacks: steady delay, clock drift, late callbacks, and their tests |
| `dsp.c`, `dsp.h`, `dsp_test.c` | Filters, volume leveling, limiter, and their tests |
| `Scope.swift` | Spectrum, smoothing and peak markers |
| `Bars.swift` | Metal drawing of the bars and curve |
| `Room.swift` | The 3D rooms and the six base looks |
| `Style.swift` | Modes, colors, top bar style, icon drawing |
| `Panel.swift`, `Settings.swift`, `MenuBar.swift` | Main window, settings drawer, menu bar panel and live icon |

A new Swift file must be added to `build.sh`, and to `UI` in `tests/run.sh` and `tools/previews.sh` if the interface uses it.
