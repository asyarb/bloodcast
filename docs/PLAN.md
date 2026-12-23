# Bloodcast implementation plan

A small, fast macOS launcher written in Blood. Press Cmd+Space, type, press Enter.

## Scope

**In v1**

- One search box for apps, folders, files, emoji and symbols, with web search as the fallback.
- Ranking that learns from what you pick.
- Clipboard history for text and links.
- A settings window: shortcut, search engine, launch at login, excluded folders,
  clipboard history.

**Not in v1:** AI features, service integrations, extensions, images or files in clipboard
history, window management, calculator, file-content search, and installing updates, which is [planned](UPDATES.md). Bloodcast only says
when there is a new version, if you let it look.

### Decisions

| Question | Decision |
|---|---|
| File scope | Home folder, minus `~/Library`, hidden items, and dependency or build folders |
| Emoji and symbols | Enter copies to the clipboard, so no Accessibility permission is needed |
| Before typing | Show up to eight most-used items. Before the first use, a line says that they will appear here |
| Web search | Google by default, changeable in settings, opened in the default browser |
| Clipboard history | Text and links; its own list, not mixed into the main results; Enter copies the item back |

## How it works

Bloodcast is one background process with no Dock icon. Its window is created once at launch, then shown
and hidden, so opening it never waits for startup. Every search runs against memory. Disk and process
work happens on background workers.

```text
shortcut -> show panel -> type -> search all sources -> rank -> draw
                                       ^                 ^
        app list, file index, emoji ---+                 +--- usage history
        (kept current in the background)                      (updated once the pick has worked)
```

### What Blood already provides

The panel, the shortcut and background wake-ups were run in milestone 0, and app icons, glass, `fuzzy` and
`watch` in milestone 1; the file index and its change events were built in milestone 3. Results are in [PLATFORM.md](PLATFORM.md). The rest was checked against the Blood 0.0.19 signatures and source only:

| Need | Provided by |
|---|---|
| Floating panel that takes typing without activating the app, on every Space | `ui.app` `WindowKind.FloatingPanel` |
| Global shortcut, with no Accessibility permission | `ui.Window.register_hotkey` (Carbon) |
| Waking the window from a background worker | `ui.app.Shell.fd`, with a pipe |
| App and file icons (loaded off the main thread), and emoji | `ui.View.icon` with `IconKind.File` and `.Emoji` |
| Native glass background | `ui.Window.set_glass` |
| Fuzzy matching with no allocation per candidate | `fuzzy.Matcher` |
| Change events for the app folders | `watch` (FSEvents). Files use the shim instead, see below |
| Copying text | `ui.Window.clipboard_write` |
| Telling a clip from another by its contents | `std.hash.Xxh64` |

Apps, files and folders are opened by running `/usr/bin/open <path>`, and web searches by `/usr/bin/open -u <address>`,
with the path or address as a single argument, never through a shell. `ui.desktop.open_url` would do for the web, but
`open` was already there and says why it failed.

One small Objective-C shim, `shim_mac.m`, covers what Blood does not offer:

- **Dock icon:** `ui` shows one briefly at every launch. The shim stops it from ever appearing.
- **Panel animation:** macOS fades the panel out over about 280 ms. The shim turns that off.
- **First key:** macOS prepares its text input on the first key press. The shim makes it do so at launch.
- **Appearance:** Blood cannot say whether macOS is light or dark. The shim is asked at each opening.
- **App names:** Finder's name can differ from the file name, for example "Find My" for `FindMy.app`.
- **Listing folders:** one system call gives a few hundred names with their kinds and dates; Blood's own listing
  needs a call per item. It also never makes iCloud download a folder.
- **File changes:** `watch` keeps every path it has seen in memory, checks each changed file separately, and cannot
  leave out `~/Library`. The shim asks FSEvents for changed folders only, which is all the index needs.
- **Clipboard history:** Blood can read and write clipboard text, but only on the window's thread, and it cannot report
  the change counter, the privacy markers or the permission state. The shim does all of these on a thread of their own.

### Code layout

The code is in `src/`; the scripts are in the project folder.

