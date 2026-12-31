#!/bin/bash
# Build File Organizer as a signed, notarized app. See Docs/RELEASING.md.
set -euo pipefail

usage() {
    cat <<USAGE
Usage: release.sh <version> [--local]

  <version>   Three numbers, such as 1.2.0
  --local     For trying it on this Mac only: no Developer ID, no notarizing

Without --local, set:
  SIGN_IDENTITY    "Developer ID Application: Name (TEAMID)"
  NOTARY_PROFILE   Name given to: xcrun notarytool store-credentials
USAGE
    exit 2
}
fail() { echo "Error: $*" >&2; exit 1; }

VERSION="${1:-}"
LOCAL=false
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage
case "${2:-}" in "") ;; --local) LOCAL=true ;; *) usage ;; esac

cd "$(dirname "${BASH_SOURCE[0]}")/../.."
BUILD="$(git rev-list --count HEAD)"

if ! $LOCAL; then
    [[ -n "${SIGN_IDENTITY:-}" ]] || fail "SIGN_IDENTITY is not set. Use --local to try without one."
    [[ -n "${NOTARY_PROFILE:-}" ]] || fail "NOTARY_PROFILE is not set."
    security find-identity -v -p codesigning | grep -qF "$SIGN_IDENTITY" || fail "No such signing identity: $SIGN_IDENTITY"
    [[ -z "$(git status --porcelain)" ]] || fail "There are uncommitted changes. A release must match a commit."
    git fetch -q origin main
    [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] || fail "Releases are made from the latest main."
fi

OUT="dist/$VERSION"
[[ ! -e "$OUT" ]] || fail "$OUT exists already. Move it away first."
APP="$OUT/File Organizer.app"

echo "Building $VERSION ($BUILD) for Apple silicon and Intel..."
PARTS="$(mktemp -d)"
trap 'rm -rf "$PARTS"' EXIT
for ARCH in arm64 x86_64; do
    # A build folder for each, so nothing left by another build can end up in the release.
    FLAGS=(-c release --triple "$ARCH-apple-macosx14.0" --scratch-path ".build/release-$ARCH")
    swift build "${FLAGS[@]}" --product FileOrganizerApp
    cp "$(swift build "${FLAGS[@]}" --show-bin-path)/FileOrganizerApp" "$PARTS/$ARCH"
    [[ "$(lipo -archs "$PARTS/$ARCH")" == "$ARCH" ]] || fail "The $ARCH build is not for $ARCH."
done
mkdir -p "$APP/Contents/MacOS"
lipo -create -output "$APP/Contents/MacOS/FileOrganizerApp" "$PARTS/arm64" "$PARTS/x86_64"
cp FileOrganizerApp/Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$BUILD" "$APP/Contents/Info.plist"

ZIP="$OUT/FileOrganizer-$VERSION.zip"
if $LOCAL; then
    codesign --force --options runtime --entitlements FileOrganizerApp/Entitlements.plist --sign - "$APP"
else
    codesign --force --options runtime --timestamp --entitlements FileOrganizerApp/Entitlements.plist --sign "$SIGN_IDENTITY" "$APP"
fi
codesign --verify --strict --verbose=1 "$APP"

if ! $LOCAL; then
    echo "Notarizing. This can take a few minutes..."
    ditto -c -k --keepParent "$APP" "$OUT/notarize.zip"
    xcrun notarytool submit "$OUT/notarize.zip" --keychain-profile "$NOTARY_PROFILE" --wait
    rm "$OUT/notarize.zip"
    xcrun stapler staple "$APP"   # fails when notarizing was refused
    spctl --assess --type execute --verbose "$APP"
fi
ditto -c -k --keepParent "$APP" "$ZIP"
(cd "$OUT" && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")

echo "Done: $ZIP"
if $LOCAL; then echo "Not notarized: for this Mac only."; else echo "Next: git tag v$VERSION && git push origin v$VERSION, then attach the zip and .sha256 to a GitHub release."; fi
