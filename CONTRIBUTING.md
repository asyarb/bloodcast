# Contributing to Bloodcast

Bloodcast is written in [Blood](https://github.com/anomalyco/blood), a pre-alpha language, with one small Objective-C
file for what Blood does not offer on macOS.

## Set up

You need:

- A Mac with Apple silicon and macOS 15 or later.
- Xcode Command Line Tools 16.3 or later: `xcode-select --install`.
- **Blood 0.0.19.** The version is pinned in [`package.blood`](package.blood), because updates can break the code. Blood's
  [README](https://github.com/anomalyco/blood#readme) explains how to install it. Its installer takes
  `--version 0.0.19`.

If your shell cannot find `blood` afterwards, add it to your path:

```bash
export PATH="$HOME/.blood/bin:$PATH"
```

`blood --version` should then print 0.0.19.

## Build and run

```bash
blood build
```

This writes the program `bloodcast` to the project folder. Start it with a data folder of its own, so that it cannot
change the settings and history you use every day:

```bash
BLOODCAST_DATA=/tmp/bloodcast-dev ./bloodcast
```

Press Ctrl+C to quit. If the copy you use every day is running too, quit it first: macOS lets two programs claim the same
shortcut, and both would open.

### Build the app

```bash
./build-app.sh
```

This puts the app at `build/Bloodcast.app`, and changes nothing outside the project folder. Use the app rather than the
plain program to try "Open at login", which also needs it to be in an Applications folder. With a full Xcode 26 or later,
the icon also gets its dark, clear and tinted versions.

The app is signed ad hoc, which needs no Apple account, but macOS may ask for its permissions again after each rebuild. To
sign with a Developer ID instead, see [Signing](docs/PLATFORM.md#signing).

## Check your change

| Command | What it does |
|---|---|
| `blood check` | Checks types and ownership |
| `blood lint` | Checks style. Ignore advice about files in `.blood/pkgs`, which are Blood's own packages |
| `blood test` | Runs the tests. They need no window, and write only to temporary folders |
| `blood bench` | Measures searching. Run it before and after changing search code |

All of the first three must succeed before a change is merged. The tests cannot cover the real shortcut, focus,
permission prompts or displays, so try those [by hand](docs/PLATFORM.md#still-to-check-by-hand) if you touch them.

For help with the language, run `blood guide`, or `blood guide list` for all topics.

## Find your way around

The code is in `src/`. Blood ignores `.blood` files outside it, without a warning.

| Where | What |
|---|---|
| `main.blood`, `model.blood`, `view.blood` | Startup and event loop, the app's state, and drawing |
| `settings.blood`, `setup.blood`, `settings_view.blood`, `keys.blood` | Settings, their window, and shortcuts |
| `worker.blood`, `recorder.blood` | Background work, and watching the clipboard |
| `search.blood`, `rank.blood`, `history.blood` | Combining results, ordering them, and learning from picks |
| `apps.blood`, `files.blood`, `index.blood`, `find.blood`, `emoji.blood`, `web.blood`, `clipboard.blood` | What can be found |
| `shim_mac.m`, `mac.blood` | The Objective-C code and its Blood declarations |
| `*_tests.blood`, `*_bench.blood` | Tests and benchmarks, next to the code they cover |

- [docs/PLAN.md](docs/PLAN.md): scope, design decisions, ranking rules, speed targets and the
  [full list of files](docs/PLAN.md#code-layout).
- [docs/PLATFORM.md](docs/PLATFORM.md): how macOS and Blood behave in practice, with measurements and traps. Read it
  before changing windows, shortcuts, the clipboard or the shim.
- [assets/README.md](assets/README.md): the icon and how to rebuild it.
- [emoji/README.md](emoji/README.md): where the emoji table comes from. `src/emoji_table.blood` is generated, so do not edit
  it by hand.

## Propose a change

1. Check that it fits the [scope](docs/PLAN.md#scope). AI features, extensions and service integrations are left out on
   purpose.
2. Work on a branch, and keep each pull request to one subject.
3. Add tests for new behaviour. Keep searching, ranking and clipboard rules free of disk and network access, so that they
   can be tested without a window.
4. Update `docs/PLAN.md` if behaviour changes, and `docs/PLATFORM.md` if you learn something about macOS or Blood.
5. Open a pull request against `main`. Say what changed, how you checked it, and what you could not check.

Bloodcast stays fast by searching in memory and never waiting for the disk while you type. Compare a change that could
affect this with the [speed targets](docs/PLAN.md#speed-targets).