| File | Job |
|---|---|
| `main.blood` | Startup, wiring services, event loop |
| `model.blood` | `Item`, `ItemKind`, `Action`, app state, messages |
| `worker.blood` | Background jobs, and waking the main loop with their results |
| `search.blood` | Runs a query over every source and merges results |
| `rank.blood` | Scoring; pure functions |
| `history.blood` | Usage counts and learned search terms; load and save |
| `apps.blood` | Finds installed apps |
| `index.blood` | The file index in memory: compact arrays, lookups by path, applying changes |
| `find.blood` | Finds the best 100 names in the index for a query |
| `files.blood` | Exclusion rules; scans folders into the index; loads and saves it |
| `emoji.blood` | Finding emoji and symbols |
| `emoji_table.blood` | The emoji and symbols themselves, written by [`emoji/generate.py`](../emoji/README.md) |
| `clipboard.blood` | Clipboard history: what to keep, limits, search, load and save |
| `recorder.blood` | Clipboard history: the thread that watches the clipboard, and the one that saves |
| `shim_mac.m`, `mac.blood` | The shim, and its Blood declarations |
| `web.blood` | Search engine URL templates and query encoding |
| `updates.blood` | The newest release: reading it, comparing versions, and when to look |
| `actions.blood` | Open, reveal, search the web. Copying is in `main.blood`, because it needs the window |
| `settings.blood` | Settings data; load and save |
| `keys.blood` | Global shortcuts: which make sense, how they are written, and which macOS uses itself |
| `setup.blood` | What the controls of the settings window do, and what it tells the user |
| `view.blood`, `settings_view.blood` | Drawing |
| `build-app.sh` | Builds `build/Bloodcast.app` |
| `release.sh` | Makes the notarized download, [step by step](../CONTRIBUTING.md#make-a-release) |

Search, ranking, usage history, clipboard rules and URL building do no I/O, so they can be tested without a window.

### Sources

- **Apps:** `/Applications`, `/System/Applications`, `/System/Library/CoreServices/Applications`, `~/Applications` and Finder, refreshed when those
  folders change and each time the panel opens. Subfolders are searched four levels deep. Hidden items,
  helper apps inside other apps, and links to folders are left out. An app reached twice is listed once.
- **Files and folders:** an in-memory index of about 120,000 entries on this Mac. It is saved to disk so
  search works immediately after launch, then checked against the disk in the background. File results
  start at two characters. [What is left out](#what-the-file-index-leaves-out) is listed below.
- **Emoji and symbols:** a table built into the app from [Unicode's names and keywords](../emoji/README.md): 1,914 emoji and
  758 symbols (arrows, maths, currency, punctuation, Greek, keyboard symbols). `laugh` finds 😂 and `celebrate` finds 🎉.
  [Left out](../emoji/README.md#what-is-left-out): skin tones, and what this macOS cannot draw.
- **Web:** always the last row, `Search Google for "..."`. It becomes the first row when nothing matches. The engines are
  data in `web.blood`: Google, DuckDuckGo and Kagi, or an address of your own with `{query}` or `%s` in it. Very long queries are cut to what a search engine accepts.

#### When emoji appear

- After `:`, only emoji and symbols are searched, by the beginnings of words. `:` alone lists the most used first.
- A word in an emoji's name counts for more than one of its keywords. Equal matches start with a few everyday emoji,
  chosen by hand, and then keep Unicode's order.
- An ordinary search shows at most three, and only when every word typed, of three letters or more in all, is a whole
  word of theirs. One whose name is exactly what was typed comes after files that match exactly; others come after every
  good match.

#### When the web row appears

- Not after `:`, and not until the apps and the file index have loaded. Until then it could be first only because the
  right result is still missing.
- It is only ever selected by typing or by moving to it. If a result disappears, or loading ends, while the panel is
  open, nothing is selected rather than the web search.

#### What the file index leaves out

The rules are plain data (`files.Rules`), and the folders chosen in the settings are added to them. Changing them rebuilds the
saved index.

- `~/Library`, and hidden files and folders.
- **Dependency and tool folders, anywhere:** `node_modules`, `bower_components`, `jspm_packages`, `__pycache__`,
  `site-packages`, `virtualenv`, `venv`, `Pods`, `Carthage`, `DerivedData`, `CMakeFiles`, `elm-stuff`.
- **Build output, only directly inside a project:** `build`, `dist`, `out`, `target`, `vendor`, `obj`, `deps`,
  `_build`, `coverage`. A project is a folder holding something like `.git`, `package.json` or `Cargo.toml`. An
  ordinary folder called `build` or `out` stays findable.
- **Contents of bundles** such as `.app` and `.photoslibrary`, which are listed as one item.
- **What links to folders point to.** The link itself is listed, so nothing appears twice.
- Folders macOS or the file permissions refuse to open: listed, but without contents and without an error.

Two copies of the index, one for searching and one for the background worker, get the same changes, so typing never
waits for the disk. The first scan looks at Desktop, Documents and Downloads last, so that a permission prompt left
open does not hold up everything else.

The index is our own because Spotlight queries were too slow for every keystroke: 0.17 s by name and
1.16 s for a substring under home. A full scan takes 0.35 s with warm caches. The first took 0.9 s here; an earlier
experiment needed about 5 s with cold ones. It only happens in the background.

### Clipboard history

Type `clipboard` and press Enter, or press Cmd+Shift+V anywhere, to open the list: newest first, and
searchable as you type. Clipboard text stays out of the main results so private text does not appear
while you look for an app. Search finds items containing every word typed, in any order, ignoring case. Enter copies the
item back, moves it to the top and hides the panel. Nothing is pasted automatically.

- **Noticing copies:** macOS sends no event when the clipboard changes, so Bloodcast compares a change
  counter twice a second. It reads the contents only when the counter moves. This is the app's only
  polling, and it stops when the feature is off.
- **Off until you turn it on.** Opening the list while it is off explains what is recorded, where, and that it is not
  encrypted. The first choice there is to leave it off, so pressing Enter twice does not turn it on.
- **Permission:** since macOS 15.4, macOS can ask before an app reads the clipboard in the background, and Bloodcast then
  has to be allowed in System Settings > Privacy & Security > Paste from Other Apps. macOS 27.0
  [does not ask by default](PLATFORM.md#clipboard-permission) on this Mac. If it does, Bloodcast reads once to make it
  ask. If the answer is no, or "ask every time", it stops reading and the list says so and how to fix it.
- **Never waits:** a thread of its own reads the clipboard, so an open permission prompt or a slow app does not hold up
  the panel.
- **What is skipped:** anything the copying app marks as concealed, transient or auto-generated, which is
  how many password managers flag passwords. The markers are checked before anything is read. An app that does not mark
  its copies will be recorded. Also skipped: files and folders, even with their names as text; pictures; blank text; and
  whatever was copied before the history was turned on, or while Bloodcast was not running or not allowed to read.
- **What is recorded of mixed copies:** the text, if there is a picture with it; the address, if there is only a link;
  all of them, one a line, if several texts were copied at once.
- **Bloodcast's own copies** are never read back, so emoji and symbols do not appear in the list.
- **Limits:** 500 items or 30 days, whichever comes first, and 100 KB per item. Longer text is not kept at all, because
  half a text would be a nasty surprise when pasted. Copying the same text again moves it to the top.
- **Control:** Cmd+Backspace deletes the selected item. Cmd+Shift+Backspace leads to a page for deleting everything and
  for turning the history off, keeping or deleting what is saved. Its first choice is to go back, so nothing is lost by
  pressing Enter too soon. While it is off nothing is polled, and Cmd+Shift+V belongs to other apps again.

### Ranking

Each result is scored on three things, strongest first:

1. **Learned term.** Picking a result records the query against it. If you type `ff` and pick Firefox,
   `ff` puts Firefox first from then on.
2. **Text match.** Exact name, then prefix, then initials or word start, then fuzzy.
3. **Leading up.** The same pick gives a smaller boost to the shorter queries leading up to it. It only
   reorders equally good matches. If it counted as a learned term, picking Firefox Developer Edition with
   `firefox dev` would stop `firefox` from finding Firefox.
4. **Habit.** How often and how recently you used it, with older uses fading out.

How close the letters are decides what is left, then the order of the list (by name, then path).

Among files and folders that match equally well, those changed recently, nearer to home, and with less left over
after the match come first. The extension does not count against an exact match. An unused file never beats an app
that matches as well; once used, it is ranked like an app.

How history counts:

- **What counts as a pick:** opening an item, copying an emoji or symbol, or revealing it in Finder with Cmd+Enter, since both mean it was
  the one you wanted. Only once macOS reports that it worked: a failed launch teaches nothing. A pick from the
  most-used list counts towards habit, and teaches no term.
- **Emoji** picked after `:` teach a term that includes the `:`, so they do not change ordinary searches.
- **Web searches** are not recorded at all. A row that is always last has nothing to learn, and queries can be private.
- **Terms** ignore case and extra spaces. Each new pick with a term leaves its older picks at 80%, so a well-used
  term takes four picks in a row of something else to change, and one used once takes a single pick. Time alone
  never weakens a term.
- **Habit** halves every two weeks, so a single use is forgotten after about two months.
- **Limits:** 1,000 items, 2,000 terms, 8 items per term. The least recently used go first, and terms that
  were only led up to go before learned ones. Queries over 64 bytes teach no term.

Kinds get a small starting bias: apps, then folders and files, which habit can overcome. Emoji stay
[behind good matches](#when-emoji-appear) however much they are used, unless the term was learned. Typing `:` first limits
results to emoji.

Rules the tests must hold:

- One pick is enough to teach a new term.
- One stray pick does not displace a term used many times; repeated new picks do.
- Habit alone cannot lift an item that does not match the query.
- Items that no longer exist are never shown.
- Equal scores always come out in the same order.

### Keys

| Key | Action |
|---|---|
| Cmd+Space | Show or hide. Option+Space while macOS uses Cmd+Space. Can be changed |
| Up / Down | Move the selection |
| Enter, or a click | Open, copy or search |
| Cmd+Enter | Reveal in Finder (files, folders, apps). Does nothing for emoji and the web |
| Esc | Clear the text, then hide. On the page for clearing the clipboard history, go back |
| Cmd+Shift+V | Show or hide the clipboard history. Only while it is on. Can be changed or turned off |
| Cmd+Backspace | In the clipboard history, delete the selected item. Elsewhere, delete what is typed |
| Cmd+Shift+Backspace | In the clipboard history, choose between deleting everything and turning it off |
| Cmd+, | Settings |
| Cmd+Q | Quit |
| Tab, Space, Enter | In the settings: move, and press what is selected. Esc or Cmd+W closes the window |

Clicking elsewhere hides the panel. The query is cleared each time it opens. If something cannot be
opened or copied, the panel comes back and says so.

### Settings and shortcuts

Typing `settings`, Cmd+comma, the menu bar icon, and opening the app again all open the settings window. Every change
applies at once. The menu bar icon also opens the panel and quits. Typing `quit`, Cmd+Q and a button in the window quit too.

- **Cmd+Space:** Bloodcast reads which shortcuts macOS uses itself, and never changes them. While Cmd+Space is one of them,
  Option+Space works instead, and the window shows how to free it. Bloodcast looks again when it starts, when its settings
  window opens or gets the keyboard, once a second while that window is open and waiting, and when you leave System Settings.
- **Recording a shortcut** refuses keys without Cmd, Ctrl or Option (except F1 to F20), Option with a character, Cmd alone
  with anything but Space, what macOS uses, and what Bloodcast uses already. It cannot see what other apps claim.
- **There is always a way in.** A shortcut that macOS refuses gives way to the one before, then to Option+Space. If even
  that is refused, the settings window opens and says so.
- **One copy at a time** uses a data folder. Another one shows the settings of the first and ends.
- **Open at login** is kept by macOS, not in the settings file, so the window always shows what macOS says.

### Data and privacy

The index is `files.index`, also readable only by you. It holds the names and dates of your files, never their
contents, and is saved at most every ten minutes.

Settings, usage history, clipboard history and the index live in `~/Library/Application Support/Bloodcast/`, or in the folder named by
the `BLOODCAST_DATA` environment variable, for trying things out. Files are replaced
atomically, and an unreadable file is set aside and rebuilt instead of crashing the app. Nothing leaves
the Mac except a web search you choose to run, and a request to GitHub for the newest version, once a day if you
turned that on, or when you click Check Now.

Usage history is `history.json`, readable only by your macOS user account. It holds the paths of items you
picked and what you typed to find them. A damaged one is kept as `history.damaged.json`. It is saved after each
pick, and quitting waits up to three seconds for a launch in progress, so the last pick is not lost.

Clipboard history is stored unencrypted, readable only by your macOS user account. Other programs running
as you could read it, and backups such as Time Machine include it. Each item is a file of its own in
`clipboard.noindex`, a folder name that Spotlight skips. So a copy never rewrites the others, and a damaged file costs one
item: it is renamed to end in `.damaged` and goes when it is too old or everything is cleared. Copied text never appears
in messages, logs or the usage history.

Settings are `settings.json`. What an older file lacks gets its standard value. A damaged file is kept as
`settings.damaged.json`, and the settings go back to the standard ones, so the clipboard history is then off.

## Speed targets

Measured on this M2. The two opening times were [measured differently](PLATFORM.md#milestone-1-measurements),
so do not compare them.

| Measure | Target | Milestone 0, empty panel | Milestone 1, 101 apps | Milestone 2, full history | Milestone 3, 120,000 files | Milestone 4, emoji and web | Milestone 5, clipboard history | Milestone 6, as an app, [on battery](PLATFORM.md#milestone-6-measurements) |
|---|---|---|---|---|---|---|---|---|
| Shortcut to visible panel | under 50 ms | median 12 ms, worst 43 ms | median 8 ms, worst 46 ms | median 16 to 21 ms, first after launch 45 to 57 ms; [milestone 1 now measures the same](PLATFORM.md#milestone-2-measurements) | median 18 ms, first after launch 30 to 57 ms, [same as before](PLATFORM.md#milestone-3-measurements) | median 9 to 14 ms, first after launch 40 to 62 ms | median 8 to 9 ms, up to 23 ms between the two lists; first after launch 39 to 55 ms | median 25 to 28 ms, first after launch 58 to 78 ms: **over the target**. Milestone 5 on the same evening: 17 to 27 and 66 to 83 ms |
| Keystroke to ranked results, all sources | under 8 ms | not measured | median 0.3 ms, worst 8.7 ms | median 0.3 ms, worst 8.3 ms | median 0.4 ms for one letter, 1.5 ms for two, 1.0 ms for more; worst 2.7 ms, but 8 to 9.6 ms for the first key after launch | [measured differently](PLATFORM.md#milestone-4-measurements): median 2 ms, first key 6 to 9 ms, up to 15 ms when new emoji are drawn | the same; 0.6 to 2.4 ms in a full clipboard history | median 5 to 6 ms, first key 23 to 26 ms, others up to 13 ms. Milestone 5 on the same evening: the same |
| CPU while hidden | about 0%, including the clipboard check | 0.03%, no clipboard check yet | 0.01%, no clipboard check yet | 0.01%, no clipboard check yet | 0.014%, no clipboard check yet | 0.010 to 0.014%, no clipboard check yet | 0.010% with the clipboard check, 0.007% without | 0.03 to 0.08%, also after the settings window was closed; milestone 5 the same evening: 0.06% |
| Memory with the full index | under 150 MB | 26 MB before any index | 25 MB fresh, 37 MB after use, no file index yet | 27 MB fresh; 44 MB fresh and 56 MB after use with a full history; no file index yet | 50 to 78 MB, peak 87 MB | 66 MB, peak 84 MB; with 500 clips of 100 KB each 142 to 147 MB, [peak 160 to 167 MB](PLATFORM.md#milestone-5-measurements) | 70 MB, 94 to 99 MB after heavy use, peak 118 MB |

## Milestones

Each one ends with `blood check`, `blood lint` and `blood test` passing, and a build you can try.

**0. Prove the platform.** A throwaway panel with a text field, on Option+Space.
Done when all of these have been seen working, or have a chosen workaround:
- The shortcut fires while the panel is hidden and another app, including a full-screen one, is in front.
- The panel takes typing, and hiding it returns focus to the previous app.
- The panel appears on the display with the pointer.
- The Dock icon stays hidden, including during launch.
- A background worker can wake the window with results.
- Opening time, idle CPU and base memory are recorded.

Status: all seen working, with the shim, except that multiple displays are
[untested](PLATFORM.md#still-to-check-by-hand): only one was available.

**1. App launcher.** App list, fuzzy search, icons, keyboard control, launch on Enter.
Done when it can launch any installed app.

Status: built. It lists every app Spotlight knows in these folders. A sample of apps was launched, not all
of them, and [some checks need a person](PLATFORM.md#still-to-check-by-hand).

**2. Learning.** Ranking, history, learned terms, most-used list.
Done when the ranking rules above pass as tests and `ff` survives a restart.

Status: built. Every rule passes as a test, and `ff` was taught and kept through a restart in the running app,
with [input sent from inside a test build](PLATFORM.md#milestone-2-measurements).

**3. Files and folders.** Scan, saved index, live updates, exclusions, open and reveal.
Done when a new file is findable within a couple of seconds and the 8 ms target holds on the real index.

Status: built. A new file is findable after 0.3 s. The target holds except for the first key after each launch, which
takes 8 to 9.6 ms, as it did before files were added. What was
[seen in the running app](PLATFORM.md#milestone-3-measurements) used input sent from inside a test build. macOS's own
permission prompts [need a person](PLATFORM.md#still-to-check-by-hand).

**4. Emoji, symbols and web search.**
Done when emoji are found by keyword and copied, and web queries with spaces, `&` and non-English text
open correctly.

Status: built. Emoji are found by Unicode's keywords as well as their names. What was
[seen in the running app](PLATFORM.md#milestone-4-measurements) used input sent from inside a test build and a private
clipboard. The real clipboard and the page a search opens
[need a person](PLATFORM.md#still-to-check-by-hand).

**5. Clipboard history.** Shim, recording, list, search, delete and clear, permission prompt.
Done when copies from other apps appear, marked passwords do not, the limits hold, and idle CPU is still
about 0%.

Status: built. All of this was [seen in the running app](PLATFORM.md#milestone-5-measurements) with copies made by
another program, on a private clipboard, with input sent from inside a test build. The real clipboard, a real password
manager and macOS's own prompt [need a person](PLATFORM.md#still-to-check-by-hand).

**6. Settings and daily use.** Settings window, `Bloodcast.app` bundle with an icon, launch at login,
first-run check that Cmd+Space is free (claiming it succeeds even when another app has it), switch from Option+Space to Cmd+Space.
Done when it has replaced Spotlight's shortcut and starts at login.

Status: built, but not done until you have freed Cmd+Space and turned on **Open at login**; only you may do either. The rest
was [seen in the running app](PLATFORM.md#milestone-6-measurements), with input sent from inside a test build and macOS's
answers about shortcuts and login simulated. The real ones [need a person](PLATFORM.md#still-to-check-by-hand).

Learning comes before files because it shapes the item model, and it is what makes daily use pleasant.

## Risks

| Risk | Plan |
|---|---|
| **Blood is pre-alpha**, and updates may break the code | The compiler is pinned in `package.blood`; update deliberately |
| **The Dock icon returns**, because the shim relies on creating the app object before `ui` does | Repeat the launch check in PLATFORM.md after each Blood update |
| **A second window raises idle CPU**, because `ui.app.Runner` then wakes every 16 ms | Settled at milestone 6: the second window exists only while it is open. It then takes about 3% of a core, and nothing extra once closed |
| **Cmd+Space belongs to Spotlight** on this Mac today | You turn it off in System Settings > Keyboard > Keyboard Shortcuts > Spotlight; Option+Space until then, and Bloodcast switches by itself |
| **macOS asks for access** to Desktop, Documents and Downloads, and may ask again after each rebuild that is signed ad hoc | Refused folders are skipped, and the app says so once and in its settings. Signing with a [Developer ID](PLATFORM.md#signing) should stop the repeated questions |
| **Clipboard permission is refused, or macOS keeps asking** | Settled at milestone 5: the state is checked before reading, nothing is read while macOS refuses or would ask every time, and the list shows how to fix it. A later macOS may start asking by default |
| **Cmd+Shift+V already pastes without formatting** in some apps, and a global shortcut would override it | It is claimed only while the clipboard history is on, and typing `clipboard` works without it. The settings can change it or turn it off |
| **Matching every name per keystroke is too slow** | Settled at milestone 3: a letter mask per name skips most of them, so one core takes at most 3.5 ms for 200,000 entries. Run `blood bench` after changing the search |

## Testing

- **Unit tests:** ranking, usage history, clipboard rules and limits, URL encoding, exclusions, damaged
  data files.
- **In-memory file system:** app discovery and index scanning.
- **Headless UI tests:** typing, selection, Enter and Esc.
- **Benchmarks:** query time on a synthetic 200,000-entry index, with `blood bench`.
- **By hand:** shortcut, focus, multiple displays, full-screen apps.
