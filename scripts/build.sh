#!/bin/bash
# Builds a universal (Apple silicon and Intel) "TV Remote.app" into dist/. Run from anywhere inside the clone.
#
#   scripts/build.sh                                         signed to run locally
#   SIGN_IDENTITY="Apple Development: …" scripts/build.sh    signed with your own certificate
#
# A build signed with your own certificate keeps its access to the saved pairing in the
# Keychain when you rebuild; a locally signed one is asked for it again after every build.
set -euo pipefail

cd "$(dirname "$0")/.."
IDENTITY="${SIGN_IDENTITY:--}"

xcodebuild -project itsytv.xcodeproj -scheme itsytv -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath build/DerivedData ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_IDENTITY="$IDENTITY" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="" \
    PROVISIONING_PROFILE_SPECIFIER="" build -quiet

mkdir -p dist
rm -rf "dist/TV Remote.app"
cp -R "build/DerivedData/Build/Products/Release/TV Remote.app" dist/
echo "Built dist/TV Remote.app"
