# How macOS and Blood behave

What was learned by running Bloodcast, and neither the code nor a test can show. Seen with Blood 0.0.19 on an M2 with macOS 27.0 and
one 60 Hz display, in December 2026.

## Traps

Check these again after updating Blood. The first group is worked around in `shim_mac.m`.

- **Dock icon.** `ui` makes every program a regular app as it opens the first window, and `set_dock_icon_visible(false)` only undoes that
  afterwards: the icon showed for 155 to 482 ms. The shim creates the app object first, from a class that accepts no other policy.
- **Logout.** `ui` answers "not now" when macOS asks the app to quit, which would hold up a logout.
- **Animation.** macOS takes about 215 ms to scale the panel in and 280 ms to fade it out.
- **First key.** macOS works out which languages the keyboard can type at the first key press, for 7 ms.
- **`watch`** keeps every path in memory, cannot leave out `~/Library`, and cannot be interrupted. It serves only for the app folders,
  and the app exits without waiting for it.

Windows and drawing:

- **Drawing while hidden.** Hiding draws two more frames. A third within about 17 ms waits a full second, and so does an opening
  in that time. Every result of a worker goes through `worker.deliver`, which waits. The answer about
  updates waits in the shim. Anything else that redraws has to wait too.
- **Two windows** make `Runner` wake 67 times a second, so the settings window is only declared while it is open.
- **Losing the keyboard** arrives through `Shell.on_change`, which also reports a resize, and says "not focused" before the panel is on
  screen. Hide only when focus was held and then lost.
- **A click on an empty part** of the panel, and Tab, take the keyboard from the text field.
- **Colours are blended in linear light.** White at 6% is a clear highlight on the dark panel; black on the light one needs about 18%.
- **`IconKind.Emoji`** draws what is not an emoji in black, so symbols are text instead.
- **`Window.screenshot`** leaves out the glass.

Open at login:

- **macOS keeps one login entry for each bundle identifier**, with the path of one app. A copy that asks for its state, as the settings do,
  moves the entry to itself. If that copy is then deleted, nothing starts at login, although the switch still says on. Opening the settings
  of the right copy moves the entry back.

Shortcuts and the clipboard:

- **A successful claim does not prove that a shortcut is free.** macOS lets two programs claim the same one, and both then open.
- **The clipboard belongs to one thread.** Using `NSPasteboard.generalPasteboard` from two crashed. The recorder reads with a
  `PasteboardRef` of its own instead.

## Measurements

The last ones, with 120,000 files, **on battery**, where everything was two to three times slower than on mains power. Compare
builds in one sitting, never with older numbers.

| Measure | Result |
|---|---|
| First opening after a launch | 58 to 78 ms: **over the target** |
| Later openings | medians 25 to 28 ms, worst 33 ms |
| Key to new list | median 5 to 6 ms, first key 23 to 26 ms, others up to 13 ms |
| CPU while hidden | 0.03 to 0.08% |
| CPU with the settings window open | 3.1% |
| Memory | 70 MB, 94 to 99 MB after use, peak 118 MB |
| Memory with 500 clips of 100 KB each | 142 to 147 MB, **peak 160 to 167 MB** |

- **First opening, not solved:** macOS loads parts of itself, such as password AutoFill, when a text field first gets the keyboard.
- **Large clips:** Blood keeps every text over 64 KB in a block of 144 KB.

