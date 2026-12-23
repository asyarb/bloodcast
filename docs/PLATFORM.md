# Platform results (milestone 0)

What a floating panel written in Blood 0.0.19 does on this Mac: M2, macOS 27.0, one built-in 60 Hz
display. Tested on 22 December 2026 by running the app.

**The approach works.** `ui.app.Runner` is enough, so there is no need for the lower-level `ui.Window`
loop. Two gaps needed an Objective-C shim, `shim_mac.m`. Typing into the live panel, Esc, and a second
display still need [a check by hand](#still-to-check-by-hand).

## Results

| Check | Result | What was done and seen |
|---|---|---|
| Shortcut fires while hidden, another app in front | Pass | Option+Space over TextEdit; the panel appeared and TextEdit stayed the front app |
| Same, over a full-screen app | Pass | TextEdit in full screen, 11 opens; the panel was on screen each time |
| Panel takes the keyboard | Pass | With the panel open, the test tool refused to type because focus had left TextEdit; a captured frame showed the cursor in the field |
| Typing reaches the field | Untested live | Passes in a headless test that sends keys through the real view |
| Clicking elsewhere hides it | Pass | Clicked TextEdit; hidden every time |
| Focus returns to the previous app | Pass after a click | Text typed next landed in TextEdit, windowed and full screen. After Esc or the shortcut: untested |
| Esc hides it | Untested live | Passes in the same headless test |
| The shortcut hides it when open | Untested live | Passes in a state test |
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

## What the shim does

- **Keeps the app out of the Dock.** `ui` switches every program to the regular policy as it opens the
  first window, and `set_dock_icon_visible(false)` can only undo that afterwards. The shim creates the app
  object first, from a subclass that only accepts the accessory policy.
- **Turns off the panel animation.** By default macOS changes the panel's size for about 215 ms after it
  appears and fades it out over about 280 ms.

## For later milestones

- The shortcut reaches the app as a key binding in the view: `v.key(.Hotkey { id }, ...)`. It works while
  the panel is hidden.
- macOS lets two programs claim the same shortcut: a second copy of Bloodcast started normally while the
  first held Option+Space. A successful claim does not prove the shortcut is free.
- Losing the keyboard arrives through `Shell.on_change`. The panel hides on it.
- `Runner` callbacks cannot reach the `ui.Window`, so the display is chosen between turns: the state goes
  Hidden, Opening, Open.
- With more than one window, `Runner` wakes every 16 ms (read in its source, not measured). Check idle CPU
  again when the settings window arrives.
- `blood lint` also prints advice about Blood's own packages. Only lines naming this project's files
  matter; the exit status is 0 when there are no warnings.
- The compiler is pinned by `toolchain: "0.0.19"` in `package.blood`, and the packages by `package.lock`.

## Still to check by hand

Build and start it:

```bash
blood build && ./bloodcast
```

1. Click into any text field in another app, then press Option+Space. The panel should appear.
2. Type a few words. They should appear in the panel. About half a second after opening, a line such as
   "34 items in /Applications" should appear under the field; that is the worker's result.
3. Press Esc. The panel should go, and typing should continue in the other app without a click.
4. Press Option+Space twice. The panel should open, then close, and typing should again go to the other app.
5. With a second display attached, move the pointer to each display and press Option+Space. The panel
   should open on the display with the pointer.

Press Ctrl+C in the terminal to quit.
