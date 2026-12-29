#!/bin/bash
# Builds Cue.app.
#   bash build.sh              Build for this Mac, install to ~/Applications and open it.
#   bash build.sh --universal  Build for Apple silicon and Intel without installing (used by release.sh).
set -euo pipefail
cd "$(dirname "$0")"

APP="Cue"
BUNDLE="build/$APP.app"
UNIVERSAL=false
if [[ "${1:-}" == "--universal" ]]; then UNIVERSAL=true; fi

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Swift isn't installed yet."
  echo "Run:  xcode-select --install"
  echo "Then run this script again."
  exit 1
fi

SDK="$(xcrun --sdk macosx --show-sdk-path)"

compile() { # compile <arch> <output>
  xcrun swiftc -O -swift-version 5 \
    -sdk "$SDK" -target "$1-apple-macos14.0" \
    Sources/*.swift \
    -o "$2"
}

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"

if $UNIVERSAL; then
  echo "→ Compiling for Apple silicon…"
  compile arm64 "build/$APP-arm64"
  echo "→ Compiling for Intel…"
  compile x86_64 "build/$APP-x86_64"
  lipo -create -output "$BUNDLE/Contents/MacOS/$APP" "build/$APP-arm64" "build/$APP-x86_64"
  rm -f "build/$APP-arm64" "build/$APP-x86_64"
else
  echo "→ Compiling…"
  compile "$(uname -m)" "$BUNDLE/Contents/MacOS/$APP"
fi

cp Resources/Info.plist "$BUNDLE/Contents/Info.plist"

# App icon: drop a 1024 × 1024 PNG at Resources/AppIcon.png.
if [[ -f Resources/AppIcon.png ]]; then
  echo "→ Making the app icon…"
  ICONSET="build/AppIcon.iconset"
  rm -rf "$ICONSET"
  mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z "$s" "$s" Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    d=$((s * 2))
    sips -z "$d" "$d" Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$BUNDLE/Contents/Resources/AppIcon.icns"
  rm -rf "$ICONSET"
fi

echo "→ Signing…"
codesign --force --sign - "$BUNDLE"

if $UNIVERSAL; then
  echo "✓ Built $BUNDLE (Apple silicon + Intel)"
  exit 0
fi

echo "→ Installing to ~/Applications…"
mkdir -p "$HOME/Applications"
pkill -x "$APP" 2>/dev/null || true
sleep 0.5
rm -rf "$HOME/Applications/$APP.app"
ditto "$BUNDLE" "$HOME/Applications/$APP.app"
touch "$HOME/Applications/$APP.app"   # nudges Finder to refresh the icon
open "$HOME/Applications/$APP.app"

echo "✓ Cue is running. Look for its icon in the menu bar."
