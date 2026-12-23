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
- **Searches the web** with Google, DuckDuckGo or Kagi, in your default browser.
- **Remembers text and links you copy**, if you turn that on.

## What you need

A Mac with Apple silicon and macOS 15 or later. Bloodcast has only been tried on macOS 27 so far.

## Install

There is no ready-made download yet. For now, [build the app yourself](CONTRIBUTING.md#build-the-app), then:

1. Move `Bloodcast.app` to your Applications folder.
2. Open it. It has no Dock icon and waits in the background for its shortcut.

If macOS asks whether Bloodcast may access your Desktop, Documents or Downloads, allow it to find files there. If you
refuse, everything else still works.

### Use Cmd+Space

Spotlight normally has this shortcut, so turn it off there first:

1. Open System Settings > Keyboard > Keyboard Shortcuts > Spotlight.
2. Turn off the shortcut that uses Cmd+Space.
3. Press Cmd+Space. Bloodcast opens.

To use a different shortcut, or to start Bloodcast when you log in, press Cmd+Space and then Cmd+, to open its settings.

## Use

| Key | What it does |
|---|---|
| Cmd+Space | Show or hide Bloodcast |
| Up, Down | Move through the results |
| Enter | Open, copy or search |
| Cmd+Enter | Show an app, file or folder in Finder |
| Esc | Clear the text, then hide |
| Cmd+, | Open settings |

- **Emoji and symbols:** start with `:`, as in `:rocket` or `:arrow`. Press Enter to copy, then paste where you want it.
- **Web search:** it is the last result, and the first when nothing else matches. Choose the search engine in settings.
- **Files:** type at least two characters. Bloodcast searches names, not contents. It leaves out hidden files, your
  Library folder, and folders that developer tools fill, such as `node_modules`. You can exclude more in settings.

### Clipboard history

It is off until you turn it on. Type `clipboard`, press Enter and choose "Turn on clipboard history". From then on:

- Cmd+Shift+V opens the list in any app. Some apps use that shortcut to paste without formatting, and no longer get it.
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

## Update

Bloodcast does not update itself. Quit it, build the new version, and replace the app in your Applications folder.
Your settings and history are kept. macOS may ask for folder access again.

## Uninstall

1. Turn off launch at login in Bloodcast's settings, then quit Bloodcast.
2. Move `Bloodcast.app` to the Trash.
3. To delete its data too, choose Go > Go to Folder in Finder, enter `~/Library/Application Support`, and move the
   `Bloodcast` folder to the Trash.
4. To get Spotlight's shortcut back, turn it on again in the same place in System Settings.

## Contribute

See [CONTRIBUTING.md](CONTRIBUTING.md) to build, test or change Bloodcast.

## Licence

[MIT](LICENSE). Emoji names and keywords come from Unicode, under the Unicode License:
[emoji list](emoji/UNICODE-LICENSE.txt), [keywords](emoji/CLDR-LICENSE.txt).
