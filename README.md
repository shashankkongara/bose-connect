# Bose Connect

A Mac app that keeps a Bluetooth speaker connected and lets you shape its sound.

![The main window](docs/main.png)

> **Unofficial.** This is a personal project. It is not made by, endorsed by or connected with Bose Corporation, and it is not Bose's own app of the same name. "Bose" is a trademark of Bose Corporation.

## What it does

- **Stays connected.** Reconnects the speaker when it drops and makes it the sound output again. If you choose another output yourself, it leaves your choice alone. While you listen on other Bluetooth or wired headphones it doesn't reconnect, so the speaker never beeps in the middle of your video. While the display is awake it also plays near-silent noise (about -88 dBFS), meant to stop the speaker dropping when idle.
- **Shapes the sound.** Boost, bass, mids, vocals and treble for everything your Mac plays through the speaker, with a limiter that prevents clipping. Switch between Original and Enhanced to compare.
- **Keeps lips in sync.** Shaping adds only about 44 ms on top of the speaker's own Bluetooth delay, which video players already allow for.
- **Shows the music.** Live bars drawn on the GPU, timed to match the Bluetooth delay, inside a 3D room.
- **Lives in the menu bar.** The icon moves with the music, and one click opens volume, boost, the curve and your modes.
- **Is yours to change.** Up to eight modes, each with its own sound, room and color, plus the top bar, Dock icon and menu bar icon.

![The menu bar panel in four modes](docs/menu.png)

| Modes | App icon |
|---|---|
| ![Modes settings](docs/modes.png) | ![App icon settings](docs/icon.png) |

## Requirements

- An Apple silicon Mac with macOS 14.4 or later
- Xcode or its command line tools (`xcode-select --install`)
- A speaker already paired in System Settings > Bluetooth

It has only been tested with a Bose Lifestyle Ultra speaker on macOS 27.

## Install

```bash
git clone https://github.com/shashankkongara/bose-connect.git
```

```bash
cd bose-connect && ./install.sh
```

This builds the app, puts it in `~/Applications` and starts it now and at each login. macOS asks for two permissions:

- **Bluetooth**, to reconnect the speaker
- **System audio recording**, to shape the sound. Audio is processed live on your Mac. Nothing is saved or sent anywhere.

The app picks a paired Bose speaker by itself. To choose another, right-click the menu bar icon and open **Speaker**.

## Use

- Click the menu bar icon for quick controls. The window button there opens the full app. Closing either keeps the speaker connected.
- Drag any section of the curve up or down. Double-click it for zero.
- Press Command-comma for Settings.
- To stop it fully, right-click the menu bar icon and choose **Quit and Stop Reconnecting**.

To remove everything, run `./uninstall.sh`.

## Code

| File | Purpose |
|---|---|
| `main.swift` | Connection, output switching, keep-alive, windows and menus |
| `Engine.swift` | Captures system audio with a Core Audio process tap |
| `relay.c` | Carries sound from capture to the speaker with a short, steady delay |
| `dsp.c` | Filters, volume leveling and limiter |
| `Scope.swift`, `Bars.swift` | Spectrum analysis and Metal drawing |
| `Room.swift` | The 3D rooms, in SceneKit |
| `Panel.swift`, `Settings.swift`, `Style.swift` | The main window, settings, modes and icons |
| `MenuBar.swift` | The menu bar panel and live icon |

To run all tests:

```bash
tests/run.sh
```

To measure the delay on your own speaker:

```bash
tools/timing-test.sh
```

The bundle identifier is still `local.bosekeeper`, from the app's first name, so that existing settings and permissions carry over.

`CLAUDE.md` holds the project rules, and `.claude/skills/bose-connect` a working guide, for anyone developing this with Claude Code.
