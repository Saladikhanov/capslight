# Capslight

Capslight shows what [Claude Code](https://claude.com/claude-code) is doing on the Caps Lock light of your keyboard. It is a macOS menu bar app. It can also show an animated island at the notch.

<img src="screenshots/island.gif" width="480" alt="The island at the notch: the mascot walks while Claude works, waves when Claude needs you, and jumps when Claude has finished">

Capslight is not an official Anthropic app. The mascot is drawn in the style of Claude Code's mascot. Claude and its mascot belong to Anthropic.

## Signals

| Claude Code | Default signal |
| --- | --- |
| Works | Slow blink |
| Needs you | Double blink |
| Has finished | Double blink for 1 minute |

You can change each signal in the menu. Capslight does not change the Caps Lock state itself.

<img src="screenshots/panel.png" width="362" alt="The Capslight menu with the signals and the connected keyboards">

## Requirements

- A Mac with Apple silicon and macOS 14 or later. Capslight was tested only on macOS 27.2.1.
- Claude Code.

## Install

1. Download [Capslight.dmg](https://github.com/Saladikhanov/capslight/releases/latest/download/Capslight.dmg) and open it.
2. Drag Capslight to the Applications folder.
3. Open Capslight from Applications. macOS blocks it, because Apple has not notarized it.
4. Open **System Settings > Privacy & Security**. Find the message about Capslight and click **Open Anyway**.
5. Click **Connect** when Capslight asks to connect to Claude Code.

Capslight appears in the menu bar, not in the Dock. If an open Claude Code session shows no signal, restart that session.

## Build from source

You need the Xcode Command Line Tools.

```bash
git clone https://github.com/Saladikhanov/capslight.git
cd capslight
./build.sh
```

Then move `Capslight.app` to the Applications folder. To build the disk image, run `./make-dmg.sh`.

## Connection to Claude Code

**Connect** does two things:

- It adds a hook for 11 events to `~/.claude/settings.json`. It saves a backup first and keeps your other settings.
- It makes a link at `~/.local/bin/capslight` to the command line tool inside the app.

<img src="screenshots/connect.png" width="384" alt="The dialog that lists the hooks before Capslight adds them">

**Disconnect** removes only these hooks and this link. The backups stay.

## Remove

1. Open the Capslight menu and click **Disconnect**.
2. Quit Capslight and delete it from the Applications folder.
3. Delete `~/Library/Application Support/capslight`.

## Keyboards

- **Automatic** uses all connected external keyboards. If there are none, it uses the MacBook keyboard.
- Capslight uses only external keyboards that report an Apple vendor ID. The IQUNIX OG80 and the NuPhy Air75 do this.
- On some keyboards, the Caps Lock signal is part of the side lights. If the side lights are off, you do not see it.
- The cable icon also appears for a wireless USB receiver, because macOS reports both as USB.

## Island

- Click the island to open the app or the session that the signal is about.
- A click also clears the "finished" signal.
- A number shows how many subagents work.

## Privacy

Capslight makes no network connections. For each session, it stores the session ID, its state, the app and the project folder. It does not store prompts or answers. It cannot read your keystrokes.

## Command line

```
capslight connect       adds the hooks to Claude Code
capslight disconnect    removes the hooks
capslight status        shows sessions, connection and keyboards
capslight test          shows the three signals
capslight off           forgets all sessions and releases the light
capslight light auto|external|builtin|both
```

Claude Code calls `capslight hook`. The app and the hooks start `capslight daemon` when there is a signal to show. It stops when there is none.

## Known limits

- The light control uses undocumented IOKit functions. A macOS update can break it.
- The link to a session in the Claude app is undocumented. An update of the Claude app can break it.
- If a session is silent for 20 minutes and no subagent works, Capslight stops its "working" signal.

## Source files

| File | Purpose |
| --- | --- |
| `led.c`, `led.h` | Find keyboards and set their Caps Lock lights |
| `Shared.swift` | Settings, session states and the start of the background process |
| `main.swift` | Command line tool, hooks and the background process |
| `ClaudeCode.swift`, `JSON.swift` | Connect and disconnect without a change to other settings |
| `App.swift`, `Panel.swift`, `ConnectionAlert.swift` | Menu bar app |
| `Island.swift`, `Mascot.swift` | Island and its animation |
| `MakeIcon.swift` | Draws the app icon |

## Licence

[MIT](LICENSE)
