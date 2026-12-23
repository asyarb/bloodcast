# Plan: updating Bloodcast from within

**Status: approved, with the suggested answer to each question. Steps 1 and 2 are built, the first rehearsal of step 3 worked, and so did the first real update.** Written in
December 2026 for version 0.1.0. Still open: a login right after an update, and an account that is not an administrator.

## Recommendation

Build a small updater of our own on GitHub releases, using only what macOS provides.

- Once a day, if you agreed to it, Bloodcast reads one small file from the latest GitHub release.
- If there is a newer version, the settings window and the menu bar menu say so. Nothing else does.
- When you click **Update and Restart**, Bloodcast downloads the app and checks that it is signed by our team and notarized
  by Apple. It then swaps the two apps in one step and restarts. If the new one does not start, the old one goes back.

## Before 0.1.0 is published

**The app needs no change, so 0.1.0 need not wait.** It has no updater, so its users install the next version by hand once,
as its README and release notes already say. What later updates rely on, and what cannot be corrected afterwards:

1. **Signed with a Developer ID of team `D3MWLH4B8P`**, notarized, with the identifier `com.asyarb.bloodcast`. macOS uses these
   to recognise a later version as the same app. `release.sh` does not check the team yet; look at
   `codesign -dv build/Bloodcast.app` once before publishing.
