#!/bin/bash
# Builds Cue.app, installs it in ~/Applications and opens it.
set -euo pipefail
cd "$(dirname "$0")"

APP="Cue"
BUNDLE="build/$APP.app"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Swift isn't installed yet."
  echo "Run:  xcode-select --install"
  echo "Then run this script again."
  exit 1
fi

SDK="$(xcrun --sdk macosx --show-sdk-path)"
ARCH="$(uname -m)"

echo "→ Compiling…"
rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
xcrun swiftc -O -swift-version 5 \
  -sdk "$SDK" -target "$ARCH-apple-macos14.0" \
  Sources/*.swift \
  -o "$BUNDLE/Contents/MacOS/$APP"

cp Resources/Info.plist "$BUNDLE/Contents/Info.plist"

echo "→ Signing for this Mac…"
codesign --force --sign - "$BUNDLE"

echo "→ Installing to ~/Applications…"
mkdir -p "$HOME/Applications"
pkill -x "$APP" 2>/dev/null || true
sleep 0.5
rm -rf "$HOME/Applications/$APP.app"
cp -R "$BUNDLE" "$HOME/Applications/"
open "$HOME/Applications/$APP.app"

echo "✓ Cue is running. Look for its icon in the menu bar."
