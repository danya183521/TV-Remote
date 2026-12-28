#!/bin/bash
# Packs dist/TV Remote.app (see scripts/build.sh) into dist/TV-Remote-<version>.dmg: a window with
# the app, an arrow and the Applications folder. Needs create-dmg (brew install create-dmg).
set -euo pipefail

cd "$(dirname "$0")/.."
APP="dist/TV Remote.app"
[ -d "$APP" ] || { echo "Build the app first: scripts/build.sh" >&2; exit 1; }
command -v create-dmg >/dev/null || { echo "Install create-dmg first: brew install create-dmg" >&2; exit 1; }

VERSION=$(defaults read "$PWD/$APP/Contents/Info" CFBundleShortVersionString)
DMG="dist/TV-Remote-$VERSION.dmg"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

swift scripts/dmg/make-background.swift "$WORK/background.png" 1
swift scripts/dmg/make-background.swift "$WORK/background@2x.png" 2
tiffutil -cathidpicheck "$WORK/background.png" "$WORK/background@2x.png" -out "$WORK/background.tiff" >/dev/null

mkdir "$WORK/root"
cp -R "$APP" "$WORK/root/"
rm -f "$DMG"
create-dmg \
    --volname "TV Remote" \
    --background "$WORK/background.tiff" \
    --window-size 640 428 \
    --icon-size 112 \
    --text-size 13 \
    --icon "TV Remote.app" 180 190 \
    --app-drop-link 460 190 \
    --hide-extension "TV Remote.app" \
    --no-internet-enable \
    "$DMG" "$WORK/root" >/dev/null

shasum -a 256 "$DMG" | sed "s|dist/||" > "$DMG.sha256"
echo "Built $DMG"
cat "$DMG.sha256"