2. **A version of three numbers**, in both version fields of the app. `build-app.sh` does this.
3. **A public repository, and a release not marked as a pre-release.** Otherwise the address of the latest release does not work.
4. **Recommended: turn on [immutable releases](https://docs.github.com/en/code-security/supply-chain-security/understanding-your-software-supply-chain/immutable-releases)**
   in the repository settings first. GitHub then refuses to change published files. It
   [only applies to later releases](https://docs.github.com/en/code-security/how-tos/secure-your-supply-chain/establish-provenance-and-integrity/preventing-changes-to-your-releases),
   and files must be attached while the release is still a draft.

## Decisions

| | Question | Decision |
|---|---|---|
| 1 | Our own updater, or Sparkle? | **Our own.** Sparkle is more proven, but does not suit how Bloodcast is built. See [Approach](#approach) |
| 2 | Should Bloodcast look for updates by itself? | **Ask first.** No request is made until you choose. **Check Now** always works |
| 3 | A signing key of our own, besides Apple's? | **No.** It would sit on the same Mac as the Apple key, so it adds little, and losing it would end updates |
| 4 | Publish 0.1.0 without an updater? | **Yes**, after turning on immutable releases. Waiting would only save its first users one manual update |

## Approach

| | Sparkle | Our own | Only tell the user |
|---|---|---|---|
| **What it is** | The usual framework, [2.11.1](https://github.com/sparkle-project/Sparkle/releases/latest) | A few hundred lines (a guess), mostly in the shim | The first half of our own |
| **For** | Years of fixes; handles administrator passwords, small partial updates, key changes | No dependency, and our own quiet interface | Hardly any risk |
| **Against** | See below | We own code that replaces an app, and its mistakes | Every update stays manual, so many people will not update |
| **Licence** | [MIT, with several others inside](https://github.com/sparkle-project/Sparkle/blob/2.x/LICENSE), to add to our notices | None | None |

Why not Sparkle:

- **It would break builds from source.** With the hardened runtime, macOS
  [may refuse to load Sparkle](https://sparkle-project.org/documentation/) into an app signed ad hoc, unless library validation
  is off. Bloodcast always uses the hardened runtime, and contributors sign ad hoc.
- **It is built for Xcode projects.** `build-app.sh` would have to embed the framework and sign its helper programs one by one.
- **It brings its own windows, feed format and key**, for an app of one 3 MB program. The download, tools included, is 16 MB.
- **It needs upkeep too.** Its [list of security fixes](https://sparkle-project.org/documentation/security-and-reliability/) shows
  how hard this work is, and we would have to follow it.

That list is also the best argument *for* Sparkle. Our own updater avoids most of the problems in it by doing less: no
administrator rights, no installer packages, no partial updates, no helper programs, no release notes shown in the app. **If we
ever need one of these, switch to Sparkle instead of adding it.**

Blood's own `http` package is ruled out: Blood's guide calls its encryption unaudited and not for production.

## Checking

- **Source:** `update.json`, attached to each release and read from
  `https://github.com/asyarb/bloodcast/releases/latest/download/update.json`, a
  [documented address](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases):

  ```json
  { "version": "0.2.0", "macos": "15.0" }
  ```

  It holds no address and no text to show. Bloodcast builds the download's address from the version, so a forged file cannot
  send anyone elsewhere.
- **Why not GitHub's API:** without an account it allows
  [60 requests an hour for each internet address](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api),
  which an office shares. **GitHub Pages** would be a second thing to publish and keep in step.
- **When:** once a day, at the earliest ten minutes after launch, at a moment macOS chooses. A failed check waits for the next
  day and says nothing, unless you clicked **Check Now**.
- **What is sent:** an ordinary web request with the name `Bloodcast`. No version, no identifier, no cookies, and a fixed
  language, because macOS would otherwise add yours. GitHub sees your internet
  address and the time, like for any visitor, and [keeps such data](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).
- **Comparing:** three numbers, compared as numbers, so 0.10.0 is newer than 0.9.0. Anything else in the file counts as a failed
  check. A version that needs a newer macOS is not offered.

### Privacy, and what the README must say

"What you type stays on your Mac" remains true. "Nothing leaves the Mac except a web search", in `PLAN.md`, does not. Proposed text:

> **Looking for updates** is off until you turn it on. Bloodcast then asks GitHub once a day whether there is a new version.
> GitHub sees your internet address, but nothing about you or what you do in Bloodcast.

Asking first matches how the clipboard history works. The cost is that people who never answer do not hear about security
fixes. So the question stays in the settings until it is answered.

## Security

**An update is genuine if Apple's signature check says so, not because of where it came from.** Bloodcast checks the unpacked app with
[`SecStaticCodeCheckValidityWithErrors`](https://developer.apple.com/documentation/security/secstaticcodecheckvaliditywitherrors(_:_:_:_:)),
all parts and strictly, against this rule, which is built into the app:

```text
anchor apple generic and identifier "com.asyarb.bloodcast"
and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists
and certificate leaf[subject.OU] = "D3MWLH4B8P" and notarized
```

In words: a Developer ID of our team, this app, and accepted by Apple. The terms are explained in
[Apple's TN3127](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements). In addition, the version
inside the signed app must be the one offered, and newer than the running one.

**The running copy must pass the same rule.** Copies built from source, signed ad hoc or by someone else never replace themselves. They may
check, and then only link to the download page.

| Attack | What happens |
|---|---|
| Changed download, or a fake server | Refused: the signature does not match |
| **Stolen GitHub account** | The thief cannot make an app that passes. They can hide updates, or offer a genuine version that is newer than yours but not the newest. They can also change the release page, which matters to people who download by hand |
| Going back to an old version with a known flaw | Refused: never older than, or the same as, the running one |
| Stolen Apple key alone | Not enough: the thief also needs the GitHub account, and a login for Apple's notary service |
| Both stolen | **Not stopped.** Apple can [revoke the certificate](https://developer.apple.com/support/certificates/) |
| Another program swaps the files between the check and the installation | The app is checked again in its final place before it starts, and swapped back if it fails |
| A program already running as you | Not fully stopped. It can do most things to your files anyway |
| A harmful archive | Unpacked by Apple's `ditto` before it can be checked, in a private folder and with a size limit |

- **The `.sha256` file is not used.** Whoever can change the download can change the checksum. It only finds damaged
  downloads, which the signature check does too.
- **A key of our own** would only help if the Apple key, notary login and GitHub account were all stolen and that key was not.
  It could be added later, in an update that is itself checked the old way.
- **A new certificate** of the same team passes. **A new team does not**: users would then have to install once by hand.

## Installing

1. **Look before downloading.** The app must be in `/Applications` or `~/Applications`, in a folder you can write to, and not on a read-only
   disk. That last check also covers *translocation*, where macOS runs a freshly downloaded app from a hidden read-only place.
   Otherwise Bloodcast says why and offers the download page. It never asks for an administrator password.
2. **Download and unpack** into the [temporary folder macOS gives for replacing items](https://developer.apple.com/documentation/foundation/filemanager/url(for:in:appropriatefor:create:)),
   on the same disk. Then check it.
3. **Save**, as when quitting.
4. **Swap** the two apps with `renamex_np` and `RENAME_SWAP`. This is one step for the file system: there is always a whole app
   in place, also if Bloodcast is killed halfway. Check the new one again there.
5. **Start the new app** while the old one still runs. It first tells the old one that it has started, then waits for the lock
   on `running.lock`.
6. **The old app deletes itself from the temporary folder and quits.** If it hears nothing for ten seconds, it swaps back, goes on running and
   says so.

What this does and does not cover:

- **Going back** covers an app that macOS refuses, that crashes at once, or that hangs. If the old app is itself killed in those
  seconds, the new one stays. It does not cover one that starts and then
  misbehaves. Then you download the older version by hand, and `release.sh` must be followed by really trying the app.
- **The single-copy lock:** today a second copy ends at once. The new copy gets an argument that makes it wait up to 15 seconds instead,
  longer than the 3 seconds quitting may take. `BLOODCAST_DATA` is passed on, so both use the same data folder.
- **App Management**, the protection of apps from other programs, [allows changes by the same team](https://developer.apple.com/documentation/bundleresources/information-property-list/nsupdatesecuritypolicy).
  If macOS still refuses, nothing has changed, and Bloodcast offers the download page.
- **Quarantine:** what Bloodcast downloads itself is not marked, so macOS does not ask again. That is why our own check
  must include notarization. An unpacked app that carries the mark is refused, because ours never do.
- **Permissions and the login item** should survive, since the identity and place stay the same. Apple documents this for permissions.
- **Settings:** an older version drops fields it does not know, as today. Going back therefore loses new settings only.

## What you see

Nothing appears in the panel, over other windows, or as a notification. Bloodcast never restarts unless you click.

- **Settings:**
  - A switch, **Look for updates once a day**. Until you have answered, it is a question with two buttons, **Yes** and **No**.
  - **Check Now**, beside the version.
  - When there is a new version, a card at the top with **Update and Restart** and **What's New**, which opens the release page in your
    browser. The card also says what went wrong and what to do.
- **Menu bar:** one more item at the top, **Update to 0.2.0…**, only while there is one. It opens the settings. The icon does not change.
- **After an update** the settings window opens again and says "Updated to 0.2.0". You had it open when you clicked.

The texts for each problem are in `src/updates.blood`.

## Fit

| File | Change |
|---|---|
| `updates.blood`, new | Reading `update.json`, comparing versions, the states and their texts. No I/O, so fully testable |
| `shim_mac.m`, `mac.blood` | Schedule, download, unpack, signature check, swap, start, lock that waits, menu item |
| `settings.blood` | `updates` (`""`, `"on"` or `"off"`) and `updates_checked` (when). Old files simply lack them |
| `setup.blood`, `settings_view.blood` | The controls above |
| `main.blood` | One more byte from the shim, `u`, and errands to check and to install |
| `build-app.sh`, `release.sh` | See below. The `Security` framework is added in `package.blood` |
| `README.md`, `PLAN.md`, `PLATFORM.md` | Privacy, updating, and "automatic updates" leaves the list of what is not in v1 |

- **Threads:** the shim works on one background queue of its own and reports through the pipe that exists already. The main loop never
  waits, except for the swap itself.
- **Idle CPU:** no timer of ours. [`NSBackgroundActivityScheduler`](https://developer.apple.com/documentation/foundation/nsbackgroundactivityscheduler)
  sleeps until macOS starts it. With updates off, none is created.
- **Memory:** about 3 MB after the first check, measured in a small program. Bloodcast uses about 70 of its 150 MB.
- **One trap:** a result must not redraw the panel just after it hides, or the next opening
  [can take a second](PLATFORM.md#traps). It waits, like every worker's result does.

## Release process

`release.sh` must additionally:

- write `build/update.json`, from the version and the minimum macOS in the finished `Info.plist`;
- check the packed app against **the same rule as the updater**, so that a release that nobody could install fails here;
- refuse an app with a quarantine mark, or a program that contains the test address.

Publishing then means: create a **draft** with the zip, the `.sha256` file and `update.json`, check it, publish it. A release without
`update.json` stops updates for everyone until the next one. To withdraw a bad release, publish a higher version. Marking an
older one as latest protects those who have not updated yet, but takes nobody back.

## Testing

**Without publishing anything:** a test build, [made from a copy of the source](PLATFORM.md#make-a-test-build), reads from `127.0.0.1`, has another
identifier, its own data folder and an app folder in a temporary place, and accepts an ad hoc signature for that identifier. A release
has no switch for any of this.

- **Unit tests:** versions, damaged and oversized `update.json`, every state and text, the settings.
- **The signature rule** itself, unchanged, against apps that must fail: ad hoc, another team, another identifier, one changed bit, an added file.
- **The whole path** with the test build: success, no connection, a connection that breaks off, a full disk, no write access, another disk, an older
  version, a wrong version inside, files swapped after the first check, a new app that crashes or hangs, quitting and a forced kill
  at every step, and a clip copied just before.
- **Idle CPU, memory and opening times**, measured in turn with the build before.

**Only you can check**, because it needs your certificate, Apple or your answers:

1. A rehearsal with two notarized test versions, the older one installed in `/Applications`. This is the first time that the real signature, App
   Management and the swap come together.
2. That macOS does not ask again for folders and the clipboard, and that **Open at login** still works after logging in again.
3. An account that is not an administrator.
4. The first real update.

## Steps

| | Pull request | Done when | Risk |
|---|---|---|---|
| 1 | **Look and tell.** `update.json` in `release.sh`, the check, the question, **Check Now**, the menu item, a link to the download page, the README | A test server's new version shows up, and nothing is sent before you agree | Small. Useful even if we stop here |
| 2 | **Install.** Download, signature rule, swap, restart, going back | Every failure above leaves a working app | **The highest.** A mistake here can leave people without updates or with a broken app |
| 3 | **Rehearse.** Your checks above, the fixes they need, results in `PLATFORM.md` | A notarized test version has updated itself in `/Applications` | macOS may refuse something that only shows here. Then step 1 still works |

Release 0.2.0 after step 3, so that people update by hand only once.

## What is known, and how

**Tried on 22 December 2026**, on macOS 27.0, with small throwaway programs, made-up apps and other companies' installed apps, which were
only read or copied:

- The signature rule, with their own team filled in, accepted six notarized apps, from both generations of Apple's certificates. It refused another team, another
  identifier, an ad hoc signature, a changed bit, an added file and a changed `Info.plist`. It took 10 to 480 ms.
- It refuses the Bloodcast installed on this Mac now, which is signed ad hoc.
- `RENAME_SWAP` exchanged a running app with another. The old program went on running with a valid signature, and the new one took over the
  lock 11 ms after announcing itself, 1.1 s after the swap. When the new one crashed, the old one swapped back.
- The swap fails cleanly in a folder without write access and across disks.
- `NSURLSession` leaves no quarantine mark. But a zip made with `ditto` carries marks that the app had *before* packing.
- `ditto` keeps an archive entry named `../` inside the target folder. It does create links that point elsewhere.
- The scheduler works in a program without a bundle, and used 8 ms of CPU in 50 s, start included.

**Rehearsed on 23 December 2026**, with two notarized test versions that read from a server on the same Mac:

- 0.1.1 replaced itself with 0.1.2 and restarted, first in a throwaway home folder and then in `/Applications`.
- App Management keeps other programs from changing the signed app, but lets it replace itself when macOS started it. Started from a
  terminal, the app counts as the terminal, so it says that this account may not replace it.
- macOS did not ask about folders again after that update.
- The login entry stayed on and kept its path. Bloodcast started at login, but only after the switch had been turned off and on again,
  because [a test copy had moved the entry](PLATFORM.md#traps).

**The first real update, on 23 December 2026:** the released 0.2.0 found 0.3.0 at GitHub's address for the latest release, replaced itself in
`/Applications` and restarted. The new app's signature is intact. Nobody has logged out and in since, so that is still open.

**Assumed:** that the login entry also works right after an update, without that; that a translocated app is always on a read-only disk (Apple
[offers no supported way to tell](https://developer.apple.com/forums/thread/724969)).

**Tried on 23 December 2026**, with step 2:

- The rule in the app accepted the released 0.1.0. It refused that app after a change and a new signature with **our own certificate**,
  because Apple had not seen it. It also refused another team, an ad hoc signature, a changed bit, an added file, a changed `Info.plist`, a
  quarantine mark, a link in place of the app, and another version than the one offered.
- `NSWorkspace` reports process -1 for an app that has already crashed, and nothing at all for one that hangs. So the old app looks for
  the new one by its path.
- Only the program that made it can list the temporary folder for replacing items.