Older numbers, and what was seen in the running app at each step, are in
[version 0.1.0 of this page](https://github.com/asyarb/bloodcast/blob/v0.1.0/docs/PLATFORM.md).

## Make a test build

To run Bloodcast without touching your own data, clipboard or shortcuts:

- **Data:** `HOME=/some/folder BLOODCAST_DATA=/other/folder ./bloodcast` indexes only that folder and keeps its data apart. Two copies
  that share a data folder cannot run together.
- **Clipboard:** add an Objective-C file that swaps `NSPasteboard.generalPasteboard` for a private one **and** defines `PasteboardCreate`, or
  the recorder reads the real clipboard. Make it refuse to start without a private one. A private pasteboard never makes macOS ask,
  so also test with the real one's state.
- **Shortcuts:** define `RegisterEventHotKey` and `CopySymbolicHotKeys`.
- **Login item and System Settings:** use another bundle identifier, or [your own login entry moves](#traps). Replace the methods of `SMAppService`, and `NSWorkspace.openURL:`.
- **Input:** send emoji to the text field with `insertText:`. A made-up key event carries only characters up to U+FFFF.
- **One at a time:** two test copies running at once take the keyboard from each other, which hides their panels.

## Clipboard permission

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

## System commands

- **Restart, Shut Down and Log Out** are Apple events to `loginwindow`. macOS wants the user's consent for them: a hardened app that had not
  asked got `errAEEventWouldRequireUserConsent`. That takes the `com.apple.security.automation.apple-events` entitlement and
  `NSAppleEventsUsageDescription`, both set in `build-app.sh`. The question blocks the thread that asks, so a worker does.
- **Lock Screen** has no public function. The shim looks up `SACLockScreenImmediate` in Apple's private `login.framework` as it runs, so
  a macOS without it gives an error message instead of a crash. It is there in macOS 27.0.

## Signing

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
- **Not tried:** downloading it with a browser, macOS's question at the first start,
  and any other Mac or macOS version. That an app can update itself was [tried separately](UPDATES.md#what-is-known-and-how).

Notes on every build:

- **The hardened runtime is always on**, also when signing ad hoc, so that every build behaves like a released one. Nothing
  broke. The only entitlement is the one for [system commands](#system-commands). Seen in the bundle with it: the first run with macOS's real shortcut list, the
  settings, the folder chooser, a private clipboard history, starting an app, and quitting.
- **The bundle identifier is `com.asyarb.bloodcast`.** Keep it: macOS ties permissions and the login item to it, so a new one
  would reset both.

## Still to check by hand

Build the app with `./build-app.sh`, drag `build/Bloodcast.app` to the Applications folder, and open it there. No test can
cover these.

1. **Permission prompts.** On the first start, macOS should ask about Desktop, Documents and Downloads by the name Bloodcast.
   Allow them, and find a file in each. If you refuse one, Bloodcast should say so when you next open it.
2. **Cmd+Space.** Open System Settings > Keyboard > Keyboard Shortcuts… > Spotlight, turn off "Show Spotlight search", and
   click Done. The window should say that Cmd+Space now opens Bloodcast, without a restart, and
   it should open over a full-screen app too.
3. **Open at login.** Turn it on, and look for Bloodcast in System Settings > General > Login Items. Log out and in again: the
   logout should not be held up, and Bloodcast should be running without showing anything.
4. **Icon.** Look at the app in Finder, in light and in dark appearance.
5. **Real typing.** Press Option+Space, type `calc`, and press Enter: Calculator opens and the
   panel goes away. Try the arrow keys, Cmd+Enter, and Esc twice.
   Then teach it something: type `te`, move down to an app that is not first, and press Enter. Open
   the panel again: the app is listed before you type, and `te` now puts it first. Quit, open it
   again, and check that both still hold.
6. **Trackpad.** Type `s` and scroll the list. Only a headless test has done this so far.
7. **Glass.** Open the panel over a bright window and over a dark one, in light and in dark appearance. The text
   should be easy to read each time.
8. **Files.** Type part of a file's name and press Enter: it opens. Try Cmd+Enter, and a folder.
9. **Refused folders.** Turn one folder off in System Settings > Privacy & Security > Files & Folders, and reopen
   Bloodcast. It should find nothing in it and go on working.
10. **Emoji.** Type `:rocket` and press Enter, then paste into any app: 🚀 appears. Type `:` and the rocket
   is first. Do the same with `:em dash`.
11. **Web.** Type `cats & dogs 東京` and press Enter: your browser shows Google results for exactly that.
12. **Clipboard history.** Type `clipboard`, press Enter, read the page and choose "Turn on". Copy text in
   two apps, press Cmd+Shift+V, and pick the older one with Enter: pasting gives that text. Press Cmd+Shift+Backspace in
   the list and choose "Turn off, and delete" when done.
   - **Password manager:** copy a password with it. The list must not show it. If it does, that app does not mark its copies.
   - **Paste without formatting:** press Cmd+Shift+V in an app that uses it for that, such as a browser. It opens the list
     instead. Decide whether that is acceptable.
   - **Permission:** quit, run
     `open -a Bloodcast --args -EnablePasteboardPrivacyDeveloperPreview YES`, turn the history on and copy something.
     macOS should ask, and the panel should go on working while it does. Look for the name in System Settings > Privacy &
     Security > Paste from Other Apps, refuse it there, and see whether the list says so without a restart.
13. **System commands.** Save your work first. Choose Lock Screen, then Sleep. Choose Restart: macOS asks whether Bloodcast may
   control "loginwindow", and then shows its own question. Cancel that one. Do the same with Shut Down and Log Out. Then refuse
   Bloodcast in System Settings > Privacy & Security > Automation, and see whether Restart says so.
14. **Second display.** Move the pointer to each display and press Option+Space: the panel should
   open on the display with the pointer.
