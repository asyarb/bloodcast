<p align="center">
  <img src="assets/icon/previews/Default.png" alt="Bloodcast icon" width="128">
</p>

# Bloodcast

A small, fast launcher for your Mac.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/apps-dark.png">
    <img src="assets/screenshots/apps-light.png" alt="Typing ph in Bloodcast lists Phone, Photo Booth, Photos and other apps, then a Google search" width="640">
  </picture>
</p>

## What it does

- **Opens apps**, and the files and folders in your home folder.
- **Learns what you pick.** Choose Firefox for `ff` once, and `ff` puts it first from then on.
- **Finds emoji and symbols**, and copies the one you choose.
- **Searches the web** with Google, DuckDuckGo, Kagi or an engine you add, in your default browser.
- **Locks, sleeps, restarts or shuts down your Mac**, or logs you out.
- **Remembers text and links you copy**, if you turn that on.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/files-dark.png">
    <img src="assets/screenshots/files-light.png" alt="Typing garden lists a folder, files from Desktop, Documents, Downloads and Pictures, and two emoji" width="640">
  </picture>
</p>

## Install

1. Download the zip file from the [latest release](https://github.com/asyarb/bloodcast/releases/latest), and open it to
   unpack `Bloodcast.app`.
2. Move `Bloodcast.app` to your Applications folder.
3. Open it there, and confirm if macOS asks. A window shows which shortcut opens Bloodcast.

You can also [build the app yourself](CONTRIBUTING.md#build-the-app).

If macOS asks whether Bloodcast may access your Desktop, Documents or Downloads, allow it to find files there. If you
refuse, everything else still works.

## Use

| Key       | What it does                          |
| --------- | ------------------------------------- |
| Cmd+Space | Show or hide Bloodcast                |
| Up, Down  | Move through the results              |
| Enter     | Open, copy or search                  |
| Cmd+Enter | Show an app, file or folder in Finder |
| Esc       | Clear the text, then hide             |
| Cmd+,     | Open settings                         |
| Cmd+Q     | Quit                                  |

- **Emoji and symbols:** start with `:`, as in `:rocket` or `:arrow`. Press Enter to copy, then paste where you want it.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/emoji-dark.png">
    <img src="assets/screenshots/emoji-light.png" alt="Typing :rocket lists the rocket and astronaut emoji" width="640">
  </picture>
</p>

### System commands

Type `lock screen`, `sleep`, `restart`, `shut down` or `log out`, and press Enter. Your Mac locks or sleeps at once. For the
other three, macOS first asks whether you are sure.

The first time you choose one of those three, macOS also asks whether Bloodcast may control "loginwindow". Allow it. If you
refused, you can change that in System Settings > Privacy & Security > Automation.

### Clipboard history

It is off until you turn on "Keep what I copy" in the settings. From then on:

- Cmd+Shift+V opens the list in any app, and so does typing `clipboard` in Bloodcast. Some apps use that
  shortcut to paste without formatting, and no longer get it.
- Enter copies an item again, ready to paste.
- Cmd+Backspace deletes an item. Cmd+Shift+Backspace offers to delete everything or turn the history off.

It keeps the last 500 items for up to 30 days. Pictures, files and texts over 100 KB are left out.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/screenshots/clipboard-dark.png">
    <img src="assets/screenshots/clipboard-light.png" alt="The clipboard history lists copied texts and links, newest first, with how long ago each was copied" width="640">
  </picture>
</p>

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
