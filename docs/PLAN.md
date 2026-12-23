# What Bloodcast is, and why

What it does exactly is in the code and its tests, not here. This page holds what they cannot say: what is left out, why some
things are the way they are, and how fast it has to be. For macOS and Blood, see [PLATFORM.md](PLATFORM.md).

## Scope

One search box for apps, folders, files, emoji and symbols, with web search as the fallback. It also locks, sleeps, restarts
or shuts down the Mac, and logs out. It learns from what you pick,
and can keep a history of copied text and links.

**Left out on purpose:** AI features, service integrations, extensions, images or files in the clipboard history, window
management, a calculator, and searching inside files.

## Decisions

- **One process, one panel.** The panel is made at launch, then shown and hidden, so opening never waits for startup. Every
  search runs in memory on the main thread. Disk and other slow work happens on workers.
- **An index of our own.** Spotlight took 0.17 s by name and 1.16 s for part of a name, too slow for every key.
- **Two copies of the index**, one to search and one for the worker, so that typing never waits for the disk. Both get the
  same `index.Change` and must stay identical: an entry's number is its position.
- **Leading up to a term is not learning it.** Picking Firefox Developer Edition with `firefox dev` must not stop `firefox`
  from finding Firefox.
- **Emoji are copied, not typed**, and clips are not pasted automatically. Both would need the Accessibility permission.
- **Clipboard text stays out of the main results**, so that private text does not appear while you look for an app.
- **The clipboard history is off until you turn it on**, because it is not encrypted, and apps that do not mark passwords
  as private get them recorded.
- **System commands never show up before you type**, however often you use them, so that Enter in an empty field cannot put the
  Mac to sleep. Restart, Shut Down and Log Out open macOS's own question instead of acting at once.
- **Web searches are never remembered.** A row that is always last has nothing to learn, and queries can be private.
- **Bloodcast never changes macOS's shortcuts.** It reads them, and uses Option+Space while Cmd+Space is taken. It cannot see
  what other apps claim.
- **Clipboard checks twice a second** are the only polling while hidden, because macOS does not announce copies.

## Privacy

Nothing leaves the Mac except a web search you choose to run, and a request to GitHub for the newest version, once a day if you
turned that on, or when you click Check Now. Updating downloads the new version from there. Everything is stored in one folder that only your account can
read. Programs you run can read it too, and backups include it. Copied text never appears in messages, logs or the usage history.

## Speed targets

| Measure | Target |
|---|---|
| Shortcut to visible panel | under 50 ms |
| Key to ranked results | under 8 ms |
| CPU while hidden | about 0%, including the clipboard check |
| Memory with the full index | under 150 MB |

The [last measurements](PLATFORM.md#measurements), made on battery, miss them for the first opening after a launch, for some keys, and
for the memory peak with a clipboard history full of long texts.

## Risks

- **Blood is pre-alpha**, so updates may break the code. The compiler is pinned in `package.blood`. Update it deliberately, then
  go through the [traps](PLATFORM.md#traps).
- **A later macOS may ask by default** before an app reads the clipboard. See [Clipboard permission](PLATFORM.md#clipboard-permission).
- **Cmd+Shift+V pastes without formatting** in some apps. Bloodcast takes it only while the clipboard history is on, and the settings
  can change it.
