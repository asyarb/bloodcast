#!/bin/bash
# Rebuilds every icon output from src/. Needs Xcode 26 or later; installs nothing.
set -euo pipefail
cd "$(dirname "$0")"

ictool="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
[ -x "$ictool" ] || { echo "Icon Composer not found: select a full Xcode with xcode-select" >&2; exit 1; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 1. Layered icon
rm -rf Bloodcast.icon Bloodcast.iconset Bloodcast.icns menubar previews
mkdir -p Bloodcast.icon/Assets Bloodcast.iconset menubar previews
cp src/icon.json Bloodcast.icon/icon.json
xcrun python3 src/split.py src/bloodcast.svg Bloodcast.icon/Assets

render() { # rendition, pixels, output
  local log
  log="$("$ictool" Bloodcast.icon --export-image --output-file "$3" --platform macOS \
    --rendition "$1" --width "$2" --height "$2" --scale 1 2>&1)" && [ -s "$3" ] \
    || { echo "ictool failed for $1 at $2 px: $log" >&2; exit 1; }
}

# 2. Classic .iconset and .icns. "body" is the icon without its transparent margin:
#    Apple's 824 in 1024, rounded to stay centred, and slightly larger at 16 px.
xcrun swiftc -O src/compose.swift -o "$tmp/compose"
while read -r name canvas body; do
  render Default "$body" "$tmp/$name.png"
  "$tmp/compose" "$tmp/$name.png" "$canvas" "Bloodcast.iconset/$name.png"
done <<'SIZES'
icon_16x16 16 14
icon_16x16@2x 32 26
icon_32x32 32 26
icon_32x32@2x 64 52
icon_128x128 128 104
icon_128x128@2x 256 206
icon_256x256 256 206
icon_256x256@2x 512 412
icon_512x512 512 412
icon_512x512@2x 1024 824
SIZES
iconutil -c icns Bloodcast.iconset -o Bloodcast.icns

# 3. Menu bar glyph, as template images
cp src/menubar.svg menubar/BloodcastTemplate.svg
for scale in 1 2 3; do
  suffix=""; [ "$scale" = 1 ] || suffix="@${scale}x"
  sips -s format png -z $((18 * scale)) $((18 * scale)) src/menubar.svg \
    --out "menubar/BloodcastTemplate$suffix.png" >/dev/null
done

# 4. Previews of each appearance
for r in Default Dark ClearLight ClearDark TintedLight TintedDark; do
  render "$r" 512 "previews/$r.png"
done
echo "Built Bloodcast.icon, Bloodcast.iconset, Bloodcast.icns, menubar/ and previews/"
