# Bloodcast design assets

The icon is called **Drip**: the launcher's search bar with its text cursor, and a drop falling from it.

![Bloodcast icon](icon/previews/Default.png)

## Files

| Path (in `icon/`) | What it is |
|---|---|
| `src/bloodcast.svg` | **Edit this.** Master artwork, one named group per layer |
| `src/icon.json` | **Edit this.** Icon Composer settings: background, glass, dark and tinted colours |
| `src/menubar.svg` | **Edit this.** One-colour menu bar glyph on an 18 pt grid |
| `src/split.py`, `src/compose.swift` | Helpers used by `build.sh` |
| `Bloodcast.icon` | Built. Layered icon for macOS 26 and later; opens in Icon Composer |
| `Bloodcast.iconset`, `Bloodcast.icns` | Built. Classic icon at every size, 16 to 1024 px |
| `menubar/BloodcastTemplate*` | Built. Glyph as SVG and as 1x, 2x and 3x PNGs |
| `previews/` | Built. The icon in each macOS appearance |

## Rebuild

```bash
assets/icon/build.sh
```

It needs a full Xcode 26 or later (made with 27.3) and installs nothing. Everything marked "Built" is
deleted and recreated, so changes made there, including in Icon Composer, are lost: copy them back to `src/`.

## Colours

| Colour | Hex | Used for |
|---|---|---|
| Oxblood | `#5A0F1B` | Background, top |
| Near-black | `#0B0506` | Background, bottom |
| Hot red | `#FF4258` | Bar, top |
| Crimson | `#DC1F3A` | Bar middle, drop bottom, glow |
| Deep red | `#A3122A` | Bar, bottom |
| Light red | `#FF6A7A` | Drop, top |
| White to bone | `#FFFFFF` to `#EFE6E0` | Text cursor |
| Dark appearance | `#240B0F` to `#090909` | Background |

Hot red and crimson come from the Blood website. The mark is original and is not the Blood logo.

## Drawing rules

- Artwork is a full 1024 px square with no rounded corners. macOS adds the corners, shine and shadows.
- The `.icns` has them baked in, with the icon body at 824 of 1024 px and a clear margin around it.
- At 16 px the body is 14 px instead of 13, so the drop stays visible.

## In the app

[`build-app.sh`](../build-app.sh) puts two versions into `Bloodcast.app`:

- `Bloodcast.icns`, which is enough for a correct icon, but looks the same in dark, clear and tinted mode.
- `Assets.car`, compiled from `Bloodcast.icon` with Xcode's `actool`, for those modes. `actool` needs absolute paths, and also
  writes a small `Bloodcast.icns` of its own, which is not used.

The menu bar glyph is drawn in code, by `menu_bar_glyph` in `src/shim_mac.m`, so that `./bloodcast` has it without a bundle.
After changing `icon/src/menubar.svg`, change it there too.
