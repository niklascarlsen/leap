#!/bin/sh
# Renders the app icon from its SVG source to build/AppIcon.icns, only when that changed.
set -eu

cd "$(dirname "$0")/.."
ICON="build/AppIcon.icns"
if [ ! -f "$ICON" ] || [ Resources/AppIcon.svg -nt "$ICON" ] || [ scripts/render-icon.swift -nt "$ICON" ]; then
    mkdir -p build
    swift scripts/render-icon.swift Resources/AppIcon.svg "$ICON"
fi
