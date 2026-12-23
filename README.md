# Bloodcast

A small, fast launcher for macOS, written in [Blood](https://github.com/anomalyco/blood). Press a shortcut, type, press
Enter: it opens apps, files and folders, copies emoji and symbols, and searches the web. It can also keep a history of
what you copy.

It needs macOS 15 or later on Apple silicon. It has only been tried on macOS 27.

## Install

You need Blood 0.0.19 and Clang. A full Xcode 26 or later also gives the icon its dark, clear and tinted versions.

1. Build the app:

   ```bash
   ./build-app.sh
   ```

2. Drag `build/Bloodcast.app` to your Applications folder, and open it there.

The first time, a window says which shortcut opens Bloodcast. There is no icon in the Dock or the menu bar.
macOS may ask for access to your Desktop, Documents and Downloads folders. If you refuse, Bloodcast works, but finds nothing
in them.

## Use Cmd+Space

Spotlight owns Cmd+Space until you change that. Until then, **Option+Space** opens Bloodcast.

1. Open System Settings > Keyboard, and click **Keyboard Shortcuts…**
2. Choose **Spotlight**, and turn off **Show Spotlight search**.
3. Click **Done**. Bloodcast switches to Cmd+Space by itself. If it does not, quit and reopen it.

## Everyday use

| To | Do this |
|---|---|
| Change settings | Type `settings`, press Cmd+, in Bloodcast, or open the app again |
| Start it at login | Turn on **Open at login** in the settings. The app must be in an Applications folder |
| Use the clipboard history | Turn on **Keep what I copy** in the settings, then press Cmd+Shift+V |
| Quit | Type `quit`, or use the button in the settings |

All keys are in the [plan](docs/PLAN.md#keys).

## Update

1. Quit Bloodcast.
2. Run `git pull`, then `./build-app.sh`.
3. Replace the app in the Applications folder with the new one, and open it.

macOS may ask for its permissions again after each update, because it knows the app only by its exact contents.
[A certificate of your own](docs/PLATFORM.md#signing) should prevent that.

## Your data

Everything stays on your Mac in `~/Library/Application Support/Bloodcast/`: settings, what you picked, the names of your
files, and the clipboard history if you turned it on. It is **not encrypted**. Only a web search that you choose to run
leaves the Mac.

## Uninstall

1. In the settings, turn off **Open at login**, then quit Bloodcast.
2. Move the app from the Applications folder to the Trash.
3. To delete your data too, move `~/Library/Application Support/Bloodcast` to the Trash.
4. To give Cmd+Space back to Spotlight, turn **Show Spotlight search** on again.

## Known limits

- If another launcher claims the same shortcut, both open. macOS does not tell Bloodcast about it.
- A copy built before the app existed (milestone 5 or earlier) does not notice this one, and both run. Quit the old one first.
- While the settings window is open, Bloodcast uses a few percent of a processor core. Closed, it uses next to nothing.
- Placing the panel on a second display is untested.

## Develop

`blood build` makes a plain program, `./bloodcast`, which works from a terminal but cannot start at login. Before
committing, run `blood check`, `blood lint` and `blood test`. To try a copy beside the one you use, give it its own data:

```bash
BLOODCAST_DATA=/tmp/bloodcast-test ./bloodcast
```

See the [plan](docs/PLAN.md) and [what was learned about macOS](docs/PLATFORM.md).
