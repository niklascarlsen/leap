#!/bin/sh
# Publishes a release: runs the tests, builds Leap.app signed with Developer ID, notarizes
# and staples it, uploads Leap-<version>.zip and the appcast that Sparkle reads to a GitHub
# release, and updates the Homebrew cask in the tap.
#
# Usage: scripts/release.sh <version>      e.g. scripts/release.sh 0.1.0
# Needs Xcode and XcodeGen, a "Developer ID Application" identity in the keychain, a
# notarytool profile named "leap" (xcrun notarytool store-credentials leap ...), gh logged
# in, a clone of niklascarlsen/homebrew-tap next to this repo (or at TAP_DIR), and in the
# login keychain the private Sparkle key whose public half is in project.yml.
set -eu

cd "$(dirname "$0")/.."
VERSION="${1:?usage: scripts/release.sh <version>}"
TAG="v$VERSION"
APP="build/Leap.app"
ZIP="build/Leap-$VERSION.zip"
TAP_DIR="${TAP_DIR:-../homebrew-tap}"

fail() { echo "$1" >&2; exit 1; }
# The version goes into the tag, the zip name, the cask and a sed pattern unescaped.
echo "$VERSION" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || fail "The version must look like 1.2.3, got '$VERSION'"
[ "$(git rev-parse --abbrev-ref HEAD)" = "main" ] || fail "Releases are made from main"
[ -z "$(git status --porcelain)" ] || fail "The working tree is not clean"
! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null || fail "$TAG already exists"
git remote get-url origin >/dev/null 2>&1 || fail "No origin remote to push the tag to"
[ -d "$TAP_DIR/.git" ] || fail "No clone of the Homebrew tap at $TAP_DIR"
[ -z "$(git -C "$TAP_DIR" status --porcelain)" ] || fail "The tap clone is not clean"
git -C "$TAP_DIR" pull --ff-only
security find-identity -v -p codesigning | grep -q "Developer ID Application.*(Y73L89C4AK)" \
    || fail "The project's Developer ID Application identity is not in the keychain"

swift test
swift format lint --strict --recursive Sources Tests scripts tools Package.swift

# Xcode archives and exports the app: the export signs it and the Sparkle helpers inside it
# for distribution, with the secure timestamps notarization asks for.
scripts/render-icon.sh
xcodegen generate --quiet
xcodebuild -quiet -project Leap.xcodeproj -scheme Leap -configuration Release \
    -destination 'platform=macOS' -derivedDataPath build/DerivedData \
    -archivePath build/Leap.xcarchive MARKETING_VERSION="$VERSION" archive
rm -rf build/export "$APP"
xcodebuild -quiet -exportArchive -archivePath build/Leap.xcarchive -exportPath build/export \
    -exportOptionsPlist packaging/ExportOptions.plist
cp -R build/export/Leap.app "$APP"
codesign --verify --deep --strict "$APP"
# Without the key Sparkle would accept an update on its Apple signature alone.
plutil -extract SUPublicEDKey raw "$APP/Contents/Info.plist" >/dev/null \
    || fail "The app has no SUPublicEDKey"

# notarytool takes a zip; the stapled app is zipped again for the release, so it opens
# without a network check.
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile leap --wait
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose "$APP"
rm "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
SHA256="$(shasum -a 256 "$ZIP" | awk '{ print $1 }')"

# The appcast lists this version alone: Sparkle offers the newest, and the file is replaced
# with every release (releases/latest/download/appcast.xml). It is signed over the zip's
# bytes, so it is made from the very file that is uploaded.
APPCAST_DIR="build/appcast"
rm -rf "$APPCAST_DIR"
mkdir -p "$APPCAST_DIR"
cp "$ZIP" "$APPCAST_DIR/"
build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast \
    --download-url-prefix "https://github.com/niklascarlsen/leap/releases/download/$TAG/" \
    --full-release-notes-url "https://github.com/niklascarlsen/leap/releases/tag/$TAG" \
    --maximum-deltas 0 -o "$APPCAST_DIR/appcast.xml" "$APPCAST_DIR"
grep -q 'sparkle:edSignature=' "$APPCAST_DIR/appcast.xml" \
    || fail "The appcast is not signed; is the Sparkle key in the keychain?"

# gh creates and pushes the tag together with the release, so a failed upload leaves no
# tag behind to block the next attempt.
git push origin HEAD
gh release create "$TAG" "$ZIP" "$APPCAST_DIR/appcast.xml" --target "$(git rev-parse HEAD)" --title "Leap $VERSION" \
    --generate-notes
git fetch -q origin tag "$TAG"

mkdir -p "$TAP_DIR/Casks"
sed -e "s/@VERSION@/$VERSION/" -e "s/@SHA256@/$SHA256/" packaging/leap.rb > "$TAP_DIR/Casks/leap.rb"
git -C "$TAP_DIR" add Casks/leap.rb
git -C "$TAP_DIR" commit -m "Leap $VERSION"
git -C "$TAP_DIR" push origin HEAD
echo "Released Leap $VERSION: brew install --cask niklascarlsen/tap/leap"
