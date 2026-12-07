#!/bin/sh
# Builds Leap.app from project.yml with Xcode, which also signs it, and optionally installs
# it to ~/Applications. A local build has version 0.0.0 and does not update itself.
#
# Usage: scripts/build-app.sh [--install]
# Needs Xcode and XcodeGen. Signs with the Developer ID identity that project.yml names,
# or else with another Developer ID or Apple Development identity from the keychain, or
# else ad hoc (Accessibility must then be granted again after each build).
set -eu

cd "$(dirname "$0")/.."
DERIVED_DATA=build/DerivedData
APP="build/Leap.app"

# By certificate hash: `security` escapes non-ASCII characters in the names.
find_identity() {
    security find-identity -v -p codesigning | awk -v kind="$1" '$0 ~ kind { print $2; exit }'
}
OTHER="$(find_identity "Developer ID Application")"
OTHER="${OTHER:-$(find_identity "Apple Development")}"
if security find-identity -v -p codesigning | grep -q "Developer ID Application.*(Y73L89C4AK)"; then
    SIGNING=""
elif [ -n "$OTHER" ]; then
    SIGNING="CODE_SIGN_IDENTITY=$OTHER DEVELOPMENT_TEAM="
else
    echo "No signing identity found; signing ad hoc" >&2
    # Without the hardened runtime: with it, macOS refuses to load a framework whose
    # signature has no team, and Sparkle is one.
    SIGNING="CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO"
fi

scripts/render-icon.sh
xcodegen generate --quiet
# shellcheck disable=SC2086
xcodebuild -quiet -project Leap.xcodeproj -scheme Leap -configuration Release \
    -destination 'platform=macOS' -derivedDataPath "$DERIVED_DATA" $SIGNING build
rm -rf "$APP"
cp -R "$DERIVED_DATA/Build/Products/Release/Leap.app" "$APP"
codesign --verify --deep --strict "$APP"
echo "Built $APP"

if [ "${1:-}" = "--install" ]; then
    # Two copies would fight over the shortcuts and the Accessibility grant.
    if [ -d /Applications/Leap.app ]; then
        echo "Another Leap is installed in /Applications; remove it first (brew uninstall --cask leap)" >&2
        exit 1
    fi
    mkdir -p "$HOME/Applications"
    # Leap quits on SIGTERM as from its menu; wait so that open launches the new build.
    pkill -x Leap 2>/dev/null || true
    while pgrep -x Leap >/dev/null; do sleep 0.1; done
    rm -rf "$HOME/Applications/Leap.app"
    cp -R "$APP" "$HOME/Applications/Leap.app"
    open "$HOME/Applications/Leap.app"
    echo "Installed and launched ~/Applications/Leap.app"
fi
