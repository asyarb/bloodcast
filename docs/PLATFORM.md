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

## What the shim does

- **Keeps the app out of the Dock.** `ui` switches every program to the regular policy as it opens the
  first window, and `set_dock_icon_visible(false)` can only undo that afterwards. The shim creates the app
  object first, from a subclass that only accepts the accessory policy.
- **Turns off the panel animation.** By default macOS changes the panel's size for about 215 ms after it
  appears and fades it out over about 280 ms.
- **Reports the appearance** (light or dark), and **Finder's name for an app**.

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
- **History and 180,000 files:** `search.run` looks each match up in the history, and the most-used list looks up
  every item. That is free for 101 apps; measure it at milestone 3. The history holds at most 1,000 items, so
  looking those up in the index instead is the way out.
- **Saving:** `history.save` and `history.load` show the pattern for other data files: `AtomicFile` with mode
  `0600`, a version, and setting a damaged file aside. `Fs.write_atomic` would leave files readable by others.
- **Quitting:** SIGINT, SIGTERM, SIGHUP and a macOS quit all end the main loop, then the workers finish queued
  jobs. `Signals.poll_fd` can be watched with `Shell.fd`. Only a forced kill within the tenth of a second or so
  that a launch takes loses a pick. Ctrl+C also reaches a launch in progress, which may then count as failed.
- With more than one window, `Runner` wakes every 16 ms (read in its source, not measured). Check idle CPU
  again when the settings window arrives.
- `blood lint` also prints advice about Blood's own packages. Only lines naming this project's files
  matter; the exit status is 0 when there are no warnings.
- The compiler is pinned by `toolchain: "0.0.19"` in `package.blood`, and the packages by `package.lock`.

## Still to check by hand

Run `blood build`, then type `./bloodcast` in a terminal. Press Ctrl+C there to quit.

1. **Real typing (milestone 1).** Press Option+Space, type `calc`, and press Enter: Calculator opens and the
   panel goes away. Try the arrow keys, Cmd+Enter, and Esc twice.
   Then teach it something (milestone 2): type `te`, move down to an app that is not first, and press Enter. Open
   the panel again: the app is listed before you type, and `te` now puts it first. Press Ctrl+C, start
   `./bloodcast` again, and check that both still hold.
2. **Trackpad.** Type `s` and scroll the list. Only a headless test has done this so far.
3. **Glass.** Open the panel over a bright window and over a dark one, in light and in dark appearance. The text
   should be easy to read each time.
4. **Second display (milestone 0).** Move the pointer to each display and press Option+Space: the panel should
   open on the display with the pointer.
