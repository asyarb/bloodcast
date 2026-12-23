#!/bin/bash
# Builds build/Bloodcast.app from this checkout. Installs nothing and changes nothing outside the checkout.
#
# Signs ad hoc, which needs no account. BLOODCAST_IDENTITY=<name or hash> signs with that certificate instead, and with a
# secure timestamp from Apple, as notarization requires.
set -euo pipefail
cd "$(dirname "$0")"

fail() { echo "build-app.sh: $1" >&2; exit 1; }

blood=$(command -v blood || true)
[ -n "$blood" ] || blood=$HOME/.blood/bin/blood
[ -x "$blood" ] || fail "Blood is not installed. See https://github.com/anomalyco/blood"

version=$(sed -n 's/^    version: "\([0-9.]*\)"$/\1/p' package.blood)
[ -n "$version" ] || fail "found no version in package.blood"
grep -q "VERSION: str = \"$version\"" src/settings_view.blood || fail "VERSION in src/settings_view.blood is not $version, as in package.blood"

"$blood" build

mkdir -p build
work=$(mktemp -d "$PWD/build/work.XXXXXX")
trap 'rm -rf "$work"' EXIT
app=$work/Bloodcast.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp bloodcast "$app/Contents/MacOS/Bloodcast"
cp assets/icon/Bloodcast.icns LICENSE THIRD-PARTY-NOTICES.txt "$app/Contents/Resources/"

# The layered icon, for the dark, clear and tinted appearances of macOS 26 and later. Only a full Xcode can compile it.
# Without it the icon is still right, but always looks the same.
icon_name=
if xcrun --find actool >/dev/null 2>&1; then
    mkdir "$work/icon"
    xcrun actool "$PWD/assets/icon/Bloodcast.icon" --compile "$work/icon" --app-icon Bloodcast --platform macosx \
        --minimum-deployment-target 26.0 --output-partial-info-plist "$work/icon.plist" >"$work/actool.log" ||
        { cat "$work/actool.log" >&2; fail "could not compile the icon"; }
    cp "$work/icon/Assets.car" "$app/Contents/Resources/"
    icon_name='<key>CFBundleIconName</key><string>Bloodcast</string>'
else
    echo "build-app.sh: no full Xcode, so the icon will not follow the dark, clear and tinted appearances" >&2
fi

cat >"$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>Bloodcast</string>
    <key>CFBundleIconFile</key><string>Bloodcast</string>
    $icon_name
    <key>CFBundleIdentifier</key><string>com.asyarb.bloodcast</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>Bloodcast</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$version</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSDesktopFolderUsageDescription</key><string>Bloodcast lists the names of your files here, so that you can find them.</string>
    <key>NSDocumentsFolderUsageDescription</key><string>Bloodcast lists the names of your files here, so that you can find them.</string>
    <key>NSDownloadsFolderUsageDescription</key><string>Bloodcast lists the names of your files here, so that you can find them.</string>
</dict>
</plist>
PLIST
plutil -lint -s "$app/Contents/Info.plist"

# Always with the hardened runtime, so that a build of your own behaves like a released one.
identity=${BLOODCAST_IDENTITY:--}
timestamp=--timestamp
[ "$identity" != - ] || timestamp=--timestamp=none
codesign --force --options runtime "$timestamp" --sign "$identity" --identifier com.asyarb.bloodcast "$app"
codesign --verify --strict "$app"

rm -rf build/Bloodcast.app
mv "$app" build/Bloodcast.app
echo "Built build/Bloodcast.app $version"
