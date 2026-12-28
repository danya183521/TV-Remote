#!/bin/bash
# Packs dist/TV Remote.app (see scripts/build.sh) into dist/TV-Remote-<version>.dmg: a window with
# the app, an arrow and the Applications folder. Needs dmgbuild (pip install dmgbuild); point
# DMGBUILD at it if it is not on the PATH.
set -euo pipefail

cd "$(dirname "$0")/.."
APP="dist/TV Remote.app"
DMGBUILD="${DMGBUILD:-dmgbuild}"
[ -d "$APP" ] || { echo "Build the app first: scripts/build.sh" >&2; exit 1; }
command -v "$DMGBUILD" >/dev/null || { echo "Install dmgbuild first: pip install dmgbuild" >&2; exit 1; }

VERSION=$(defaults read "$PWD/$APP/Contents/Info" CFBundleShortVersionString)
DMG="dist/TV-Remote-$VERSION.dmg"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# dmgbuild joins background.png and background@2x.png into one picture that is sharp on Retina.
swift scripts/dmg/make-background.swift "$WORK/background.png" 1
swift scripts/dmg/make-background.swift "$WORK/background@2x.png" 2

rm -f "$DMG"
"$DMGBUILD" -s scripts/dmg/settings.py -D app="$PWD/$APP" -D background="$WORK/background.png" \
    "TV Remote" "$DMG" >/dev/null

# The app inside the image must still pass a strict signature check.
MOUNT=$(mktemp -d)
hdiutil attach "$DMG" -nobrowse -readonly -quiet -mountpoint "$MOUNT"
codesign --verify --deep --strict "$MOUNT/TV Remote.app" || { hdiutil detach "$MOUNT" -quiet; echo "The app in the image fails its signature check" >&2; exit 1; }
hdiutil detach "$MOUNT" -quiet

(cd dist && shasum -a 256 "TV-Remote-$VERSION.dmg" > "TV-Remote-$VERSION.dmg.sha256")
echo "Built $DMG"
cat "$DMG.sha256"
