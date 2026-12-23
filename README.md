<p align="center">
  <img src="assets/icon/previews/Default.png" alt="Bloodcast icon" width="128">
</p>

# Bloodcast

A small, fast launcher for your Mac. Press Cmd+Space, type a few letters, press Enter.

It has no AI features, no account and no extensions.

## What it does

- **Opens apps**, and the files and folders in your home folder.
- **Learns what you pick.** Choose Firefox for `ff` once, and `ff` puts it first from then on.
- **Finds emoji and symbols**, and copies the one you choose.
- **Searches the web** with Google, DuckDuckGo, Kagi or an engine you add, in your default browser.
- **Remembers text and links you copy**, if you turn that on.

## What you need

A Mac with Apple silicon and macOS 15 or later. Bloodcast has only been tried on macOS 27 so far.

## Install

1. Download the zip file from the [latest release](https://github.com/asyarb/bloodcast/releases/latest), and open it to
   unpack `Bloodcast.app`.
2. Move `Bloodcast.app` to your Applications folder.
3. Open it there, and confirm if macOS asks. A window shows which shortcut opens Bloodcast.

You can also [build the app yourself](CONTRIBUTING.md#build-the-app).

Bloodcast then waits in the background, with an icon in the menu bar and none in the Dock.

If macOS asks whether Bloodcast may access your Desktop, Documents or Downloads, allow it to find files there. If you
refuse, everything else still works.

### Use Cmd+Space

Spotlight normally has this shortcut. Until you turn it off there, **Option+Space** opens Bloodcast instead.

1. Open System Settings > Keyboard, and click "Keyboard Shortcuts…".
2. Choose Spotlight, and turn off "Show Spotlight search".
3. Click Done. Bloodcast switches to Cmd+Space by itself. If it does not, quit and reopen it.

### Settings

Click the menu bar icon and choose "Settings…", type `settings` in Bloodcast, or press Cmd+, while it is showing. There
you can choose other shortcuts, or turn on "Open at login" to have Bloodcast ready whenever you start your Mac. To quit,
use the menu bar icon or type `quit`.

## Use

| Key | What it does |
|---|---|
| Cmd+Space | Show or hide Bloodcast |
| Up, Down | Move through the results |
| Enter | Open, copy or search |
| Cmd+Enter | Show an app, file or folder in Finder |
| Esc | Clear the text, then hide |
| Cmd+, | Open settings |
| Cmd+Q | Quit |

- **Emoji and symbols:** start with `:`, as in `:rocket` or `:arrow`. Press Enter to copy, then paste where you want it.
- **Web search:** it is the last result, and the first when nothing else matches. Choose the search engine in the settings.
- **Files:** type at least two characters. Bloodcast searches names, not contents. It leaves out hidden files, your
  Library folder, and folders that developer tools fill, such as `node_modules`. Leave out more
  with "Add Folder…" in the settings.

### Clipboard history

It is off until you turn on "Keep what I copy" in the settings. From then on:

- Cmd+Shift+V opens the list in any app, and so does typing `clipboard` in Bloodcast. Some apps use that
  shortcut to paste without formatting, and no longer get it.
- Enter copies an item again, ready to paste.
- Cmd+Backspace deletes an item. Cmd+Shift+Backspace offers to delete everything or turn the history off.

It keeps the last 500 items for up to 30 days. Pictures, files and texts over 100 KB are left out.

## Privacy

- **What you type stays on your Mac**, unless you choose the web search result. Only then does your search engine get it.
- **Clipboard history is not encrypted.** Other users of your Mac cannot read it, but programs you run could, and
  backups include it.
- **Passwords** are left out only if the app you copy from marks them as private. Many password managers do. Copies
  without that mark are kept.
- **Everything is stored in** `~/Library/Application Support/Bloodcast`: your settings, the names and dates of your files,
  what you picked and what you typed to find it, and the clipboard history if it is on.

- **Looking for updates** is off until you turn it on. Bloodcast then asks GitHub once a day whether there is a new version.
  GitHub sees your internet address, but nothing about you or what you do in Bloodcast. "Check Now" in the settings asks once.

## Update

If you let Bloodcast look for updates, its menu bar menu and settings say when there is a new version. Click "Update and
Restart" in the settings. Bloodcast downloads it, checks that it is genuine, and restarts. If the new version does not start,
the old one goes back.

Version 0.1.0 cannot do this, and neither can a copy outside the Applications folder. Then quit Bloodcast, download the
[latest release](https://github.com/asyarb/bloodcast/releases/latest), replace the app in your Applications folder, and open it.

Your settings and history are kept. macOS may ask for folder access again.

## Uninstall

1. Turn off "Open at login" in Bloodcast's settings, then click "Quit Bloodcast" there.
2. Move `Bloodcast.app` to the Trash.
3. To delete its data too, choose Go > Go to Folder in Finder, enter `~/Library/Application Support`, and move the
   `Bloodcast` folder to the Trash.
4. To get Spotlight's shortcut back, turn "Show Spotlight search" on again in System Settings.

## Contribute

See [CONTRIBUTING.md](CONTRIBUTING.md) to build, test or change Bloodcast.

## Licence

[MIT](LICENSE). The app also contains work by others, such as Unicode's emoji names: see the
[third-party notices](THIRD-PARTY-NOTICES.txt). Both files are inside the app too, in `Contents/Resources`.
