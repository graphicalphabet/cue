#!/bin/bash
# Makes a disk image of Cue for a GitHub release: build/Cue-<version>.dmg
# The version comes from CFBundleShortVersionString in Resources/Info.plist.
set -euo pipefail
cd "$(dirname "$0")"

bash build.sh --universal

VERSION="$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)"
DMG="build/Cue-$VERSION.dmg"
STAGE="build/dmg"

echo "→ Making the disk image…"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
ditto build/Cue.app "$STAGE/Cue.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Cue $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

echo "✓ $DMG is ready to attach to a GitHub release."
open -R "$DMG"
