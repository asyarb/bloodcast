# Platform results

What a floating panel written in Blood 0.0.19 does on this Mac: M2, macOS 27.0, one built-in 60 Hz
display. Tested on 22 December 2026 by running the app. The results are from milestone 0 unless they say
otherwise.

**The approach works.** `ui.app.Runner` is enough, so there is no need for the lower-level `ui.Window`
loop. Two gaps needed an Objective-C shim, `shim_mac.m`. What is still
untested is [listed below](#still-to-check-by-hand).

## Results

| Check | Result | What was done and seen |
|---|---|---|
| Shortcut fires while hidden, another app in front | Pass | Option+Space over TextEdit; the panel appeared and TextEdit stayed the front app |
| Same, over a full-screen app | Pass | TextEdit in full screen, 11 opens; the panel was on screen each time |
| Panel takes the keyboard | Pass | With the panel open, the test tool refused to type because focus had left TextEdit; a captured frame showed the cursor in the field |
| Typing reaches the field | Pass | Checked by hand by the user; also a headless test that sends keys through the real view |
| Clicking elsewhere hides it | Pass | Clicked TextEdit; hidden every time |
| Focus returns to the previous app | Pass | After a click, text typed next landed in TextEdit, windowed and full screen. After Esc and the shortcut, checked by hand by the user |
| Esc hides it | Pass | Checked by hand by the user; also in the same headless test |
| The shortcut hides it when open | Pass | Checked by hand by the user; also in a state test |
| Appears on the display with the pointer | Partly | Centred on the only display. **Multiple displays are untested** |
| No Dock icon, including during launch | Pass, with the shim | Without it, the app was a regular Dock app for 155 to 482 ms in two launches. With it, never in four |
| A worker can wake the window, without polling | Pass | The worker's result woke the sleeping main loop 504 ms after opening, 500 ms of which is a deliberate delay |

## Measurements

| Measure | Result | Target |
|---|---|---|
| Shortcut to visible panel | median 12 ms, worst 43 ms, 15 opens | under 50 ms: met |
| Click elsewhere to hidden | 21 to 42 ms, 15 times | none set |
| CPU while hidden | 0.03% over 40 s | about 0%: met |
| Memory while hidden | 26 MB footprint, 33 MB peak, 82 MB resident | under 150 MB with the full index: 26 MB is the base |

How each was measured:

- **Shortcut to visible:** a separate program checked the system's key-press counter and the list of
  on-screen windows, with a 0.2 ms pause between checks. The time runs from the counter moving to the
  panel being listed at full size and opacity. The display can take up to one more frame (17 ms) to show
  it. Key presses were synthetic. The 43 ms was the first open after launch; the rest were 8 to 23 ms.
- **CPU and memory:** `proc_pid_rusage`, before and after 40 s hidden. "Footprint" is the figure Activity
  Monitor shows.
- **Wake-ups:** about 7 a second while hidden. A 5 s sample showed every thread blocked in the kernel. The
  few wake-ups it caught were messages from the macOS window server, not a timer in the app.
- **Dock icon:** a separate program launched the app and read its activation policy about every
  1 to 2 ms. macOS gives a Dock icon only to the "regular" policy.

These opens were measured on a build identical except for one later change to how the worker handles a
failed wake-up. The final build was launched again for the Dock check only.

### Milestone 1 measurements

With 101 apps installed. Keys and the shortcut were sent inside a test build of the app, because the test
tools may not press real keys here. That build differed from the real one only in the code that sends them
and logs the time.

| Measure | Result |
|---|---|
| Shortcut event to visible panel | median 8 ms, worst 46 ms (the first after launch), 15 opens |
| Keystroke to ranked results | median 0.3 ms, worst 8.7 ms, 59 keystrokes. The search itself takes 0.004 ms |
| CPU while hidden | 0.01% over 35 s, about 7 wake-ups a second |
| Memory while hidden | 25 MB footprint when fresh; 37 MB after 15 searches, with a 70 MB peak |
| Scanning for apps | 1 ms or less, with warm caches |

The opening time starts when macOS would hand the app the shortcut, so it leaves out the system's own part,
which milestone 0 included. The few keystrokes of about 8 ms each brought new names on screen.

### Milestone 2 measurements

Measured like milestone 1, with 101 apps and a history at its limits: 1,000 items and 2,000 terms with 8 items
each, a 2 MB file. Real histories will be far smaller.

| Measure | Result |
|---|---|
| Keystroke to ranked results | median 0.3 ms, 95% under 0.5 ms, worst 8.3 ms, 60 keystrokes |
| Shortcut event to visible panel | median 16 to 21 ms, worst 28 ms, over 5 runs of 15 to 25 opens, leaving out the first open of each |
| The first open after launch | 45 to 57 ms in 5 runs: **sometimes over the 50 ms target** |
| CPU while hidden | 0.01% over 30 s, about 7 wake-ups a second |
| Memory while hidden | 27 MB when fresh without history, 44 MB with a full one, 56 MB after 15 searches, with a 74 MB peak |

Opening is slower than the 8 ms recorded for milestone 1, but not because of history: an empty history gave
18 to 20 ms, and the milestone 1 test build, run again in turn with this one, gave 18 to 19 ms and 47 to 54 ms for
the first open. The cause was not found. Compare builds in one sitting, not with older numbers.

Seen in the running test build: picking the third result for `ff` put it first at the next opening, and still
after a restart; picks made 5 ms before SIGTERM and before a normal macOS quit were saved; an app that could not be
opened taught nothing; a damaged file was set aside.

### Milestone 3 measurements

Measured like milestone 1, with the real home folder (120,424 entries) and a temporary data folder.

| Measure | Result |
|---|---|
| Keystroke to ranked results, 1 letter | median 0.4 ms, 12 keystrokes; the first after launch takes 8 to 9.6 ms |
| 2 letters | median 1.5 ms, worst 2.3 ms, 11 keystrokes |
| 3 or more | median 1.0 ms, worst 2.7 ms, 32 keystrokes |
| The same while `git checkout` replaces 20,000 files | worst 3.5 ms, except the first key |
| Search alone, synthetic 200,000 entries (`blood bench`) | 3.4 ms at worst (`il`), 1.6 ms (`rep`), 0.1 ms (long queries) |
| Launch to searchable | 0.12 s with a saved index, 0.9 s without |
| Scan of the whole home | 0.33 to 0.36 s with warm caches; no cold scan was measured |
| New file to findable | 0.27 s, 3 times |
| CPU while hidden | 0.014% over 25 s |
| CPU during constant `git checkout` of 20,000 files | 6.4% of one core over 19 s (38% before updates were spaced out) |
| Memory | 53 to 78 MB when fresh, 75 MB after 12 searches, 48 MB when idle for a while; peak 87 MB |
| Shortcut event to visible panel | median 18 ms, worst 26 ms, 11 opens after the first |
| The first open after launch | 30 to 38 ms in one sitting of 6, 42 to 49 ms in another; single runs took up to 57 ms |

- **First open:** the milestone 2 build, run in turn with this one, gave 30 to 39 ms and 44 to 50 ms, so files did not
  change it. It is **sometimes over the 50 ms target**. Showing the panel invisibly at
  launch did not help, and the cause was not found.
- **First key:** the milestone 2 build also takes 8 ms for it. The cause was not found.
- **Index size:** a separate count found 698,000 visible items under home outside `~/Library`. The folders left out by
  name bring that to 146,000, and build output and bundles to 120,000.

Seen in the running test build, on a made-up home folder: a file created, renamed, moved with its folder and deleted
while the list was open; Enter on a file and a folder, and Cmd+Enter; a file picked for `cal` coming first, also after
a restart; an item deleted just before Enter, which gave a message and taught nothing; a damaged index, rebuilt; 6,000
folders created and deleted at once; 30,000 created while the app was frozen, after which the index matched the disk;
and refused folders, both by file permissions and by a sandbox rule, skipped without a word. macOS's own refusal
is untested. That FSEvents reports dropped events was tested only with made-up records.

### Milestone 4 measurements

With the real home folder and a temporary data folder. Times run from sending a key into the app's event queue to the
moment it starts drawing the new list, so they include about 1.5 ms that earlier tables leave out. The milestone 3 build
was measured in turn with this one, in the same way, twice each. After Unicode's keywords were added, which doubled the
table, the build was measured again, in turn with the one before. The ranges cover both.

| Measure | Milestone 3 | Milestone 4 |
|---|---|---|
| First key after launch | 14 to 15 ms | 6 to 9 ms, mostly 6 |
| 1 letter | median 2 ms, worst 2.1 ms | median 2 ms, worst 2.2 ms |
| 2 letters | median 2.2 ms, worst 3.4 ms | median 2.1 ms, worst 2.8 ms |
| 3 or more | median 1.9 ms, worst 3.6 ms | median 2.1 ms, worst 3.8 ms |
| `:` alone | | median 1.6 ms, 6 to 8 ms the first time |
| `:` and more | | median 2.6 ms (1.9 before keywords), worst usually 8 ms, once 15 ms |
| First opening after launch | 41 to 47 ms, 5 launches | 40 to 62 ms, about 30 launches: **over the target in about one of five** |
| Later openings | median 12 to 15 ms, worst 25 ms | median 9 to 14 ms, worst 25 ms |
| CPU while hidden | | 0.010 to 0.014% over 9 and 14 s, about 7 wake-ups a second |
| Memory while hidden | | 52 to 59 MB fresh, 62 to 70 MB after use, peak 89 MB |
| Size of the program | 2.82 MB | 2.99 MB |

- **The emoji search itself** takes 0.01 ms for `:`, 0.28 ms for `:s`, and adds 0.2 ms to an ordinary search
  (`blood bench`). Reading the table at launch takes 0.5 ms. The slow cases are macOS drawing eight emoji for the first
  time, after the results are known.
- **First key, solved:** a profile showed macOS working out which languages the keyboard can type, for 7 ms. The shim now
  asks for that at launch.
- **First opening, not solved:** a profile showed macOS loading parts of itself when a text field first gets the
  keyboard, such as password AutoFill.

Seen in the running test build, in light and dark: emoji and symbols in the list, `:` alone and with words, emoji found
by keyword with and without `:` (`laugh`, `celebrate`, `love`), couples and families drawn as one picture, the web row
last and alone, copying six emoji and symbols, a copy that was made to fail, and Cmd+Enter doing nothing for emoji. A web
search with spaces, `&`, `#`, `+`, `%`, quotes, `é` and `東京` was sent by the default browser to a local test server
exactly as typed, and left nothing in the history. One real Google search was opened without an error; its page was not
looked at. The copies went to a private clipboard in the test build, so the real one still needs a check by hand.

### Milestone 5 measurements

Measured like milestone 4, but with a made-up home folder of 120,000 files, a private clipboard, and invented text. The
milestone 4 build ran in turn with this one. "Full" is 500 items of 100 KB, 51 MB in all, which is as much as the limits
allow and far more than ordinary use.

| Measure | Milestone 4 | Milestone 5 |
|---|---|---|
| CPU while hidden, 40 s | 0.0073% | 0.0069% with the history off, 0.0097% on and full |
| Wake-ups a second | 6.6 | 7.6 off, 9.5 on |
| Copy in another app to saved on disk | | median 224 ms, worst 499 ms, 35 copies: the wait for the next check. After 5 minutes hidden, 218 ms |
| Key to new list, history full | | median 0.6 ms for words that are found, 2.4 ms for one that is not; first key 5.7 ms |
| Key to new list, ordinary search | median 2 ms, worst 7.9 ms | median 2 ms, worst 7.8 ms |
| First opening, Option+Space | 41 to 47 ms, 5 launches | 39 to 42 ms, 5 launches |
| First opening, Cmd+Shift+V | | 45 to 55 ms, about 15 launches: **sometimes over the target** |
| Later openings, Option+Space | median 8.7 ms, worst 11.5 ms | median 9.0 ms, worst 11.5 ms |
| Later openings, Cmd+Shift+V | | median 8.1 ms, worst 10.4 ms |
| Alternating between the two | | 8 to 23 ms: the panel changes size |
| Memory, history off | 67 MB, peak 84 MB | 66 MB, peak 84 MB |
| Memory, history full | | 142 to 147 MB, **peak 160 to 167 MB** |

- **The very first start of a freshly built program** can be slower: 84 and 407 ms to the first opening, once each. It
  did not happen again with the same build. The first keys can then take 20 to 38 ms too, instead of 7 to 9.
- **Memory:** Blood keeps every text over 64 KB in a block of 144 KB, so a full history takes 72 MB instead of 51. The
  150 MB target is met at rest, but not at the peak, and only with hundreds of texts over 64 KB.
- **Search alone** (`blood bench`): 1.9 ms through all 500 items without a match, 2.3 ms for a word with accents.

Seen in the running test build, with another program doing the copying:

- Recorded: text, a link, Japanese, Polish, Arabic and emoji, two texts at once, UTF-16, a picture with text, line breaks,
  and a text of exactly 100 KB.
- Not recorded, and contents never read: concealed, transient and auto-generated copies, a marker on the second of two
  items, files, a picture alone, Bloodcast's own emoji, and copies made while the history was off or macOS denied access.
  One byte over 100 KB and blank text were read but not kept.
- An app that took 4 seconds to hand over its text: the panel opened, searched and answered as usual meanwhile.
- Search, copying back, a copy back that was made to fail, deleting one item, clearing, and turning off and on.
- The same text twice, 501 saved items, an item turning 30 days old while the app ran, and a restart.
- Three damaged items and a damaged settings file, a folder that could not be written, and quitting right after a copy.
- The answer "ask every time" to macOS's question, simulated: the panel opens by itself and says what to do.
- The list, search, the explanation, the denied state and the empty list in light and dark; the other pages in one of
  them. The main results never showed copied text, and the usage history held none.

### Milestone 6 measurements

Measured like milestone 5, with 120,000 files. The Mac ran **on battery** this time, and everything was two to three times
slower than in the table above, milestone 5 included. So only compare the two columns with each other.

| Measure | Milestone 5 | Milestone 6, as `Bloodcast.app` |
|---|---|---|
| First opening after launch | 66 to 83 ms, 8 launches | 58 to 78 ms, 8 launches |
| Later openings | medians 17 to 27 ms, worst 34 ms | medians 25 to 28 ms, worst 33 ms |
| Key to new list | median 5 ms, first key 20 to 21 ms | median 5 to 6 ms, first key 23 to 26 ms |
| CPU while hidden | 0.06% | 0.05% |
| CPU with the settings window open | | 3.1%, 67 wake-ups a second |
| CPU after closing it | | 0.04 to 0.06%, after a short burst of up to 0.5% in the first 10 to 25 s |
| Memory | 69 MB, 93 to 99 MB after use, peak 114 MB | 70 MB, 94 to 99 MB after use, peak 118 MB |

- **Later openings** may have become a few milliseconds slower. The runs overlap, so this is not certain.
- **The targets of 50 ms and 8 ms** are met on battery except for the first opening and the first key, and single keys of up
  to 13 ms. Measure again on mains power before drawing conclusions.

Seen in the running test build, some of it from the app bundle:

- The first start with Cmd+Space taken and free, and the switch between them while the window was open. With macOS's real
  list, Bloodcast found that Spotlight has Cmd+Space, and used Option+Space.
- Recording a shortcut, the refusal of a plain letter and of one that macOS uses, one that macOS did not let Bloodcast have, and
  none left at all. The other refusals were only tested without a window.
- Every setting changed with the keyboard, saved, and still there after a restart where that was tried: shortcut, search
  engine, own address, excluded folder, clipboard history. An excluded folder disappeared from the results and came back.
- Settings from milestone 5, a damaged file, and a data folder that cannot be written.
- A second copy, which ended and brought up the settings of the first. Opening the app again did the same.
- Quitting by typing `quit`, with Cmd+Q, with macOS's own quit event as at logout, and with SIGTERM.
- Started with `open`: macOS counts it as an app without a Dock icon, and it found and opened an app and a file.
- Two folders without permission: the panel said so once, and the settings afterwards. This used ordinary file permissions, not
  macOS's prompt.
- The settings window in light and dark.

Simulated, so never seen for real: macOS freeing Cmd+Space, every state of **Open at login**, and the pages of System Settings
opening. The folder chooser really opened, but its answer was made up.

### Clipboard permission

- **This macOS does not ask by default.** `NSPasteboard.accessBehavior` was read, without touching the contents, from a
  bare program started by a shell, the same program started by `launchd`, and an ad hoc signed `.app` started with
  `open`. All three got "always allow", although none had ever asked.
- **It does with Apple's preview switch.** With `-EnablePasteboardPrivacyDeveloperPreview YES` as arguments, the first and
  the last got "default", which means that the first read asks. So `./bloodcast -EnablePasteboardPrivacyDeveloperPreview YES`
  tries out the real prompt without changing any setting.
- **So the bundle and its signature make no difference to the state before anyone has answered.** Whether an answer
  survives a rebuild, and which name System Settings lists for a program started from a terminal, is unknown, because
  answering the prompt is left to the user.
- **While that switch is on, only the main thread may read `accessBehavior`.** AppKit then waits for another process, about
  87 ms the first time, and ends the program if that happens on another thread. Without the switch it returns at once on
  any thread, so the crash stayed hidden until the switch was used. The recorder therefore gets the state that the main
  thread saw last, and never waits for it. This raised the idle CPU use with the history on from 0.015% to 0.021%,
  measured side by side. Reading contents does not wait in that way: a read off the main thread worked with the switch
  on, though only on a private pasteboard, for which macOS does not ask.
- Bloodcast compares the state twice a second, but whether macOS updates it in a running program is untested. If not, a
  restart is needed after changing it in System Settings.

### Signing

`build-app.sh` signs ad hoc, so anyone can build without an Apple account. macOS then knows the app by its exact contents, so
it may ask about folders and the clipboard again after each rebuild. This has not been tried, because the prompts are for
you to answer. Started from a terminal, a program normally has the terminal's access, and no rebuilt copy was refused.

With a Developer ID certificate, macOS should know every build as the same app and not ask again. To use one:

```bash
BLOODCAST_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./build-app.sh
```

This also adds a secure timestamp from Apple, which notarization requires. A name that does not exist makes the script fail
and leaves the last app in place.

`release.sh` does the rest for a [release](../CONTRIBUTING.md#make-a-release): it has the app notarized, attaches Apple's
ticket, and packs it. Tried on 22 December 2026, only on this Mac:

- Apple accepted the app without remarks, after about 22 minutes for this first submission. A build without the hardened
  runtime and the timestamp was refused within a few minutes, and the script printed why.
- The unpacked app passed `codesign --verify --strict --deep` and `xcrun stapler validate`, and `spctl` called it "Notarized
  Developer ID", also with the quarantine mark that a browser sets. It started and quit from a shell.
- **Not tried:** downloading it with a browser, macOS's question at the first start, whether permissions survive an update,
  and any other Mac or macOS version.

Notes on every build:

- **The hardened runtime is always on**, also when signing ad hoc, so that every build behaves like a released one. Nothing
  broke and no entitlement is needed. Seen in the bundle with it: the first run with macOS's real shortcut list, the
  settings, the folder chooser, a private clipboard history, starting an app, and quitting.
- **The bundle identifier is `com.asyarb.bloodcast`.** Keep it: macOS ties permissions and the login item to it, so a new one
  would reset both.

## What the shim does

- **Keeps the app out of the Dock.** `ui` switches every program to the regular policy as it opens the
  first window, and `set_dock_icon_visible(false)` can only undo that afterwards. The shim creates the app
  object first, from a subclass that only accepts the accessory policy.
- **Turns off the panel animation.** By default macOS changes the panel's size for about 215 ms after it
  appears and fades it out over about 280 ms.
- **Reports the appearance** (light or dark), and **Finder's name for an app**.
- **Lists a folder** with `getattrlistbulk`, and **reports changed folders** with FSEvents. It leaves out `~/Library`
  and hidden folders, waits half a second at most to gather changes, and asks for a full scan if macOS dropped events
  or more than 5,000 folders changed.
- **Reads the shortcuts of macOS** with `CopySymbolicHotKeys`, which changes nothing. The first call takes about 60 ms, later
  ones 10 ms.
- **Records keys** with their numbers, which `ui` does not pass on, and names them for the current keyboard layout.
- **Quits when macOS asks.** `ui` answers "not now", which would hold up a logout.
- **Keeps a second copy from running**, with a lock on `running.lock` in the data folder that ends with the program, and a signal
  to the first copy.
- **Adds the menu bar icon** and its menu. Its items report to the main loop like everything else.
- **Starts at login** with `SMAppService`, chooses folders, and opens pages of System Settings.
- **Watches the clipboard:** the change counter, the permission state, and one call that checks the markers of every item
  before it reads any text.

## For later milestones

- The shortcut reaches the app as a key binding in the view: `v.key(.Hotkey { id }, ...)`. It works while
  the panel is hidden.
- macOS lets two programs claim the same shortcut: a second copy of Bloodcast started normally while the
  first held Option+Space. A successful claim does not prove the shortcut is free.
- Losing the keyboard arrives through `Shell.on_change`. The panel hides on it. The same event reports a
  resize, and says "not focused" if the panel is not on screen yet. Hide only when focus was held and then lost.
- A click on an empty part of the panel takes the keyboard from the text field. The view handles that click
  itself and puts the focus back. Tab is claimed for the same reason.
- Colours are blended in linear light: white at 6% over the dark panel is already a clear highlight, while
  black over the light one needs about 18%.
- A text field draws its text at the top, and its cursor as tall as the field. Give it the height of one line and
  centre it in a row. Its hint uses the text colour.
- `watch` sleeps until something changes, and cannot be interrupted, so the app exits without waiting for it.
- `/usr/bin/open` waits only until the app has been started, and fails with a readable first line of text.
- `Window.screenshot` leaves out the glass. A program can capture its own window, glass included, without
  the Screen Recording permission, but not what is behind it.
- `Runner` callbacks cannot reach the `ui.Window`, so the display is chosen between turns: the state goes
  Hidden, Opening, Open.
- **Trying things out:** `BLOODCAST_DATA=/some/folder ./bloodcast` keeps that copy's data apart from your own.
  Two copies sharing a folder overwrite each other's picks.
- **History ids:** history knows items only by `Item.path`. Give every later kind a unique, stable value there
  (for emoji, the character; for web search, a fixed name) and it will learn them without changes.
- **History and files:** the up to 1,000 items in the history are looked up in the index, not the other way round.
  That takes under 1 ms. Items no longer in the index are not shown, but stay in the history.
- **Searching stays on the main thread.** It takes at most 3.5 ms. A new source that takes longer needs a worker.
- **Copying:** `ui.Window.clipboard_write` replaces the clipboard with plain text and returns whether it worked. It
  needs no permission. It works while the panel is hidden, but only on the main thread, so `hand_over` in `main.blood`
  does it and not a worker.
- **The clipboard belongs to one thread.** `NSPasteboard.generalPasteboard` is a single object for the whole program, and
  using it from two threads crashed. `ui` uses it on the main thread, also for Cmd+C and Cmd+V in the text field. The
  recorder therefore reads with the C Pasteboard Manager and a `PasteboardRef` of its own. Tens of thousands of copies
  during its reads gave no crash and no torn text.
- **Bloodcast's own copies** raise the change counter like anyone else's. `copy` in `main.blood` notes the counter after
  each, so that the recorder does not read them. Send every new kind of copy through it.
- **Settings:** add a field with a default to `settings.Settings`, and read it in `decode`. Change it in the model and
  push `Chore.SaveSettings`; one thread does all the saving. The settings window can turn the clipboard history on and off
  the same way as the page in the panel, `State.choose`.
- **Shortcuts** are claimed and given back in `Held.claim`, and `State.claims` says which. macOS passes on no key that is
  claimed, so none is while one is recorded.
- **Cmd+Shift+V:** macOS accepted and released the real one in a small
  test program. While it is held, no other app receives it.
- **Drawing while hidden:** hiding draws two more frames. If something makes the hidden panel draw a third within about
  17 ms, macOS makes it wait for a full second, and an opening in that time waits too: 660 ms was measured. A worker's
  result is enough to cause it, so do not send one straight after hiding. Copying therefore teaches the main loop's
  history directly, and the worker only saves.
- **Emoji and symbols are drawn differently:** `IconKind.Emoji` draws anything that is not an emoji in black, which
  cannot be seen in the dark appearance. Symbols are text instead. Emoji inside ordinary text, such as in the search
  field, come out grey.
- **Test input:** a made-up key event carries only characters up to U+FFFF. Send emoji to the text field with
  `insertText:`, as macOS does. A test build can swap `NSPasteboard.generalPasteboard` for a private one, and define
  `RegisterEventHotKey` itself so as not to share the shortcut with a running copy. For the clipboard history it must also
  define `PasteboardCreate`, or the recorder would read the real clipboard. Make it refuse to start without a private one.
  Do not replace `accessBehavior` in every run: a private pasteboard does not take the path that asks macOS, so also test
  with the real pasteboard's state, which says nothing about its contents.
- **Changing the index:** the worker and the main loop each hold a copy. Send an `index.Change` and apply it to both;
  an entry's number is its position, so the copies must stay identical.
- **The index file** is tied to the rules and the home folder, and is made again if either changes, so new settings for
  excluded folders only need to change `files.Rules`.
- **A made-up home:** `HOME=/some/folder BLOODCAST_DATA=/other/folder ./bloodcast` indexes only that folder.
- **Saving:** `history.save` and `history.load` show the pattern for other data files: `AtomicFile` with mode
  `0600`, a version, and setting a damaged file aside. `Fs.write_atomic` would leave files readable by others.
- **Quitting:** SIGINT, SIGTERM, SIGHUP and a macOS quit all end the main loop, then the workers finish queued
  jobs. `Signals.poll_fd` can be watched with `Shell.fd`. Only a forced kill within the tenth of a second or so
  that a launch takes loses a pick. Ctrl+C also reaches a launch in progress, which may then count as failed.
- With more than one window, `Runner` wakes every 16 ms: 67 wake-ups a second were measured. So the settings window is only
  declared while it is open.
- **A test build of milestone 6** must also define `CopySymbolicHotKeys`, and replace the methods of `SMAppService` and
  `NSWorkspace.openURL:`, so that it neither registers a login item nor opens System Settings.
- `blood lint` also prints advice about Blood's own packages. Only lines naming this project's files
  matter; the exit status is 0 when there are no warnings.
- The compiler is pinned by `toolchain: "0.0.19"` in `package.blood`, and the packages by `package.lock`.

## Still to check by hand

Build the app with `./build-app.sh`, drag `build/Bloodcast.app` to the Applications folder, and open it there. Quit any copy
from milestone 5 or earlier first. The items marked with a milestone are older than the app, and still open.

1. **Permission prompts.** On the first start, macOS should ask about Desktop, Documents and Downloads by the name Bloodcast.
   Allow them, and find a file in each. If you refuse one, Bloodcast should say so when you next open it.
2. **Cmd+Space.** Open System Settings > Keyboard > Keyboard Shortcuts… > Spotlight, turn off "Show Spotlight search", and
   click Done. The window should say that Cmd+Space now opens Bloodcast, without a restart, and
   it should open over a full-screen app too.
3. **Open at login.** Turn it on, and look for Bloodcast in System Settings > General > Login Items. Log out and in again: the
   logout should not be held up, and Bloodcast should be running without showing anything.
4. **Icon.** Look at the app in Finder, in light and in dark appearance.
5. **Real typing (milestone 1).** Press Option+Space, type `calc`, and press Enter: Calculator opens and the
   panel goes away. Try the arrow keys, Cmd+Enter, and Esc twice.
   Then teach it something (milestone 2): type `te`, move down to an app that is not first, and press Enter. Open
   the panel again: the app is listed before you type, and `te` now puts it first. Quit, open it
   again, and check that both still hold.
6. **Trackpad.** Type `s` and scroll the list. Only a headless test has done this so far.
7. **Glass.** Open the panel over a bright window and over a dark one, in light and in dark appearance. The text
   should be easy to read each time.
8. **Files (milestone 3).** Type part of a file's name and press Enter: it opens. Try Cmd+Enter, and a folder.
9. **Refused folders (milestone 3).** Turn one folder off in System Settings > Privacy & Security > Files & Folders, and reopen
   Bloodcast. It should find nothing in it and go on working.
10. **Emoji (milestone 4).** Type `:rocket` and press Enter, then paste into any app: 🚀 appears. Type `:` and the rocket
   is first. Do the same with `:em dash`.
11. **Web (milestone 4).** Type `cats & dogs 東京` and press Enter: your browser shows Google results for exactly that.
12. **Clipboard history (milestone 5).** Type `clipboard`, press Enter, read the page and choose "Turn on". Copy text in
   two apps, press Cmd+Shift+V, and pick the older one with Enter: pasting gives that text. Press Cmd+Shift+Backspace in
   the list and choose "Turn off, and delete" when done.
   - **Password manager:** copy a password with it. The list must not show it. If it does, that app does not mark its copies.
   - **Paste without formatting:** press Cmd+Shift+V in an app that uses it for that, such as a browser. It opens the list
     instead. Decide whether that is acceptable.
   - **Permission:** quit, run
     `open -a Bloodcast --args -EnablePasteboardPrivacyDeveloperPreview YES`, turn the history on and copy something.
     macOS should ask, and the panel should go on working while it does. Look for the name in System Settings > Privacy &
     Security > Paste from Other Apps, refuse it there, and see whether the list says so without a restart.
13. **Second display (milestone 0).** Move the pointer to each display and press Option+Space: the panel should
   open on the display with the pointer.
