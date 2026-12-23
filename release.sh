#!/bin/bash
# Makes the download for a release: build/Bloodcast-<version>.zip and its SHA-256 checksum. Publishes nothing.
#
# Needs a clean, committed checkout, a full Xcode 26 or later, and two settings:
#   BLOODCAST_IDENTITY        name or hash of a "Developer ID Application" certificate in the keychain
#   BLOODCAST_NOTARY_PROFILE  name under which `xcrun notarytool store-credentials` saved a login
#
# The app is sent to Apple's notary service. Everything is written to build/, which Git ignores.
#
# The download is a zip because Finder opens it without an extra step, and the app inside carries Apple's ticket. A disk
# image would have to be signed, notarized and stapled as well.
set -euo pipefail
cd "$(dirname "$0")"

fail() { echo "release.sh: $1" >&2; exit 1; }
step() { echo "== $1"; }

identity=${BLOODCAST_IDENTITY:-}
profile=${BLOODCAST_NOTARY_PROFILE:-}
[ -n "$identity" ] || fail "set BLOODCAST_IDENTITY to a Developer ID Application certificate"
[ -n "$profile" ] || fail "set BLOODCAST_NOTARY_PROFILE to a notarytool keychain profile"

require_clean() {
    local changes
    changes=$(git status --porcelain) || fail "this is not a Git checkout"
    [ -z "$changes" ] || { echo "$changes" >&2; fail "$1"; }
}

# Stops unless the app is one that macOS opens after a download, also without a connection to Apple.
check_app() {
    local seen
    codesign --verify --strict --deep "$1" || fail "the signature of $1 is not valid"
    xcrun stapler validate -q "$1" || fail "$1 does not carry Apple's ticket"
    seen=$(spctl --assess --type execute -vv "$1" 2>&1) || { echo "$seen" >&2; fail "Gatekeeper refuses $1"; }
    grep -q '^source=Notarized Developer ID$' <<<"$seen" || { echo "$seen" >&2; fail "Gatekeeper does not see $1 as notarized"; }
}

step "Checking the checkout, the certificate and the login"
require_clean "commit or remove these changes first"
commit=$(git rev-parse HEAD)
xcrun --find actool >/dev/null 2>&1 || fail "a release needs a full Xcode, for the layered icon"
security find-identity -v -p codesigning | grep -F "Developer ID Application" | grep -qF -- "$identity" ||
    fail "no valid Developer ID Application certificate matches \"$identity\""
xcrun notarytool history --keychain-profile "$profile" >/dev/null ||
    fail "Apple's notary service cannot be used with the profile \"$profile\""

version=$(sed -n 's/^    version: "\([0-9.]*\)"$/\1/p' package.blood)
[ -n "$version" ] || fail "found no version in package.blood"
name=Bloodcast-$version.zip
rm -f "build/$name" "build/$name.sha256"

step "Building $version from $commit"
BLOODCAST_IDENTITY=$identity ./build-app.sh || fail "build-app.sh failed"
require_clean "building changed these files"
[ "$(git rev-parse HEAD)" = "$commit" ] || fail "the checkout moved to another commit during the build"

work=$(mktemp -d "$PWD/build/release.XXXXXX")
trap 'rm -rf "$work"' EXIT
app=$work/Bloodcast.app
mv build/Bloodcast.app "$app"

step "Sending it to Apple and waiting for the answer. Usually minutes, but a first submission can take much longer"
ditto -c -k --keepParent "$app" "$work/submit.zip"
sent=0
xcrun notarytool submit "$work/submit.zip" --keychain-profile "$profile" --wait --output-format json \
    >"$work/answer.json" || sent=$?
id=$(plutil -extract id raw -o - "$work/answer.json" 2>/dev/null) || id=
status=$(plutil -extract status raw -o - "$work/answer.json" 2>/dev/null) || status=
if [ "$sent" != 0 ] || [ "$status" != Accepted ]; then
    cat "$work/answer.json" >&2
    [ -z "$id" ] || xcrun notarytool log "$id" --keychain-profile "$profile" >&2 || true
    fail "Apple did not accept the app: ${status:-no answer}${id:+, submission $id}"
fi
echo "Accepted, submission $id"

step "Attaching Apple's ticket"
xcrun stapler staple -q "$app" || fail "could not attach the ticket"
check_app "$app"

step "Packing and checking the download"
ditto -c -k --keepParent "$app" "$work/$name"
mkdir "$work/unpacked"
ditto -x -k "$work/$name" "$work/unpacked"
check_app "$work/unpacked/Bloodcast.app"
(cd "$work" && shasum -a 256 "$name" >"$name.sha256")
mv "$work/$name" "$work/$name.sha256" build/

echo "Built build/$name from $commit"
cat "build/$name.sha256"
